import 'package:drift/drift.dart';

import '../logic/categories.dart';
import 'database.dart';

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
  });

  final int id;
  final int amount;
  final String description;
  final ExpenseCategory category;
  final MovementType type;
  final DateTime date;
  final DateTime createdAt;

  bool get isIncome => type == MovementType.income;
  bool get isExpense => type == MovementType.expense;

  /// Valor con signo: positivo para ingresos, negativo para gastos.
  int get signedAmount => isIncome ? amount : -amount;

  ExpenseItem copyWith({
    int? id,
    int? amount,
    String? description,
    ExpenseCategory? category,
    MovementType? type,
    DateTime? date,
    DateTime? createdAt,
  }) {
    return ExpenseItem(
      id: id ?? this.id,
      amount: amount ?? this.amount,
      description: description ?? this.description,
      category: category ?? this.category,
      type: type ?? this.type,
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
  });

  final int amount;
  final String description;
  final ExpenseCategory category;
  final MovementType type;
  final DateTime date;
}

class ExpenseRepository {
  ExpenseRepository(this._db);

  final AppDatabase _db;

  Stream<List<ExpenseItem>> watchAllExpenses() {
    final query = _db.select(_db.expenses)
      ..orderBy([
        (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
      ]);
    return query.watch().map((rows) => rows.map(_mapRow).toList());
  }

  Future<List<ExpenseItem>> getAllExpenses() async {
    final query = _db.select(_db.expenses)
      ..orderBy([
        (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.desc),
      ]);
    final rows = await query.get();
    return rows.map(_mapRow).toList();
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
      date: row.date,
      createdAt: row.createdAt,
    );
  }
}
