import 'package:drift/drift.dart';

import '../logic/bank_connectors.dart';
import '../logic/categories.dart';
import 'database.dart';
import 'google_drive_backup.dart';

/// Modelo de dominio inmutable para un movimiento (gasto o ingreso) guardado localmente.
class ExpenseItem {
  const ExpenseItem({
    required this.id,
    required this.amount,
    required this.description,
    required this.category,
    required this.date,
    required this.createdAt,
    this.type = MovementType.expense,
    this.source = MovementSource.voice,
    this.externalHash,
    this.status = MovementStatus.confirmed,
  });

  final int id;
  final int amount;
  final String description;
  final ExpenseCategory category;
  final MovementType type;
  final MovementSource source;
  final String? externalHash;
  final MovementStatus status;
  final DateTime date;
  final DateTime createdAt;

  bool get isIncome => type == MovementType.income;
  bool get isExpense => type == MovementType.expense;
  bool get isPending => status == MovementStatus.pending;
  bool get isConfirmed => status == MovementStatus.confirmed;

  /// Valor con signo: positivo para ingresos, negativo para gastos.
  int get signedAmount => isIncome ? amount : -amount;

  ExpenseItem copyWith({
    int? id,
    int? amount,
    String? description,
    ExpenseCategory? category,
    MovementType? type,
    MovementSource? source,
    String? externalHash,
    MovementStatus? status,
    DateTime? date,
    DateTime? createdAt,
  }) {
    return ExpenseItem(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      description: description ?? this.description,
      category: category ?? this.category,
      type: type ?? this.type,
      source: source ?? this.source,
      externalHash: externalHash ?? this.externalHash,
      status: status ?? this.status,
      date: date ?? this.date,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class ExpenseDraft {
  const ExpenseDraft({
    required this.amount,
    required this.description,
    required this.category,
    required this.date,
    this.type = MovementType.expense,
    this.source = MovementSource.voice,
    this.externalHash,
    this.status = MovementStatus.confirmed,
  });

  final int amount;
  final String description;
  final ExpenseCategory category;
  final MovementType type;
  final MovementSource source;
  final String? externalHash;
  final MovementStatus status;
  final DateTime date;
}

class BankLogEntry {
  const BankLogEntry({
    required this.id,
    required this.bankId,
    required this.title,
    required this.body,
    required this.outcome,
    required this.summary,
    required this.createdAt,
  });

  final int id;
  final String bankId;
  final String title;
  final String body;
  final String outcome;
  final String summary;
  final DateTime createdAt;
}

class ExpenseRepository {
  ExpenseRepository(this._db);

  final AppDatabase _db;

  /// Stream reactivo con todos los movimientos CONFIRMADOS (los pendientes no alteran totales).
  Stream<List<ExpenseItem>> watchAllExpenses() {
    final query = _db.select(_db.expenses)
      ..where((t) => t.status.equals(MovementStatus.confirmed.storageKey))
      ..orderBy([
        (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
      ]);
    return query.watch().map((rows) => rows.map(_mapRow).toList());
  }

  /// Stream reactivo con movimientos bancarios pendientes de aprobación (modo "Revisar antes").
  Stream<List<ExpenseItem>> watchPendingExpenses() {
    final query = _db.select(_db.expenses)
      ..where((t) => t.status.equals(MovementStatus.pending.storageKey))
      ..orderBy([
        (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
      ]);
    return query.watch().map((rows) => rows.map(_mapRow).toList());
  }

  Future<List<ExpenseItem>> getAllExpenses() async {
    final query = _db.select(_db.expenses)
      ..where((t) => t.status.equals(MovementStatus.confirmed.storageKey))
      ..orderBy([
        (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
      ]);
    final rows = await query.get();
    return rows.map(_mapRow).toList();
  }

  Future<bool> hasExternalHash(String hash) async {
    final query = _db.select(_db.expenses)
      ..where((t) => t.externalHash.equals(hash))
      ..limit(1);
    final rows = await query.get();
    return rows.isNotEmpty;
  }

  Future<ExpenseItem?> getExpenseById(int id) async {
    final query = _db.select(_db.expenses)
      ..where((t) => t.id.equals(id))
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row == null ? null : _mapRow(row);
  }

  Future<ExpenseItem?> getLatestBankExpense() async {
    final query = _db.select(_db.expenses)
      ..where(
        (t) =>
            t.source.isNotValue(MovementSource.voice.storageKey) &
            t.source.isNotValue(MovementSource.manual.storageKey),
      )
      ..orderBy([
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
      ])
      ..limit(1);
    final row = await query.getSingleOrNull();
    return row == null ? null : _mapRow(row);
  }

  Future<ExpenseItem> insertExpense(ExpenseDraft draft) async {
    final now = DateTime.now();
    final id = await _db
        .into(_db.expenses)
        .insert(
          ExpensesCompanion.insert(
            amount: draft.amount,
            description: draft.description.trim(),
            category: draft.category.name,
            type: Value(draft.type.name),
            source: Value(draft.source.storageKey),
            externalHash: Value(draft.externalHash),
            status: Value(draft.status.storageKey),
            date: draft.date,
            createdAt: Value(now),
          ),
        );
    return ExpenseItem(
      id: id,
      amount: draft.amount,
      description: draft.description.trim(),
      category: draft.category,
      type: draft.type,
      source: draft.source,
      externalHash: draft.externalHash,
      status: draft.status,
      date: draft.date,
      createdAt: now,
    );
  }

  Future<List<ExpenseItem>> insertExpenses(List<ExpenseDraft> drafts) async {
    if (drafts.isEmpty) return const [];
    return _db.transaction(() async {
      final inserted = <ExpenseItem>[];
      for (final draft in drafts) {
        inserted.add(await insertExpense(draft));
      }
      return inserted;
    });
  }

  Future<void> confirmPendingExpense(int id) async {
    await (_db.update(_db.expenses)..where((t) => t.id.equals(id))).write(
      ExpensesCompanion(status: Value(MovementStatus.confirmed.storageKey)),
    );
  }

  Future<void> confirmAllPending() async {
    await (_db.update(
      _db.expenses,
    )..where((t) => t.status.equals(MovementStatus.pending.storageKey))).write(
      ExpensesCompanion(status: Value(MovementStatus.confirmed.storageKey)),
    );
  }

  Future<void> updateExpense(
    ExpenseItem item, {
    bool rememberCategory = false,
  }) async {
    await _db.transaction(() async {
      await (_db.update(
        _db.expenses,
      )..where((t) => t.id.equals(item.id))).write(
        ExpensesCompanion(
          amount: Value(item.amount),
          description: Value(item.description.trim()),
          category: Value(item.category.name),
          type: Value(item.type.name),
          source: Value(item.source.storageKey),
          status: Value(item.status.storageKey),
          date: Value(item.date),
        ),
      );
      if (rememberCategory) {
        await saveCategoryOverride(
          item.description,
          item.category,
          type: item.type,
        );
      }
    });
  }

  Future<void> deleteExpense(int id) async {
    await (_db.delete(_db.expenses)..where((t) => t.id.equals(id))).go();
  }

  Future<void> deleteExpenses(List<int> ids) async {
    if (ids.isEmpty) return;
    await (_db.delete(_db.expenses)..where((t) => t.id.isIn(ids))).go();
  }

  Future<void> restoreExpense(ExpenseItem item) async {
    await _db
        .into(_db.expenses)
        .insertOnConflictUpdate(
          ExpensesCompanion(
            id: Value(item.id),
            amount: Value(item.amount),
            description: Value(item.description),
            category: Value(item.category.name),
            type: Value(item.type.name),
            source: Value(item.source.storageKey),
            externalHash: Value(item.externalHash),
            status: Value(item.status.storageKey),
            date: Value(item.date),
            createdAt: Value(item.createdAt),
          ),
        );
  }

  Future<void> restoreExpenses(List<ExpenseItem> items) async {
    if (items.isEmpty) return;
    await _db.transaction(() async {
      for (final item in items) {
        await restoreExpense(item);
      }
    });
  }

  static String overrideStorageKey(MovementType type, String normalized) =>
      '${type.name}:$normalized';

  Future<void> saveCategoryOverride(
    String description,
    ExpenseCategory category, {
    MovementType? type,
  }) async {
    final normalized = normalizeSpanishText(description);
    if (normalized.isEmpty) return;
    final effectiveType = type ?? category.type;

    await _db
        .into(_db.categoryOverrides)
        .insertOnConflictUpdate(
          CategoryOverridesCompanion(
            keyword: Value(overrideStorageKey(effectiveType, normalized)),
            category: Value(category.name),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  Future<Map<String, ExpenseCategory>> getLearnedCategories() async {
    final rows = await _db.select(_db.categoryOverrides).get();
    return _mapOverrides(rows);
  }

  Stream<Map<String, ExpenseCategory>> watchLearnedCategories() {
    return _db.select(_db.categoryOverrides).watch().map(_mapOverrides);
  }

  // -------------------------------------------------------------------------
  // Preferencias locales (configuración de conexiones bancarias)
  // -------------------------------------------------------------------------

  Future<String?> getPreference(String key) async {
    final row = await (_db.select(
      _db.appPreferences,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setPreference(String key, String value) async {
    await _db
        .into(_db.appPreferences)
        .insertOnConflictUpdate(
          AppPreferencesCompanion(
            key: Value(key),
            value: Value(value),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  // -------------------------------------------------------------------------
  // Bitácora diagnóstica de notificaciones bancarias (últimas 30)
  // -------------------------------------------------------------------------

  Future<void> addBankLog({
    required String bankId,
    required String title,
    required String body,
    required String outcome,
    required String summary,
  }) async {
    await _db
        .into(_db.bankCaptureLogs)
        .insert(
          BankCaptureLogsCompanion.insert(
            bankId: bankId,
            title: title,
            body: body,
            outcome: outcome,
            summary: summary,
            createdAt: Value(DateTime.now()),
          ),
        );
    // Mantener máximo 30 entradas recientes para no crecer la BD innecesariamente.
    final allLogs =
        await (_db.select(_db.bankCaptureLogs)..orderBy([
              (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
            ]))
            .get();
    if (allLogs.length > 30) {
      final staleIds = allLogs.skip(30).map((e) => e.id).toList();
      await (_db.delete(
        _db.bankCaptureLogs,
      )..where((t) => t.id.isIn(staleIds))).go();
    }
  }

  Stream<List<BankLogEntry>> watchRecentBankLogs() {
    final query = _db.select(_db.bankCaptureLogs)
      ..orderBy([
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
      ])
      ..limit(20);
    return query.watch().map(
      (rows) => rows
          .map(
            (r) => BankLogEntry(
              id: r.id,
              bankId: r.bankId,
              title: r.title,
              body: r.body,
              outcome: r.outcome,
              summary: r.summary,
              createdAt: r.createdAt,
            ),
          )
          .toList(),
    );
  }

  Future<void> clearBankLogs() async {
    await _db.delete(_db.bankCaptureLogs).go();
  }

  // -------------------------------------------------------------------------
  // Respaldo y restauración (Google Drive `appDataFolder`)
  // -------------------------------------------------------------------------

  /// Construye un snapshot completo con todos los movimientos y categorías aprendidas.
  Future<BackupPayload> buildBackupPayload() async {
    final rows =
        await (_db.select(_db.expenses)..orderBy([
              (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
              (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
            ]))
            .get();
    final items = rows.map(_mapRow).toList();
    final overrideRows = await _db.select(_db.categoryOverrides).get();

    return BackupPayload(
      schemaVersion: BackupPayload.currentVersion,
      exportedAt: DateTime.now(),
      movements: items.map(BackupMovementRecord.fromExpenseItem).toList(),
      categoryOverrides: {
        for (final row in overrideRows) row.keyword: row.category,
      },
    );
  }

  /// Fusiona un respaldo de Google Drive en SQLite sin borrar registros locales
  /// y sin duplicar movimientos existentes.
  Future<RestoreReport> mergeBackupPayload(BackupPayload payload) async {
    return _db.transaction(() async {
      final existingRows = await _db.select(_db.expenses).get();
      final existingItems = existingRows.map(_mapRow).toList();

      final knownSyncKeys = <String>{};
      final knownHashes = <String>{};
      for (final item in existingItems) {
        knownSyncKeys.add(BackupMovementRecord.computeSyncKey(item));
        if (item.externalHash != null && item.externalHash!.isNotEmpty) {
          knownHashes.add(item.externalHash!);
        }
      }

      var restoredMovements = 0;
      var skippedDuplicates = 0;

      for (final record in payload.movements) {
        if (record.amount <= 0) continue;
        final isDupByKey =
            record.syncKey.isNotEmpty && knownSyncKeys.contains(record.syncKey);
        final isDupByHash =
            record.externalHash != null &&
            record.externalHash!.isNotEmpty &&
            knownHashes.contains(record.externalHash!);

        if (isDupByKey || isDupByHash) {
          skippedDuplicates++;
          continue;
        }

        final draft = record.toDraft();
        await _db
            .into(_db.expenses)
            .insert(
              ExpensesCompanion.insert(
                amount: draft.amount,
                description: draft.description.trim(),
                category: draft.category.name,
                type: Value(draft.type.name),
                source: Value(draft.source.storageKey),
                externalHash: Value(draft.externalHash),
                status: Value(draft.status.storageKey),
                date: draft.date,
                createdAt: Value(
                  DateTime.fromMillisecondsSinceEpoch(record.createdAtMs),
                ),
              ),
            );
        if (record.syncKey.isNotEmpty) knownSyncKeys.add(record.syncKey);
        if (record.externalHash != null && record.externalHash!.isNotEmpty) {
          knownHashes.add(record.externalHash!);
        }
        restoredMovements++;
      }

      var restoredOverrides = 0;
      for (final entry in payload.categoryOverrides.entries) {
        if (entry.key.trim().isEmpty) continue;
        await _db
            .into(_db.categoryOverrides)
            .insertOnConflictUpdate(
              CategoryOverridesCompanion(
                keyword: Value(entry.key),
                category: Value(entry.value),
                updatedAt: Value(DateTime.now()),
              ),
            );
        restoredOverrides++;
      }

      return RestoreReport(
        restoredMovements: restoredMovements,
        skippedDuplicates: skippedDuplicates,
        restoredOverrides: restoredOverrides,
      );
    });
  }

  Map<String, ExpenseCategory> _mapOverrides(List<CategoryOverride> rows) {
    final result = <String, ExpenseCategory>{};
    for (final row in rows) {
      final isIncomeKey = row.keyword.startsWith('income:');
      result[row.keyword] = ExpenseCategory.fromStorageKey(
        row.category,
        fallbackType: isIncomeKey ? MovementType.income : MovementType.expense,
      );
    }
    return result;
  }

  ExpenseItem _mapRow(Expense row) {
    final type = MovementType.fromStorageKey(row.type);
    return ExpenseItem(
      id: row.id,
      amount: row.amount,
      description: row.description,
      category: ExpenseCategory.fromStorageKey(
        row.category,
        fallbackType: type,
      ),
      type: type,
      source: MovementSource.fromStorageKey(row.source),
      externalHash: row.externalHash,
      status: MovementStatus.fromStorageKey(row.status),
      date: row.date,
      createdAt: row.createdAt,
    );
  }
}
