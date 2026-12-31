import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:microfgastos/data/csv_exporter.dart';
import 'package:microfgastos/data/expense_repository.dart';
import 'package:microfgastos/logic/bank_connectors.dart';
import 'package:microfgastos/logic/categories.dart';
import 'package:microfgastos/logic/stats_calculator.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_CO');
  });

  ExpenseItem item(
    int id,
    int amount,
    String desc,
    ExpenseCategory cat,
    DateTime date, {
    MovementType type = MovementType.expense,
    MovementSource source = MovementSource.voice,
  }) {
    return ExpenseItem(
      id: id,
      amount: amount,
      description: desc,
      category: cat,
      type: type,
      source: source,
      date: date,
      createdAt: date,
    );
  }

  group('Estadísticas e informe creativo con gastos e ingresos', () {
    final ref = DateTime(2026, 12, 27); // Domingo

    test('calcula balance, ingresos, gastos, tasa de ahorro e insights del periodo', () {
      final movements = [
        // Semana actual (lun 21 dic - dom 27 dic 2026)
        item(1, 10000, 'pan', ExpenseCategory.comida, DateTime(2026, 12, 22)),
        item(
          2,
          30000,
          'almuerzo',
          ExpenseCategory.comida,
          DateTime(2026, 12, 22),
        ),
        item(
          3,
          50000,
          'gasolina',
          ExpenseCategory.gasolina,
          DateTime(2026, 12, 24),
        ),
        item(
          4,
          10000,
          'taxi',
          ExpenseCategory.transporte,
          DateTime(2026, 12, 27),
        ),
        // Ingresos semana actual: 250.000
        item(
          10,
          200000,
          'quincena',
          ExpenseCategory.salario,
          DateTime(2026, 12, 21),
          type: MovementType.income,
        ),
        item(
          11,
          50000,
          'Juan',
          ExpenseCategory.cobro,
          DateTime(2026, 12, 25),
          type: MovementType.income,
        ),
        // Semana anterior (lun 14 dic - dom 20 dic 2026): gasto 50.000
        item(
          5,
          50000,
          'mercado',
          ExpenseCategory.mercado,
          DateTime(2026, 12, 16),
        ),
      ];

      final stats = computeStats(
        movements,
        StatsPeriod.week,
        referenceDate: ref,
      );

      expect(stats.totalExpenses, 100000);
      expect(stats.totalIncome, 250000);
      expect(stats.netBalance, 150000);
      expect(stats.savingsRatePercent, closeTo(60.0, 0.01));
      expect(stats.previousExpenses, 50000);
      expect(stats.expenseDeltaPercent, closeTo(100.0, 0.01));
      expect(stats.buckets, hasLength(7));
      expect(stats.buckets[0].incomeTotal, 200000);
      expect(stats.peakDay?.date, DateTime(2026, 12, 24));
      expect(stats.peakDay?.total, 50000);
      expect(stats.highestExpense?.id, 3);
      expect(stats.highestIncome?.id, 10);
      expect(stats.expenseRanking.first.category, ExpenseCategory.gasolina);
      expect(stats.incomeRanking.first.category, ExpenseCategory.salario);
      expect(stats.insights, isNotEmpty);
      expect(
        stats.insights.first,
        contains(r'Recibiste $250.000 y gastaste $100.000'),
      );
      expect(
        stats.insights.any((l) => l.contains(r'Recuperaste $50.000')),
        isTrue,
      );
    });

    test('permite consultar el mes anterior con periodOffset = -1', () {
      final movements = [
        item(
          1,
          500000,
          'quincena',
          ExpenseCategory.salario,
          DateTime(2026, 11, 15),
          type: MovementType.income,
        ),
        item(
          2,
          200000,
          'mercado',
          ExpenseCategory.mercado,
          DateTime(2026, 11, 16),
        ),
        item(3, 50000, 'pan', ExpenseCategory.comida, DateTime(2026, 12, 5)),
      ];

      final nov = computeStats(
        movements,
        StatsPeriod.month,
        referenceDate: ref,
        periodOffset: -1,
      );
      expect(nov.totalIncome, 500000);
      expect(nov.totalExpenses, 200000);
      expect(nov.netBalance, 300000);
    });

    test('agrupa por 12 meses en vista anual con gastos e ingresos', () {
      final movements = [
        item(
          1,
          100000,
          'arriendo',
          ExpenseCategory.servicios,
          DateTime(2026, 1, 5),
        ),
        item(
          2,
          2000000,
          'quincena',
          ExpenseCategory.salario,
          DateTime(2026, 12, 5),
          type: MovementType.income,
        ),
      ];
      final stats = computeStats(
        movements,
        StatsPeriod.year,
        referenceDate: ref,
      );
      expect(stats.buckets, hasLength(12));
      expect(stats.buckets[0].expenseTotal, 100000);
      expect(stats.buckets[11].incomeTotal, 2000000);
      expect(stats.netBalance, 1900000);
    });
  });

  group('Exportación CSV con gastos, ingresos y origen', () {
    test('genera CSV UTF-8 con Tipo, Origen, Monto y Flujo firmado', () {
      const exporter = CsvExportService();
      final csv = exporter.buildCsv([
        item(
          1,
          1600,
          'pan, con queso',
          ExpenseCategory.comida,
          DateTime(2026, 12, 27),
        ),
        item(
          2,
          50000,
          'Juan Perez',
          ExpenseCategory.cobro,
          DateTime(2026, 12, 26),
          type: MovementType.income,
          source: MovementSource.nequi,
        ),
      ]);

      expect(
        csv.startsWith(
          '\uFEFFFecha,Tipo,Descripción,Categoría,Origen,Monto (COP),Flujo (COP)',
        ),
        isTrue,
      );
      expect(
        csv,
        contains('2026-12-27,Gasto,"pan, con queso",Comida,Voz,1600,-1600'),
      );
      expect(
        csv,
        contains('2026-12-26,Ingreso,Juan Perez,Cobro,Nequi,50000,50000'),
      );
    });
  });
}
