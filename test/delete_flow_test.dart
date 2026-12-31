import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microfgastos/data/expense_repository.dart';
import 'package:microfgastos/logic/categories.dart';
import 'package:microfgastos/logic/providers.dart';
import 'package:microfgastos/logic/voice_controller.dart';
import 'package:microfgastos/ui/widgets/expense_editor_sheet.dart';

class _FakeDeleteRepository implements ExpenseRepository {
  final List<int> deletedIds = [];
  final List<ExpenseDraft> insertedDrafts = [];
  final List<ExpenseItem> restoredItems = [];

  @override
  Future<void> deleteExpense(int id) async {
    deletedIds.add(id);
  }

  @override
  Future<void> deleteExpenses(List<int> ids) async {
    deletedIds.addAll(ids);
  }

  @override
  Future<void> restoreExpense(ExpenseItem item) async {
    restoredItems.add(item);
  }

  @override
  Future<Map<String, ExpenseCategory>> getLearnedCategories() async => const {};

  @override
  Future<String?> getPreference(String key) async => null;

  @override
  Future<void> setPreference(String key, String value) async {}

  @override
  Future<ExpenseItem> insertExpense(ExpenseDraft draft) async {
    insertedDrafts.add(draft);
    return ExpenseItem(
      id: 99,
      amount: draft.amount,
      description: draft.description,
      category: draft.category,
      type: draft.type,
      date: draft.date,
      createdAt: DateTime.now(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Flujo de borrado en MicrofGastos', () {
    test('VoiceCaptureNotifier.removeDeletedFromView quita un movimiento y limpia al quedar vacío', () {
      final repo = _FakeDeleteRepository();
      final container = ProviderContainer(
        overrides: [expenseRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final now = DateTime(2026, 12, 31, 16, 0);
      final item1 = ExpenseItem(
        id: 1,
        amount: 5000,
        description: 'pan',
        category: ExpenseCategory.comida,
        date: now,
        createdAt: now,
      );
      final item2 = ExpenseItem(
        id: 2,
        amount: 10000,
        description: 'gasolina',
        category: ExpenseCategory.gasolina,
        date: now,
        createdAt: now,
      );

      final notifier = container.read(voiceCaptureProvider.notifier);
      notifier.notifyManualSaved(item1);
      expect(container.read(voiceCaptureProvider).savedExpenses, [item1]);
      expect(container.read(voiceCaptureProvider).phase, VoicePhase.saved);

      // Borrar un ID inexistente no afecta el estado actual.
      notifier.removeDeletedFromView(item2.id);
      expect(container.read(voiceCaptureProvider).savedExpenses, [item1]);
      expect(container.read(voiceCaptureProvider).phase, VoicePhase.saved);

      // Al borrar el último elemento visible vuelve a idle.
      notifier.removeDeletedFromView(item1.id);
      expect(container.read(voiceCaptureProvider).savedExpenses, isEmpty);
      expect(container.read(voiceCaptureProvider).phase, VoicePhase.idle);
    });

    testWidgets(
      'En Nuevo gasto: Borrar limpia los campos y Cancelar cierra sin guardar',
      (tester) async {
        final repo = _FakeDeleteRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [expenseRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => showExpenseEditorSheet(context),
                      child: const Text('Abrir'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Abrir'));
        await tester.pumpAndSettle();

        expect(find.text('Cancelar'), findsOneWidget);

        await tester.enterText(find.byType(TextField).first, '15000');
        await tester.pumpAndSettle();

        final borrarBtn = find.text('Borrar');
        expect(borrarBtn, findsOneWidget);
        await tester.ensureVisible(borrarBtn);
        await tester.pumpAndSettle();
        await tester.tap(borrarBtn);
        await tester.pumpAndSettle();

        final amountField = tester.widget<TextField>(
          find.byType(TextField).first,
        );
        expect(amountField.controller?.text, isEmpty);
        final cancelarBtn = find.text('Cancelar');
        expect(cancelarBtn, findsOneWidget);
        await tester.ensureVisible(cancelarBtn);
        await tester.pumpAndSettle();
        await tester.tap(cancelarBtn);
        await tester.pumpAndSettle();

        expect(find.text('Nuevo gasto'), findsNothing);
        expect(repo.insertedDrafts, isEmpty);
      },
    );

    testWidgets(
      'En Editar gasto: Borrar elimina el registro y cierra la hoja',
      (tester) async {
        final repo = _FakeDeleteRepository();
        final now = DateTime(2026, 12, 31, 16, 0);
        final existing = ExpenseItem(
          id: 42,
          amount: 20000,
          description: 'almuerzo',
          category: ExpenseCategory.comida,
          date: now,
          createdAt: now,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [expenseRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () =>
                          showExpenseEditorSheet(context, existing: existing),
                      child: const Text('Editar'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Editar'));
        await tester.pumpAndSettle();

        expect(find.text('Editar gasto'), findsOneWidget);
        final borrarBtn = find.text('Borrar');
        expect(borrarBtn, findsOneWidget);
        await tester.ensureVisible(borrarBtn);
        await tester.pumpAndSettle();

        await tester.tap(borrarBtn);
        await tester.pumpAndSettle();

        expect(repo.deletedIds, [42]);
        expect(find.text('Editar gasto'), findsNothing);
        expect(find.textContaining('Borrado:'), findsOneWidget);
        expect(find.text('Deshacer'), findsOneWidget);
      },
    );
  });
}
