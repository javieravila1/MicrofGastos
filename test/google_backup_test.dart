import 'package:flutter_test/flutter_test.dart';
import 'package:microfgastos/data/expense_repository.dart';
import 'package:microfgastos/data/google_drive_backup.dart';
import 'package:microfgastos/logic/bank_connectors.dart';
import 'package:microfgastos/logic/categories.dart';

void main() {
  group('BackupPayload · serialización y claves de sincronización', () {
    test('serializa y restaura gastos, ingresos, origen Nequi y categorías aprendidas', () {
      final d1 = DateTime(2026, 12, 31, 14, 15);
      final d2 = DateTime(2026, 12, 30, 10, 0);

      final items = [
        ExpenseItem(
          id: 1,
          amount: 1600,
          description: 'pan',
          category: ExpenseCategory.comida,
          type: MovementType.expense,
          source: MovementSource.voice,
          date: d1,
          createdAt: d1,
        ),
        ExpenseItem(
          id: 2,
          amount: 50000,
          description: 'Juan Perez',
          category: ExpenseCategory.cobro,
          type: MovementType.income,
          source: MovementSource.nequi,
          externalHash: 'nequi_hash_123',
          status: MovementStatus.confirmed,
          date: d2,
          createdAt: d2,
        ),
      ];

      final payload = BackupPayload(
        schemaVersion: BackupPayload.currentVersion,
        exportedAt: d1,
        movements: items.map(BackupMovementRecord.fromExpenseItem).toList(),
        categoryOverrides: const {
          'expense:matcha': 'chucherias',
          'income:empresa acme': 'salario',
        },
      );

      final jsonStr = payload.toJsonString();
      final decoded = BackupPayload.fromJsonString(jsonStr);

      expect(decoded.schemaVersion, BackupPayload.currentVersion);
      expect(decoded.movements, hasLength(2));
      expect(decoded.categoryOverrides['expense:matcha'], 'chucherias');
      expect(decoded.categoryOverrides['income:empresa acme'], 'salario');

      final firstDraft = decoded.movements[0].toDraft();
      expect(firstDraft.amount, 1600);
      expect(firstDraft.description, 'pan');
      expect(firstDraft.category, ExpenseCategory.comida);
      expect(firstDraft.source, MovementSource.voice);

      final secondDraft = decoded.movements[1].toDraft();
      expect(secondDraft.amount, 50000);
      expect(secondDraft.type, MovementType.income);
      expect(secondDraft.source, MovementSource.nequi);
      expect(secondDraft.externalHash, 'nequi_hash_123');
      expect(decoded.movements[1].syncKey, 'ext:nequi_hash_123');
    });

    test('produce la misma syncKey determinista para el mismo movimiento', () {
      final dt = DateTime(2026, 12, 31, 15, 0);
      final a = ExpenseItem(
        id: 1,
        amount: 20000,
        description: 'almuerzo',
        category: ExpenseCategory.comida,
        date: dt,
        createdAt: dt,
      );
      final b = ExpenseItem(
        id: 99,
        amount: 20000,
        description: 'almuerzo',
        category: ExpenseCategory.comida,
        date: dt,
        createdAt: dt,
      );

      expect(
        BackupMovementRecord.computeSyncKey(a),
        equals(BackupMovementRecord.computeSyncKey(b)),
      );
    });
  });
}
