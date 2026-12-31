import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/google_drive_backup.dart';
import 'app_lock_controller.dart';
import 'providers.dart';

class GoogleBackupState {
  const GoogleBackupState({
    this.initialized = false,
    this.account,
    this.loginGateDismissed = false,
    this.autoSyncEnabled = true,
    this.isBusy = false,
    this.lastSyncedAt,
    this.statusMessage,
    this.needsOAuthSetupHint = false,
  });

  final bool initialized;
  final GoogleAccountProfile? account;
  final bool loginGateDismissed;
  final bool autoSyncEnabled;
  final bool isBusy;
  final DateTime? lastSyncedAt;
  final String? statusMessage;
  final bool needsOAuthSetupHint;

  bool get isConnected => account != null;

  GoogleBackupState copyWith({
    bool? initialized,
    GoogleAccountProfile? account,
    bool clearAccount = false,
    bool? loginGateDismissed,
    bool? autoSyncEnabled,
    bool? isBusy,
    DateTime? lastSyncedAt,
    String? statusMessage,
    bool clearStatusMessage = false,
    bool? needsOAuthSetupHint,
  }) {
    return GoogleBackupState(
      initialized: initialized ?? this.initialized,
      account: clearAccount ? null : (account ?? this.account),
      loginGateDismissed: loginGateDismissed ?? this.loginGateDismissed,
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      isBusy: isBusy ?? this.isBusy,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
      needsOAuthSetupHint: needsOAuthSetupHint ?? this.needsOAuthSetupHint,
    );
  }
}

final googleDriveBackupClientProvider = Provider<GoogleDriveBackupClient>((
  ref,
) {
  return GoogleDriveBackupClient();
});

class GoogleBackupNotifier extends Notifier<GoogleBackupState> {
  static const _prefAutoSync = 'google_backup_auto_sync';
  static const _prefLastSyncedMs = 'google_backup_last_synced_ms';
  static const _prefLoginGateDismissed = 'google_login_gate_dismissed';

  /// Huella SHA-1 fija del keystore permanente de MicrofGastos (útil para OAuth Android).
  static const String releaseSha1 =
      'E9:74:1E:0D:08:22:FD:64:84:BA:B1:10:E1:06:13:CC:4C:B7:D8:3A';
  static const String androidPackageName = 'com.microfgastos.microfgastos';

  Timer? _debounceTimer;
  bool _suppressAutoUpload = false;

  @override
  GoogleBackupState build() {
    ref.onDispose(() {
      _debounceTimer?.cancel();
    });

    // Sincronizar automáticamente a Google Drive cada vez que cambian los movimientos
    // o las categorías aprendidas (con debounce de 3 segundos para agrupar cambios).
    ref.listen(allExpensesProvider, (prev, next) {
      if (prev?.value == null || next.value == null) return;
      _scheduleAutoBackup();
    });
    ref.listen(learnedCategoriesProvider, (prev, next) {
      if (prev?.value == null || next.value == null) return;
      _scheduleAutoBackup();
    });

    Future.microtask(_initialize);
    return const GoogleBackupState();
  }

  Future<void> _initialize() async {
    final repo = ref.read(expenseRepositoryProvider);
    final client = ref.read(googleDriveBackupClientProvider);

    final autoRaw = await repo.getPreference(_prefAutoSync);
    final lastMsRaw = await repo.getPreference(_prefLastSyncedMs);
    final gateRaw = await repo.getPreference(_prefLoginGateDismissed);
    final autoSync = autoRaw == null ? true : autoRaw == 'true';
    final lastMs = lastMsRaw != null ? int.tryParse(lastMsRaw) : null;
    final gateDismissed = gateRaw == 'true';

    GoogleAccountProfile? account;
    try {
      account = await client.signInSilently();
    } catch (_) {
      account = null;
    }

    state = GoogleBackupState(
      initialized: true,
      account: account,
      loginGateDismissed: gateDismissed || account != null,
      autoSyncEnabled: autoSync,
      lastSyncedAt: lastMs != null
          ? DateTime.fromMillisecondsSinceEpoch(lastMs)
          : null,
    );
  }

  Future<void> dismissLoginGate() async {
    await ref
        .read(expenseRepositoryProvider)
        .setPreference(_prefLoginGateDismissed, 'true');
    state = state.copyWith(loginGateDismissed: true, clearStatusMessage: true);
  }

  /// Vincula la cuenta de Google del usuario, restaura respaldo si ya existe en Drive
  /// y sincroniza los registros locales para dejar todo al día.
  Future<bool> connectGoogleAccount() async {
    if (state.isBusy) return false;
    ref.read(appLockProvider.notifier).suppressNextLock();
    state = state.copyWith(
      isBusy: true,
      clearStatusMessage: true,
      needsOAuthSetupHint: false,
    );

    final client = ref.read(googleDriveBackupClientProvider);
    final repo = ref.read(expenseRepositoryProvider);

    try {
      final account = await client.signIn();
      if (account == null) {
        state = state.copyWith(
          isBusy: false,
          statusMessage: 'Inicio de sesión cancelado.',
        );
        return false;
      }

      state = state.copyWith(account: account);

      // 1. Revisar si ya existe un respaldo previo en Google Drive y fusionarlo.
      _suppressAutoUpload = true;
      var restoredText = '';
      try {
        final remote = await client.downloadBackup();
        if (remote != null) {
          final report = await repo.mergeBackupPayload(remote.payload);
          if (report.restoredMovements > 0 || report.restoredOverrides > 0) {
            restoredText =
                ' · Restaurados ${report.restoredMovements} movimientos';
          }
        }
      } finally {
        _suppressAutoUpload = false;
      }

      // 2. Subir estado consolidado (nube + local) para quedar 100% sincronizado.
      final payload = await repo.buildBackupPayload();
      final syncedAt = await client.uploadBackup(payload);
      await repo.setPreference(
        _prefLastSyncedMs,
        syncedAt.millisecondsSinceEpoch.toString(),
      );
      await repo.setPreference(_prefLoginGateDismissed, 'true');

      state = state.copyWith(
        isBusy: false,
        account: account,
        loginGateDismissed: true,
        lastSyncedAt: syncedAt,
        statusMessage: 'Cuenta vinculada y respaldada$restoredText.',
      );
      return true;
    } on PlatformException catch (e) {
      final msg = '${e.code} ${e.message ?? ''}'.toLowerCase();
      final isOAuthMissing =
          msg.contains('sign_in_failed') ||
          msg.contains('10:') ||
          msg.contains('developer_error') ||
          msg.contains('apiexception: 10');

      state = state.copyWith(
        isBusy: false,
        needsOAuthSetupHint: isOAuthMissing,
        statusMessage: isOAuthMissing
            ? 'Falta terminar la autorización OAuth en Google Cloud Console.'
            : 'No se pudo conectar con Google (${e.code}). Revisa tu conexión a internet.',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        statusMessage: 'No se pudo sincronizar con Google Drive. Verifica tu conexión e intenta de nuevo.',
      );
      return false;
    }
  }

  Future<void> disconnectGoogleAccount({bool showLoginScreen = false}) async {
    _debounceTimer?.cancel();
    state = state.copyWith(isBusy: true, clearStatusMessage: true);
    try {
      await ref.read(googleDriveBackupClientProvider).signOut();
    } catch (_) {}
    if (showLoginScreen) {
      await ref
          .read(expenseRepositoryProvider)
          .setPreference(_prefLoginGateDismissed, 'false');
    }
    state = state.copyWith(
      isBusy: false,
      clearAccount: true,
      loginGateDismissed: showLoginScreen ? false : state.loginGateDismissed,
      statusMessage: showLoginScreen
          ? null
          : 'Cuenta desvinculada. Tus datos locales siguen intactos.',
    );
  }

  Future<void> setAutoSyncEnabled(bool enabled) async {
    state = state.copyWith(autoSyncEnabled: enabled);
    await ref
        .read(expenseRepositoryProvider)
        .setPreference(_prefAutoSync, enabled.toString());
    if (enabled && state.isConnected) {
      await backupNow(silent: true);
    }
  }

  Future<void> backupNow({bool silent = false}) async {
    if (!state.isConnected) return;
    if (state.isBusy && !silent) return;

    if (!silent) {
      state = state.copyWith(isBusy: true, clearStatusMessage: true);
    }

    try {
      final repo = ref.read(expenseRepositoryProvider);
      final client = ref.read(googleDriveBackupClientProvider);
      final payload = await repo.buildBackupPayload();
      final syncedAt = await client.uploadBackup(payload);
      await repo.setPreference(
        _prefLastSyncedMs,
        syncedAt.millisecondsSinceEpoch.toString(),
      );

      state = state.copyWith(
        isBusy: false,
        lastSyncedAt: syncedAt,
        statusMessage: silent
            ? null
            : 'Respaldo actualizado (${payload.movements.length} movimientos).',
      );
    } catch (_) {
      if (!silent) {
        state = state.copyWith(
          isBusy: false,
          statusMessage:
              'Sin conexión. Se respaldará automáticamente al volver internet.',
        );
      }
    }
  }

  Future<void> restoreNow() async {
    if (!state.isConnected || state.isBusy) return;
    state = state.copyWith(isBusy: true, clearStatusMessage: true);

    try {
      final repo = ref.read(expenseRepositoryProvider);
      final client = ref.read(googleDriveBackupClientProvider);
      final remote = await client.downloadBackup();

      if (remote == null) {
        state = state.copyWith(
          isBusy: false,
          statusMessage:
              'No hay ningún respaldo previo en esta cuenta de Google.',
        );
        return;
      }

      _suppressAutoUpload = true;
      late RestoreReport report;
      try {
        report = await repo.mergeBackupPayload(remote.payload);
      } finally {
        _suppressAutoUpload = false;
      }

      final message = report.restoredMovements > 0
          ? 'Restaurados ${report.restoredMovements} movimientos (${report.skippedDuplicates} ya estaban guardados).'
          : 'Tus datos locales ya estaban al día con Google Drive.';

      state = state.copyWith(
        isBusy: false,
        lastSyncedAt: remote.modifiedAt,
        statusMessage: message,
      );
    } catch (_) {
      state = state.copyWith(
        isBusy: false,
        statusMessage:
            'No se pudo restaurar desde Google Drive. Revisa tu conexión.',
      );
    }
  }

  void _scheduleAutoBackup() {
    if (_suppressAutoUpload) return;
    if (!state.isConnected || !state.autoSyncEnabled) return;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 3), () {
      backupNow(silent: true);
    });
  }
}

final googleBackupProvider =
    NotifierProvider<GoogleBackupNotifier, GoogleBackupState>(
      GoogleBackupNotifier.new,
    );
