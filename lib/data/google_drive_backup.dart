import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../logic/bank_connectors.dart';
import '../logic/categories.dart';
import 'expense_repository.dart';

/// Representación serializable del respaldo completo en Google Drive `appDataFolder`.
class BackupPayload {
  const BackupPayload({
    required this.schemaVersion,
    required this.exportedAt,
    required this.movements,
    required this.categoryOverrides,
  });

  static const int currentVersion = 1;

  final int schemaVersion;
  final DateTime exportedAt;
  final List<BackupMovementRecord> movements;
  final Map<String, String> categoryOverrides;

  String toJsonString() {
    return jsonEncode({
      'schemaVersion': schemaVersion,
      'exportedAt': exportedAt.toUtc().toIso8601String(),
      'movements': movements.map((m) => m.toJson()).toList(),
      'categoryOverrides': categoryOverrides,
    });
  }

  static BackupPayload fromJsonString(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawMovements = (decoded['movements'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BackupMovementRecord.fromJson)
        .toList();

    final rawOverrides =
        (decoded['categoryOverrides'] as Map<String, dynamic>? ?? const {});
    final overrides = <String, String>{
      for (final entry in rawOverrides.entries)
        if (entry.value is String) entry.key: entry.value as String,
    };

    final exportedAtRaw = decoded['exportedAt'] as String?;
    return BackupPayload(
      schemaVersion: (decoded['schemaVersion'] as num?)?.toInt() ?? 1,
      exportedAt: exportedAtRaw != null
          ? (DateTime.tryParse(exportedAtRaw)?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      movements: rawMovements,
      categoryOverrides: overrides,
    );
  }
}

class BackupMovementRecord {
  const BackupMovementRecord({
    required this.syncKey,
    required this.amount,
    required this.description,
    required this.categoryKey,
    required this.typeKey,
    required this.sourceKey,
    required this.statusKey,
    required this.dateMs,
    required this.createdAtMs,
    this.externalHash,
  });

  final String syncKey;
  final int amount;
  final String description;
  final String categoryKey;
  final String typeKey;
  final String sourceKey;
  final String statusKey;
  final int dateMs;
  final int createdAtMs;
  final String? externalHash;

  factory BackupMovementRecord.fromExpenseItem(ExpenseItem item) {
    return BackupMovementRecord(
      syncKey: computeSyncKey(item),
      amount: item.amount,
      description: item.description,
      categoryKey: item.category.name,
      typeKey: item.type.name,
      sourceKey: item.source.storageKey,
      statusKey: item.status.storageKey,
      dateMs: item.date.millisecondsSinceEpoch,
      createdAtMs: item.createdAt.millisecondsSinceEpoch,
      externalHash: item.externalHash,
    );
  }

  static String computeSyncKey(ExpenseItem item) {
    if (item.externalHash != null && item.externalHash!.isNotEmpty) {
      return 'ext:${item.externalHash}';
    }
    final payload =
        '${item.type.name}|${item.amount}|${item.description.trim()}|${item.category.name}|${item.source.storageKey}|${item.date.millisecondsSinceEpoch}|${item.createdAt.millisecondsSinceEpoch}';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  ExpenseDraft toDraft() {
    final type = MovementType.fromStorageKey(typeKey);
    return ExpenseDraft(
      amount: amount,
      description: description,
      category: ExpenseCategory.fromStorageKey(categoryKey, fallbackType: type),
      type: type,
      source: MovementSource.fromStorageKey(sourceKey),
      externalHash: externalHash,
      status: MovementStatus.fromStorageKey(statusKey),
      date: DateTime.fromMillisecondsSinceEpoch(dateMs),
    );
  }

  Map<String, dynamic> toJson() => {
    'syncKey': syncKey,
    'amount': amount,
    'description': description,
    'category': categoryKey,
    'type': typeKey,
    'source': sourceKey,
    'status': statusKey,
    'dateMs': dateMs,
    'createdAtMs': createdAtMs,
    if (externalHash != null) 'externalHash': externalHash,
  };

  factory BackupMovementRecord.fromJson(Map<String, dynamic> json) {
    return BackupMovementRecord(
      syncKey: (json['syncKey'] as String?) ?? '',
      amount: (json['amount'] as num?)?.toInt() ?? 0,
      description: (json['description'] as String?) ?? '',
      categoryKey: (json['category'] as String?) ?? 'otros',
      typeKey: (json['type'] as String?) ?? 'expense',
      sourceKey: (json['source'] as String?) ?? 'voice',
      statusKey: (json['status'] as String?) ?? 'confirmed',
      dateMs:
          (json['dateMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      createdAtMs:
          (json['createdAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      externalHash: json['externalHash'] as String?,
    );
  }
}

class RestoreReport {
  const RestoreReport({
    required this.restoredMovements,
    required this.skippedDuplicates,
    required this.restoredOverrides,
  });

  final int restoredMovements;
  final int skippedDuplicates;
  final int restoredOverrides;
}

class DriveBackupDownload {
  const DriveBackupDownload({required this.payload, required this.modifiedAt});

  final BackupPayload payload;
  final DateTime modifiedAt;
}

class GoogleAccountProfile {
  const GoogleAccountProfile({required this.email, required this.displayName});

  final String email;
  final String? displayName;
}

/// Cliente directo y liviano para respaldar/restaurar `microfgastos_backup.json`
/// en la carpeta privada oculta `appDataFolder` de Google Drive del usuario.
///
/// Usa únicamente el permiso `drive.appdata`: la app no puede ver ni modificar
/// ningún otro archivo del Google Drive del usuario.
class GoogleDriveBackupClient {
  GoogleDriveBackupClient({GoogleSignIn? googleSignIn, http.Client? httpClient})
    : _googleSignIn =
          googleSignIn ??
          GoogleSignIn(
            scopes: const ['https://www.googleapis.com/auth/drive.appdata'],
          ),
      _http = httpClient ?? http.Client();

  static const _backupFileName = 'microfgastos_backup.json';
  static const _driveApiBase = 'https://www.googleapis.com/drive/v3/files';
  static const _driveUploadBase =
      'https://www.googleapis.com/upload/drive/v3/files';

  final GoogleSignIn _googleSignIn;
  final http.Client _http;

  Future<GoogleAccountProfile?> signInSilently() async {
    final account = await _googleSignIn.signInSilently();
    if (account == null) return null;
    return GoogleAccountProfile(
      email: account.email,
      displayName: account.displayName,
    );
  }

  Future<GoogleAccountProfile?> signIn() async {
    final account = await _googleSignIn.signIn();
    if (account == null) return null;
    return GoogleAccountProfile(
      email: account.email,
      displayName: account.displayName,
    );
  }

  Future<void> signOut() async {
    await _googleSignIn.signOut();
  }

  Future<Map<String, String>> _getAuthHeaders() async {
    var account = _googleSignIn.currentUser;
    account ??= await _googleSignIn.signInSilently();
    if (account == null) {
      throw StateError('No hay una cuenta de Google vinculada.');
    }
    return account.authHeaders;
  }

  Future<_DriveFileMeta?> _findBackupFile(Map<String, String> headers) async {
    final uri = Uri.parse(_driveApiBase).replace(
      queryParameters: {
        'spaces': 'appDataFolder',
        'q': "name = '$_backupFileName' and trashed = false",
        'fields': 'files(id, modifiedTime, size)',
        'pageSize': '1',
      },
    );

    final response = await _http.get(uri, headers: headers);
    if (response.statusCode != 200) {
      throw _DriveApiException(response.statusCode, response.body);
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final files = (decoded['files'] as List<dynamic>? ?? const []);
    if (files.isEmpty) return null;

    final file = files.first as Map<String, dynamic>;
    final id = file['id'] as String?;
    if (id == null || id.isEmpty) return null;

    final modifiedRaw = file['modifiedTime'] as String?;
    final modifiedAt = modifiedRaw != null
        ? (DateTime.tryParse(modifiedRaw)?.toLocal() ?? DateTime.now())
        : DateTime.now();

    return _DriveFileMeta(id: id, modifiedAt: modifiedAt);
  }

  /// Sube (o actualiza) el respaldo completo en `appDataFolder`.
  Future<DateTime> uploadBackup(BackupPayload payload) async {
    final headers = await _getAuthHeaders();
    final existing = await _findBackupFile(headers);
    final jsonBytes = utf8.encode(payload.toJsonString());

    if (existing != null) {
      final updateUri = Uri.parse('$_driveUploadBase/${existing.id}')
          .replace(queryParameters: {'uploadType': 'media'});
      final response = await _http.patch(
        updateUri,
        headers: {
          ...headers,
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonBytes,
      );
      if (response.statusCode != 200) {
        throw _DriveApiException(response.statusCode, response.body);
      }
      return DateTime.now();
    }

    // Crear archivo nuevo dentro de `appDataFolder` usando multipart/related.
    const boundary = 'microfgastos_drive_boundary_v1';
    final metadataJson = jsonEncode({
      'name': _backupFileName,
      'parents': ['appDataFolder'],
    });
    final multipartBody = StringBuffer()
      ..write('--$boundary\r\n')
      ..write('Content-Type: application/json; charset=UTF-8\r\n\r\n')
      ..write(metadataJson)
      ..write('\r\n--$boundary\r\n')
      ..write('Content-Type: application/json; charset=UTF-8\r\n\r\n')
      ..write(payload.toJsonString())
      ..write('\r\n--$boundary--\r\n');

    final createUri = Uri.parse(_driveUploadBase)
        .replace(queryParameters: {'uploadType': 'multipart'});
    final response = await _http.post(
      createUri,
      headers: {
        ...headers,
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      body: utf8.encode(multipartBody.toString()),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _DriveApiException(response.statusCode, response.body);
    }
    return DateTime.now();
  }

  /// Descarga el respaldo más reciente desde `appDataFolder`, o `null` si aún no existe.
  Future<DriveBackupDownload?> downloadBackup() async {
    final headers = await _getAuthHeaders();
    final existing = await _findBackupFile(headers);
    if (existing == null) return null;

    final downloadUri = Uri.parse('$_driveApiBase/${existing.id}')
        .replace(queryParameters: {'alt': 'media'});
    final response = await _http.get(downloadUri, headers: headers);
    if (response.statusCode != 200) {
      throw _DriveApiException(response.statusCode, response.body);
    }

    final body = utf8.decode(response.bodyBytes);
    final payload = BackupPayload.fromJsonString(body);
    return DriveBackupDownload(
      payload: payload,
      modifiedAt: existing.modifiedAt,
    );
  }
}

class _DriveFileMeta {
  const _DriveFileMeta({required this.id, required this.modifiedAt});
  final String id;
  final DateTime modifiedAt;
}

class _DriveApiException implements Exception {
  const _DriveApiException(this.statusCode, this.body);
  final int statusCode;
  final String body;

  @override
  String toString() => 'Google Drive API error ($statusCode): $body';
}
