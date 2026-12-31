import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/expense_repository.dart';
import '../../logic/categories.dart';
import '../../logic/formatters.dart';
import '../../logic/providers.dart';
import '../theme.dart';
import '../widgets/expense_editor_sheet.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  late final TextEditingController _searchCtrl;

  @override
  void initState() {
    super.initState();
    final initialQuery = ref.read(historyFilterProvider).searchQuery;
    _searchCtrl = TextEditingController(text: initialQuery);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDateRange() async {
    final filter = ref.read(historyFilterProvider);
    final now = DateTime.now();
    final initialRange =
        filter.customRange ??
        DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now);

    final picked = await showDateRangePicker(
      context: context,
      locale: const Locale('es', 'CO'),
      firstDate: DateTime(2020),
      lastDate: now,
      initialDateRange: initialRange,
      saveText: 'Aplicar',
      helpText: 'Seleccionar rango',
    );
    if (picked != null && mounted) {
      ref.read(historyFilterProvider.notifier).setCustomRange(picked);
    }
  }

  Future<void> _showCategorySheet() async {
    final filter = ref.read(historyFilterProvider);
    final current = filter.category;
    final scheme = Theme.of(context).colorScheme;

    final availableCategories = switch (filter.typeFilter) {
      HistoryTypeFilter.expenses => ExpenseCategory.forType(
        MovementType.expense,
      ),
      HistoryTypeFilter.incomes => ExpenseCategory.forType(MovementType.income),
      HistoryTypeFilter.all => ExpenseCategory.values,
    };

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Categoría',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _CategoryOptionChip(
                          label: 'Todas',
                          icon: Icons.apps_rounded,
                          selected: current == null,
                          onTap: () {
                            ref
                                .read(historyFilterProvider.notifier)
                                .setCategory(null);
                            Navigator.of(ctx).pop();
                          },
                        ),
                        ...availableCategories.map(
                          (cat) => _CategoryOptionChip(
                            label: cat.label,
                            icon: cat.icon,
                            selected: current == cat,
                            onTap: () {
                              ref
                                  .read(historyFilterProvider.notifier)
                                  .setCategory(cat);
                              Navigator.of(ctx).pop();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _deleteWithUndo(ExpenseItem item) async {
    final repo = ref.read(expenseRepositoryProvider);
    await repo.deleteExpense(item.id);

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Eliminado: ${item.isIncome ? formatCopSigned(item.amount) : formatCop(item.amount)} · ${item.description}',
        ),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () {
            repo.restoreExpense(item);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(historyFilterProvider);
    final result = ref.watch(filteredHistoryProvider);
    final scheme = Theme.of(context).colorScheme;

    final rangeLabel =
        filter.period == HistoryPeriodFilter.range && filter.customRange != null
        ? '${formatShortDate(filter.customRange!.start)} – ${formatShortDate(filter.customRange!.end)}'
        : 'Rango';

    final String heroAmount;
    final String? subtitleStrip;
    switch (filter.typeFilter) {
      case HistoryTypeFilter.expenses:
        heroAmount = formatCop(result.totalExpenses);
        subtitleStrip = null;
      case HistoryTypeFilter.incomes:
        heroAmount = formatCopSigned(result.totalIncome);
        subtitleStrip = null;
      case HistoryTypeFilter.all:
        if (result.totalIncome > 0) {
          heroAmount = formatCopSigned(result.netBalance);
          subtitleStrip =
              'Recibiste ${formatCop(result.totalIncome)} · Gastaste ${formatCop(result.totalExpenses)}';
        } else {
          heroAmount = formatCop(result.totalExpenses);
          subtitleStrip = null;
        }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Historial')),
      body: Column(
        children: [
          // Encabezado con total actualizado según el filtro.
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      heroAmount,
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1.1,
                        fontFeatures: tabularFigures,
                        color: scheme.onSurface,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      result.count == 1
                          ? '1 movimiento'
                          : '${result.count} movimientos',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                if (subtitleStrip != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitleStrip,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      fontFeatures: tabularFigures,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Selector de tipo: Todo | Gastos | Ingresos.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: HistoryTypeFilter.values.map((t) {
                  final selected = filter.typeFilter == t;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        ref
                            .read(historyFilterProvider.notifier)
                            .setTypeFilter(t);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: BoxDecoration(
                          color: selected ? scheme.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          t.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: selected
                                ? scheme.onPrimary
                                : scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Búsqueda por texto.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              onChanged: (value) => ref
                  .read(historyFilterProvider.notifier)
                  .setSearchQuery(value),
              decoration: InputDecoration(
                hintText: 'Buscar movimiento, categoría o banco',
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                suffixIcon: filter.searchQuery.isNotEmpty
                    ? IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                        onPressed: () {
                          _searchCtrl.clear();
                          ref
                              .read(historyFilterProvider.notifier)
                              .setSearchQuery('');
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Filtros de periodo + categoría.
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                _FilterPill(
                  label: 'Hoy',
                  selected: filter.period == HistoryPeriodFilter.today,
                  onTap: () => ref
                      .read(historyFilterProvider.notifier)
                      .setPeriod(HistoryPeriodFilter.today),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Semana',
                  selected: filter.period == HistoryPeriodFilter.week,
                  onTap: () => ref
                      .read(historyFilterProvider.notifier)
                      .setPeriod(HistoryPeriodFilter.week),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Mes',
                  selected: filter.period == HistoryPeriodFilter.month,
                  onTap: () => ref
                      .read(historyFilterProvider.notifier)
                      .setPeriod(HistoryPeriodFilter.month),
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: rangeLabel,
                  icon: Icons.date_range_rounded,
                  selected: filter.period == HistoryPeriodFilter.range,
                  onTap: _pickDateRange,
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: filter.category?.label ?? 'Categoría',
                  icon: filter.category?.icon ?? Icons.tune_rounded,
                  selected: filter.category != null,
                  onTap: _showCategorySheet,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),

          // Lista agrupada por día con subtotal.
          Expanded(
            child: result.groups.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'Sin movimientos en este filtro',
                        style: TextStyle(
                          fontSize: 15,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 32),
                    itemCount: result.groups.length,
                    itemBuilder: (context, index) {
                      final group = result.groups[index];
                      return _DaySection(
                        group: group,
                        typeFilter: filter.typeFilter,
                        onEdit: (item) =>
                            showExpenseEditorSheet(context, existing: item),
                        onDelete: _deleteWithUndo,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DaySection extends StatelessWidget {
  const _DaySection({
    required this.group,
    required this.typeFilter,
    required this.onEdit,
    required this.onDelete,
  });

  final ExpenseDayGroup group;
  final HistoryTypeFilter typeFilter;
  final ValueChanged<ExpenseItem> onEdit;
  final ValueChanged<ExpenseItem> onDelete;

  String _buildItemSubtitle(ExpenseItem item) {
    final parts = <String>[item.category.label];
    if (item.isIncome) parts.add('Ingreso');
    if (item.source.isBankAuto) parts.add(item.source.label);
    return parts.join(' · ');
  }

  String _subtotalLabel() {
    switch (typeFilter) {
      case HistoryTypeFilter.expenses:
        return formatCop(group.totalExpenses);
      case HistoryTypeFilter.incomes:
        return formatCopSigned(group.totalIncome);
      case HistoryTypeFilter.all:
        if (group.totalIncome > 0 && group.totalExpenses > 0) {
          return '${formatCopSigned(group.totalIncome)} · -${formatCop(group.totalExpenses)}';
        }
        if (group.totalIncome > 0) {
          return formatCopSigned(group.totalIncome);
        }
        return formatCop(group.totalExpenses);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          child: Row(
            children: [
              Text(
                formatDayHeading(group.date),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.1,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Text(
                _subtotalLabel(),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: tabularFigures,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ...group.expenses.map(
          (item) => Dismissible(
            key: ValueKey('expense_${item.id}'),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 24),
              color: scheme.primary,
              child: Icon(
                Icons.delete_outline_rounded,
                color: scheme.onPrimary,
              ),
            ),
            onDismissed: (_) {
              HapticFeedback.lightImpact();
              onDelete(item);
            },
            child: InkWell(
              onTap: () => onEdit(item),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    // Distinción visual Apple monocromática:
                    // Ingresos usan bloque invertido de alto contraste; gastos bloque neutro.
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: item.isIncome
                            ? scheme.primary
                            : scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        item.category.icon,
                        size: 20,
                        color: item.isIncome
                            ? scheme.onPrimary
                            : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              letterSpacing: -0.2,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _buildItemSubtitle(item),
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      item.isIncome
                          ? formatCopSigned(item.amount)
                          : formatCop(item.amount),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: item.isIncome
                            ? FontWeight.w700
                            : FontWeight.w600,
                        letterSpacing: -0.3,
                        fontFeatures: tabularFigures,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 15,
                color: selected ? scheme.onPrimary : scheme.onSurface,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryOptionChip extends StatelessWidget {
  const _CategoryOptionChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? scheme.onPrimary : scheme.onSurface,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
