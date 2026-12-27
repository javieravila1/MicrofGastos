import '../data/expense_repository.dart';
import 'categories.dart';
import 'formatters.dart';

enum StatsPeriod {
  week('Semana'),
  month('Mes'),
  year('Año');

  const StatsPeriod(this.label);
  final String label;
}

class ChartBucket {
  const ChartBucket({
    required this.label,
    required this.tooltipTitle,
    required this.expenseTotal,
    required this.incomeTotal,
  });

  final String label;
  final String tooltipTitle;
  final int expenseTotal;
  final int incomeTotal;

  int get total => expenseTotal;
}

class CategoryStat {
  const CategoryStat({
    required this.category,
    required this.total,
    required this.percentage,
    required this.count,
  });

  final ExpenseCategory category;
  final int total;
  final double percentage;
  final int count;
}

class PeakDayStat {
  const PeakDayStat({required this.date, required this.total});

  final DateTime date;
  final int total;
}

class StatsSnapshot {
  const StatsSnapshot({
    required this.period,
    required this.periodOffset,
    required this.periodTitle,
    required this.previousPeriodLabel,
    required this.totalExpenses,
    required this.totalIncome,
    required this.netBalance,
    required this.previousExpenses,
    required this.previousIncome,
    required this.expenseDeltaPercent,
    required this.incomeDeltaPercent,
    required this.savingsRatePercent,
    required this.spentOfIncomeRatio,
    required this.dailyAverageExpense,
    required this.buckets,
    required this.expenseRanking,
    required this.incomeRanking,
    required this.peakDay,
    required this.highestExpense,
    required this.highestIncome,
    required this.insights,
  });

  final StatsPeriod period;
  final int periodOffset;
  final String periodTitle;
  final String previousPeriodLabel;

  final int totalExpenses;
  final int totalIncome;
  final int netBalance;

  final int previousExpenses;
  final int previousIncome;

  /// Variación porcentual de gastos respecto al periodo anterior (`null` si el anterior fue 0).
  final double? expenseDeltaPercent;
  final double? incomeDeltaPercent;

  /// Porcentaje de lo recibido que lograste conservar (`null` si no hubo ingresos).
  final double? savingsRatePercent;

  /// Proporción gastado / recibido (`0.0..1.0+`, `null` si no hubo ingresos).
  final double? spentOfIncomeRatio;

  /// Gasto promedio por día transcurrido del periodo.
  final int dailyAverageExpense;

  final List<ChartBucket> buckets;
  final List<CategoryStat> expenseRanking;
  final List<CategoryStat> incomeRanking;
  final PeakDayStat? peakDay;
  final ExpenseItem? highestExpense;
  final ExpenseItem? highestIncome;

  /// Lectura narrativa creativa en español de Colombia generada localmente.
  final List<String> insights;

  // Compatibilidad con nombres cortos.
  int get total => totalExpenses;
  int get previousTotal => previousExpenses;
  double? get deltaPercent => expenseDeltaPercent;
  List<CategoryStat> get categoryRanking => expenseRanking;
}

StatsSnapshot computeStats(
  List<ExpenseItem> allMovements,
  StatsPeriod period, {
  DateTime? referenceDate,
  int periodOffset = 0,
}) {
  final today = dateOnly(referenceDate ?? DateTime.now());

  late DateTime start;
  late DateTime endExclusive;
  late DateTime prevStart;
  late DateTime prevEndExclusive;
  late String periodTitle;
  late String prevLabel;

  switch (period) {
    case StatsPeriod.week:
      final thisMonday = today.subtract(Duration(days: today.weekday - 1));
      start = thisMonday.add(Duration(days: periodOffset * 7));
      endExclusive = start.add(const Duration(days: 7));
      prevStart = start.subtract(const Duration(days: 7));
      prevEndExclusive = start;
      if (periodOffset == 0) {
        periodTitle = 'Esta semana';
      } else if (periodOffset == -1) {
        periodTitle = 'Semana pasada';
      } else {
        final endInc = endExclusive.subtract(const Duration(days: 1));
        periodTitle =
            '${formatShortDate(start, now: today)} – ${formatShortDate(endInc, now: today)}';
      }
      prevLabel = 'semana anterior';
    case StatsPeriod.month:
      final targetMonth = DateTime(today.year, today.month + periodOffset, 1);
      start = targetMonth;
      endExclusive = DateTime(targetMonth.year, targetMonth.month + 1, 1);
      prevStart = DateTime(targetMonth.year, targetMonth.month - 1, 1);
      prevEndExclusive = start;
      periodTitle = formatMonthYear(targetMonth);
      prevLabel = 'mes anterior';
    case StatsPeriod.year:
      final targetYear = today.year + periodOffset;
      start = DateTime(targetYear, 1, 1);
      endExclusive = DateTime(targetYear + 1, 1, 1);
      prevStart = DateTime(targetYear - 1, 1, 1);
      prevEndExclusive = start;
      periodTitle = '$targetYear';
      prevLabel = 'año anterior';
  }

  final currentExpenses = <ExpenseItem>[];
  final currentIncomes = <ExpenseItem>[];
  var previousExpenses = 0;
  var previousIncome = 0;

  for (final item in allMovements) {
    final day = dateOnly(item.date);
    if (!day.isBefore(start) && day.isBefore(endExclusive)) {
      if (item.isIncome) {
        currentIncomes.add(item);
      } else {
        currentExpenses.add(item);
      }
    } else if (!day.isBefore(prevStart) && day.isBefore(prevEndExclusive)) {
      if (item.isIncome) {
        previousIncome += item.amount;
      } else {
        previousExpenses += item.amount;
      }
    }
  }

  final totalExpenses = currentExpenses.fold<int>(
    0,
    (sum, e) => sum + e.amount,
  );
  final totalIncome = currentIncomes.fold<int>(0, (sum, e) => sum + e.amount);
  final netBalance = totalIncome - totalExpenses;

  final double? expenseDeltaPercent = previousExpenses > 0
      ? ((totalExpenses - previousExpenses) / previousExpenses) * 100.0
      : null;
  final double? incomeDeltaPercent = previousIncome > 0
      ? ((totalIncome - previousIncome) / previousIncome) * 100.0
      : null;

  final double? savingsRatePercent = totalIncome > 0
      ? (netBalance / totalIncome) * 100.0
      : null;
  final double? spentOfIncomeRatio = totalIncome > 0
      ? totalExpenses / totalIncome
      : null;

  // Días transcurridos en el periodo para un promedio diario realista.
  final totalPeriodDays = endExclusive.difference(start).inDays;
  final int elapsedDays;
  if (periodOffset == 0) {
    elapsedDays = (today.difference(start).inDays + 1).clamp(
      1,
      totalPeriodDays,
    );
  } else {
    elapsedDays = totalPeriodDays.clamp(1, 366);
  }
  final dailyAverageExpense = totalExpenses > 0
      ? (totalExpenses / elapsedDays).round()
      : 0;

  // Buckets duales (gastos e ingresos) para gráfico de barras.
  final buckets = <ChartBucket>[];
  switch (period) {
    case StatsPeriod.week:
      for (var i = 0; i < 7; i++) {
        final day = start.add(Duration(days: i));
        final expSum = currentExpenses
            .where((e) => isSameDay(e.date, day))
            .fold<int>(0, (s, e) => s + e.amount);
        final incSum = currentIncomes
            .where((e) => isSameDay(e.date, day))
            .fold<int>(0, (s, e) => s + e.amount);
        buckets.add(
          ChartBucket(
            label: formatWeekdayShort(day.weekday),
            tooltipTitle: formatDayHeading(day, now: today),
            expenseTotal: expSum,
            incomeTotal: incSum,
          ),
        );
      }
    case StatsPeriod.month:
      final daysInMonth = endExclusive.difference(start).inDays;
      final expByDay = <int, int>{};
      final incByDay = <int, int>{};
      for (final item in currentExpenses) {
        expByDay[item.date.day] = (expByDay[item.date.day] ?? 0) + item.amount;
      }
      for (final item in currentIncomes) {
        incByDay[item.date.day] = (incByDay[item.date.day] ?? 0) + item.amount;
      }
      for (var d = 1; d <= daysInMonth; d++) {
        final dayDate = DateTime(start.year, start.month, d);
        buckets.add(
          ChartBucket(
            label: '$d',
            tooltipTitle: formatShortDate(dayDate, now: today),
            expenseTotal: expByDay[d] ?? 0,
            incomeTotal: incByDay[d] ?? 0,
          ),
        );
      }
    case StatsPeriod.year:
      final expByMonth = <int, int>{};
      final incByMonth = <int, int>{};
      for (final item in currentExpenses) {
        expByMonth[item.date.month] =
            (expByMonth[item.date.month] ?? 0) + item.amount;
      }
      for (final item in currentIncomes) {
        incByMonth[item.date.month] =
            (incByMonth[item.date.month] ?? 0) + item.amount;
      }
      for (var m = 1; m <= 12; m++) {
        buckets.add(
          ChartBucket(
            label: formatMonthShort(m),
            tooltipTitle: '${formatMonthShort(m)} ${start.year}',
            expenseTotal: expByMonth[m] ?? 0,
            incomeTotal: incByMonth[m] ?? 0,
          ),
        );
      }
  }

  // Día de mayor gasto del periodo.
  final expByDayMap = <DateTime, int>{};
  for (final item in currentExpenses) {
    final day = dateOnly(item.date);
    expByDayMap[day] = (expByDayMap[day] ?? 0) + item.amount;
  }
  PeakDayStat? peakDay;
  for (final entry in expByDayMap.entries) {
    if (peakDay == null || entry.value > peakDay.total) {
      peakDay = PeakDayStat(date: entry.key, total: entry.value);
    }
  }

  // Gasto e ingreso individual más altos del periodo.
  ExpenseItem? highestExpense;
  for (final item in currentExpenses) {
    if (highestExpense == null || item.amount > highestExpense.amount) {
      highestExpense = item;
    }
  }

  ExpenseItem? highestIncome;
  for (final item in currentIncomes) {
    if (highestIncome == null || item.amount > highestIncome.amount) {
      highestIncome = item;
    }
  }

  // Rankings de categorías.
  final expenseRanking = _buildRanking(currentExpenses, totalExpenses);
  final incomeRanking = _buildRanking(currentIncomes, totalIncome);

  // Informe narrativo creativo en español de Colombia.
  final insights = _buildInsights(
    period: period,
    periodTitle: periodTitle,
    prevLabel: prevLabel,
    totalExpenses: totalExpenses,
    totalIncome: totalIncome,
    netBalance: netBalance,
    savingsRatePercent: savingsRatePercent,
    expenseDeltaPercent: expenseDeltaPercent,
    dailyAverageExpense: dailyAverageExpense,
    expenseRanking: expenseRanking,
    incomeRanking: incomeRanking,
    peakDay: peakDay,
    today: today,
  );

  return StatsSnapshot(
    period: period,
    periodOffset: periodOffset,
    periodTitle: periodTitle,
    previousPeriodLabel: prevLabel,
    totalExpenses: totalExpenses,
    totalIncome: totalIncome,
    netBalance: netBalance,
    previousExpenses: previousExpenses,
    previousIncome: previousIncome,
    expenseDeltaPercent: expenseDeltaPercent,
    incomeDeltaPercent: incomeDeltaPercent,
    savingsRatePercent: savingsRatePercent,
    spentOfIncomeRatio: spentOfIncomeRatio,
    dailyAverageExpense: dailyAverageExpense,
    buckets: buckets,
    expenseRanking: expenseRanking,
    incomeRanking: incomeRanking,
    peakDay: peakDay,
    highestExpense: highestExpense,
    highestIncome: highestIncome,
    insights: insights,
  );
}

List<CategoryStat> _buildRanking(List<ExpenseItem> items, int total) {
  final totals = <ExpenseCategory, int>{};
  final counts = <ExpenseCategory, int>{};
  for (final item in items) {
    totals[item.category] = (totals[item.category] ?? 0) + item.amount;
    counts[item.category] = (counts[item.category] ?? 0) + 1;
  }

  return totals.entries.map((entry) {
    final pct = total > 0 ? (entry.value / total) * 100.0 : 0.0;
    return CategoryStat(
      category: entry.key,
      total: entry.value,
      percentage: pct,
      count: counts[entry.key] ?? 0,
    );
  }).toList()..sort((a, b) => b.total.compareTo(a.total));
}

List<String> _buildInsights({
  required StatsPeriod period,
  required String periodTitle,
  required String prevLabel,
  required int totalExpenses,
  required int totalIncome,
  required int netBalance,
  required double? savingsRatePercent,
  required double? expenseDeltaPercent,
  required int dailyAverageExpense,
  required List<CategoryStat> expenseRanking,
  required List<CategoryStat> incomeRanking,
  required PeakDayStat? peakDay,
  required DateTime today,
}) {
  if (totalExpenses == 0 && totalIncome == 0) {
    return const [];
  }

  final lines = <String>[];

  // 1. Titular de balance: cuánto recibiste vs cuánto gastaste.
  if (totalIncome > 0 && totalExpenses > 0) {
    if (netBalance >= 0) {
      final keptPct = savingsRatePercent!.round();
      lines.add(
        'Recibiste ${formatCop(totalIncome)} y gastaste ${formatCop(totalExpenses)}: '
        'te quedaron ${formatCop(netBalance)} ($keptPct% de lo que te entró).',
      );
    } else {
      lines.add(
        'Recibiste ${formatCop(totalIncome)} pero gastaste ${formatCop(totalExpenses)}: '
        'gastaste ${formatCop(netBalance.abs())} más de lo que te entró.',
      );
    }
  } else if (totalIncome > 0) {
    lines.add(
      'Recibiste ${formatCop(totalIncome)} y no has registrado gastos en este periodo.',
    );
  } else {
    lines.add(
      'Gastaste ${formatCop(totalExpenses)} y aún no registras ingresos en este periodo.',
    );
  }

  // 2. Principal fuente de ingreso y principal fuga de gasto.
  if (incomeRanking.isNotEmpty && expenseRanking.isNotEmpty) {
    final topIn = incomeRanking.first;
    final topOut = expenseRanking.first;
    lines.add(
      'Tu mayor entrada fue ${topIn.category.label} (${formatCop(topIn.total)}) '
      'y en donde más se fue la plata fue ${topOut.category.label} '
      '(${formatCop(topOut.total)}, ${topOut.percentage.round()}%).',
    );
  } else if (expenseRanking.isNotEmpty) {
    final topOut = expenseRanking.first;
    lines.add(
      'Tu mayor gasto se concentró en ${topOut.category.label}: '
      '${formatCop(topOut.total)} (${topOut.percentage.round()}%).',
    );
  } else if (incomeRanking.isNotEmpty) {
    final topIn = incomeRanking.first;
    lines.add(
      'Tu principal entrada vino de ${topIn.category.label}: '
      '${formatCop(topIn.total)} (${topIn.percentage.round()}%).',
    );
  }

  // 3. Destaque especial si recuperaste plata que te debían (Cobro).
  final recovered = incomeRanking
      .where((c) => c.category == ExpenseCategory.cobro)
      .firstOrNull;
  if (recovered != null && recovered.total > 0) {
    lines.add(
      'Recuperaste ${formatCop(recovered.total)} de cobros y plata que te debían.',
    );
  }

  // 4. Ritmo diario y comparación con periodo anterior.
  if (totalExpenses > 0) {
    final avgText =
        'Promedio diario de gasto: ${formatCop(dailyAverageExpense)}';
    if (expenseDeltaPercent != null && expenseDeltaPercent.abs() >= 1) {
      final rounded = expenseDeltaPercent.abs().round();
      final direction = expenseDeltaPercent > 0 ? 'más' : 'menos';
      lines.add('$avgText ($rounded% $direction que $prevLabel).');
    } else if (peakDay != null) {
      lines.add(
        '$avgText. El día más pesado fue ${formatShortDate(peakDay.date, now: today)} '
        '(${formatCop(peakDay.total)}).',
      );
    } else {
      lines.add('$avgText.');
    }
  }

  return lines;
}
