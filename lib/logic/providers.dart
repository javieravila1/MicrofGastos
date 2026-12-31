import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/csv_exporter.dart';
import '../data/database.dart';
import '../data/expense_repository.dart';
import 'bank_notification_parser.dart';
import 'categories.dart';
import 'formatters.dart';
import 'stats_calculator.dart';
import 'voice_parser.dart';

/// Base de datos Drift única para toda la app.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final expenseRepositoryProvider = Provider<ExpenseRepository>((ref) {
  return ExpenseRepository(ref.watch(databaseProvider));
});

/// Servicio aislado del intérprete de voz. Para cambiar a IA en el futuro,
/// solo se reemplaza esta implementación.
final expenseParserProvider = Provider<ExpenseParser>((ref) {
  return const RuleBasedExpenseParser();
});

/// Intérprete estricto y local para notificaciones bancarias (Nequi y bancos).
final bankNotificationParserProvider = Provider<BankNotificationParser>((ref) {
  return const BankNotificationParser();
});

final csvExportServiceProvider = Provider<CsvExportService>((ref) {
  return const CsvExportService();
});

/// Stream reactivo con todos los movimientos CONFIRMADOS (gastos e ingresos).
final allExpensesProvider = StreamProvider<List<ExpenseItem>>((ref) {
  return ref.watch(expenseRepositoryProvider).watchAllExpenses();
});

/// Stream reactivo con movimientos bancarios pendientes de aprobación.
final pendingExpensesProvider = StreamProvider<List<ExpenseItem>>((ref) {
  return ref.watch(expenseRepositoryProvider).watchPendingExpenses();
});

/// Bitácora diagnóstica de últimas notificaciones bancarias procesadas.
final bankCaptureLogsProvider = StreamProvider<List<BankLogEntry>>((ref) {
  return ref.watch(expenseRepositoryProvider).watchRecentBankLogs();
});

/// Diccionario aprendido palabra -> categoría.
final learnedCategoriesProvider = StreamProvider<Map<String, ExpenseCategory>>((
  ref,
) {
  return ref.watch(expenseRepositoryProvider).watchLearnedCategories();
});

/// Resumen rápido del día y balance del mes actual para la pantalla principal.
class HomeSummary {
  const HomeSummary({
    required this.todayExpenses,
    required this.todayIncome,
    required this.monthExpenses,
    required this.monthIncome,
  });

  final int todayExpenses;
  final int todayIncome;
  final int monthExpenses;
  final int monthIncome;

  int get monthBalance => monthIncome - monthExpenses;
  bool get hasMonthActivity => monthExpenses > 0 || monthIncome > 0;
}

final homeSummaryProvider = Provider<HomeSummary>((ref) {
  final movements = ref.watch(allExpensesProvider).value ?? const [];
  final today = dateOnly(DateTime.now());
  var todayExpenses = 0;
  var todayIncome = 0;
  var monthExpenses = 0;
  var monthIncome = 0;

  for (final item in movements) {
    final day = dateOnly(item.date);
    if (isSameDay(day, today)) {
      if (item.isIncome) {
        todayIncome += item.amount;
      } else {
        todayExpenses += item.amount;
      }
    }
    if (day.year == today.year && day.month == today.month) {
      if (item.isIncome) {
        monthIncome += item.amount;
      } else {
        monthExpenses += item.amount;
      }
    }
  }

  return HomeSummary(
    todayExpenses: todayExpenses,
    todayIncome: todayIncome,
    monthExpenses: monthExpenses,
    monthIncome: monthIncome,
  );
});

/// Total gastado hoy en COP.
final todayTotalProvider = Provider<int>((ref) {
  return ref.watch(homeSummaryProvider).todayExpenses;
});

// ---------------------------------------------------------------------------
// Historial y filtros
// ---------------------------------------------------------------------------

enum HistoryPeriodFilter {
  today('Hoy'),
  week('Semana'),
  month('Mes'),
  range('Rango'),
  all('Todo');

  const HistoryPeriodFilter(this.label);
  final String label;
}

enum HistoryTypeFilter {
  all('Todo'),
  expenses('Gastos'),
  incomes('Ingresos');

  const HistoryTypeFilter(this.label);
  final String label;
}

class HistoryFilterState {
  const HistoryFilterState({
    this.period = HistoryPeriodFilter.month,
    this.typeFilter = HistoryTypeFilter.all,
    this.customRange,
    this.category,
    this.searchQuery = '',
  });

  final HistoryPeriodFilter period;
  final HistoryTypeFilter typeFilter;
  final DateTimeRange? customRange;
  final ExpenseCategory? category;
  final String searchQuery;

  HistoryFilterState copyWith({
    HistoryPeriodFilter? period,
    HistoryTypeFilter? typeFilter,
    DateTimeRange? customRange,
    bool clearCustomRange = false,
    ExpenseCategory? category,
    bool clearCategory = false,
    String? searchQuery,
  }) {
    return HistoryFilterState(
      period: period ?? this.period,
      typeFilter: typeFilter ?? this.typeFilter,
      customRange: clearCustomRange ? null : (customRange ?? this.customRange),
      category: clearCategory ? null : (category ?? this.category),
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }
}

class HistoryFilterNotifier extends Notifier<HistoryFilterState> {
  @override
  HistoryFilterState build() => const HistoryFilterState();

  void setPeriod(HistoryPeriodFilter period) {
    state = state.copyWith(
      period: period,
      clearCustomRange: period != HistoryPeriodFilter.range,
    );
  }

  void setTypeFilter(HistoryTypeFilter typeFilter) {
    final currentCat = state.category;
    final clearCat =
        currentCat != null &&
        ((typeFilter == HistoryTypeFilter.expenses && currentCat.isIncome) ||
            (typeFilter == HistoryTypeFilter.incomes && currentCat.isExpense));
    state = state.copyWith(typeFilter: typeFilter, clearCategory: clearCat);
  }

  void setCustomRange(DateTimeRange range) {
    state = state.copyWith(
      period: HistoryPeriodFilter.range,
      customRange: range,
    );
  }

  void setCategory(ExpenseCategory? category) {
    if (category == null) {
      state = state.copyWith(clearCategory: true);
    } else {
      state = state.copyWith(category: category);
    }
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }
}

final historyFilterProvider =
    NotifierProvider<HistoryFilterNotifier, HistoryFilterState>(
      HistoryFilterNotifier.new,
    );

class ExpenseDayGroup {
  const ExpenseDayGroup({
    required this.date,
    required this.expenses,
    required this.totalExpenses,
    required this.totalIncome,
  });

  final DateTime date;
  final List<ExpenseItem> expenses;
  final int totalExpenses;
  final int totalIncome;

  int get netTotal => totalIncome - totalExpenses;
}

class FilteredHistoryResult {
  const FilteredHistoryResult({
    required this.groups,
    required this.totalExpenses,
    required this.totalIncome,
    required this.count,
  });

  final List<ExpenseDayGroup> groups;
  final int totalExpenses;
  final int totalIncome;
  final int count;

  int get netBalance => totalIncome - totalExpenses;
}

final filteredHistoryProvider = Provider<FilteredHistoryResult>((ref) {
  final all = ref.watch(allExpensesProvider).value ?? const [];
  final filter = ref.watch(historyFilterProvider);
  final today = dateOnly(DateTime.now());
  final normalizedQuery = normalizeSpanishText(filter.searchQuery);

  DateTime? start;
  DateTime? endInclusive;

  switch (filter.period) {
    case HistoryPeriodFilter.today:
      start = today;
      endInclusive = today;
    case HistoryPeriodFilter.week:
      start = today.subtract(Duration(days: today.weekday - 1));
      endInclusive = start.add(const Duration(days: 6));
    case HistoryPeriodFilter.month:
      start = DateTime(today.year, today.month, 1);
      endInclusive = DateTime(today.year, today.month + 1, 0);
    case HistoryPeriodFilter.range:
      if (filter.customRange != null) {
        start = dateOnly(filter.customRange!.start);
        endInclusive = dateOnly(filter.customRange!.end);
      }
    case HistoryPeriodFilter.all:
      break;
  }

  final filtered = <ExpenseItem>[];
  for (final item in all) {
    final day = dateOnly(item.date);
    if (start != null && day.isBefore(start)) continue;
    if (endInclusive != null && day.isAfter(endInclusive)) continue;
    if (filter.typeFilter == HistoryTypeFilter.expenses && item.isIncome) {
      continue;
    }
    if (filter.typeFilter == HistoryTypeFilter.incomes && item.isExpense) {
      continue;
    }
    if (filter.category != null && item.category != filter.category) continue;
    if (normalizedQuery.isNotEmpty) {
      final descNorm = normalizeSpanishText(item.description);
      final catNorm = normalizeSpanishText(item.category.label);
      final typeNorm = normalizeSpanishText(item.type.label);
      final sourceNorm = normalizeSpanishText(item.source.label);
      if (!descNorm.contains(normalizedQuery) &&
          !catNorm.contains(normalizedQuery) &&
          !typeNorm.contains(normalizedQuery) &&
          !sourceNorm.contains(normalizedQuery)) {
        continue;
      }
    }
    filtered.add(item);
  }

  final byDay = <DateTime, List<ExpenseItem>>{};
  var totalExpenses = 0;
  var totalIncome = 0;
  for (final item in filtered) {
    final day = dateOnly(item.date);
    byDay.putIfAbsent(day, () => []).add(item);
    if (item.isIncome) {
      totalIncome += item.amount;
    } else {
      totalExpenses += item.amount;
    }
  }

  final sortedDays = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  final groups = sortedDays.map((day) {
    final items = byDay[day]!;
    var dayExp = 0;
    var dayInc = 0;
    for (final e in items) {
      if (e.isIncome) {
        dayInc += e.amount;
      } else {
        dayExp += e.amount;
      }
    }
    return ExpenseDayGroup(
      date: day,
      expenses: items,
      totalExpenses: dayExp,
      totalIncome: dayInc,
    );
  }).toList();

  return FilteredHistoryResult(
    groups: groups,
    totalExpenses: totalExpenses,
    totalIncome: totalIncome,
    count: filtered.length,
  );
});

// ---------------------------------------------------------------------------
// Estadísticas e informes por periodo
// ---------------------------------------------------------------------------

class StatsControlState {
  const StatsControlState({this.period = StatsPeriod.month, this.offset = 0});

  final StatsPeriod period;
  final int offset;

  StatsControlState copyWith({StatsPeriod? period, int? offset}) {
    return StatsControlState(
      period: period ?? this.period,
      offset: offset ?? this.offset,
    );
  }
}

class StatsControlNotifier extends Notifier<StatsControlState> {
  @override
  StatsControlState build() => const StatsControlState();

  void setPeriod(StatsPeriod period) {
    state = StatsControlState(period: period, offset: 0);
  }

  void goPrevious() {
    state = state.copyWith(offset: state.offset - 1);
  }

  void goNext() {
    if (state.offset < 0) {
      state = state.copyWith(offset: state.offset + 1);
    }
  }
}

final statsControlProvider =
    NotifierProvider<StatsControlNotifier, StatsControlState>(
      StatsControlNotifier.new,
    );

final statsSnapshotProvider = Provider<StatsSnapshot>((ref) {
  final all = ref.watch(allExpensesProvider).value ?? const [];
  final ctrl = ref.watch(statsControlProvider);
  return computeStats(all, ctrl.period, periodOffset: ctrl.offset);
});
