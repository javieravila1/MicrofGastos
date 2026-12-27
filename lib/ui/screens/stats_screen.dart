import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../logic/formatters.dart';
import '../../logic/providers.dart';
import '../../logic/stats_calculator.dart';
import '../theme.dart';

class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  bool _exporting = false;

  Future<void> _exportCsv() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final repo = ref.read(expenseRepositoryProvider);
      final exporter = ref.read(csvExportServiceProvider);
      final allMovements = await repo.getAllExpenses();

      if (allMovements.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Aún no hay movimientos para exportar'),
            ),
          );
        }
        return;
      }

      await exporter.exportAndShare(allMovements);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo exportar el archivo CSV')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = ref.watch(statsControlProvider);
    final stats = ref.watch(statsSnapshotProvider);
    final scheme = Theme.of(context).colorScheme;
    final hasAnyData = stats.totalExpenses > 0 || stats.totalIncome > 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Estadísticas')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          // Selector Semana / Mes / Año estilo Apple Segmented Control.
          _PeriodSegmentedControl(
            selected: ctrl.period,
            onChanged: (p) {
              HapticFeedback.selectionClick();
              ref.read(statsControlProvider.notifier).setPeriod(p);
            },
          ),
          const SizedBox(height: 16),

          // Navegador de periodo (< Diciembre 2026 >) para consultar cierres anteriores.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  ref.read(statsControlProvider.notifier).goPrevious();
                },
                icon: const Icon(Icons.chevron_left_rounded),
                visualDensity: VisualDensity.compact,
                tooltip: 'Periodo anterior',
              ),
              Text(
                stats.periodTitle,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: scheme.onSurface,
                ),
              ),
              IconButton(
                onPressed: ctrl.offset < 0
                    ? () {
                        HapticFeedback.selectionClick();
                        ref.read(statsControlProvider.notifier).goNext();
                      }
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
                visualDensity: VisualDensity.compact,
                tooltip: 'Periodo siguiente',
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Tarjeta principal de Balance: Recibiste vs Gastaste + barra de ahorro.
          _BalanceHeroCard(stats: stats),
          const SizedBox(height: 14),

          // Lectura creativa personalizada del periodo.
          if (stats.insights.isNotEmpty) ...[
            _NarrativeReportCard(insights: stats.insights),
            const SizedBox(height: 18),
          ],

          // Gráfico de barras comparativo (Gastos e Ingresos).
          Container(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      Text(
                        stats.period == StatsPeriod.year
                            ? 'Flujo mensual'
                            : 'Flujo diario',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const Spacer(),
                      _LegendDot(label: 'Gastos', filled: true),
                      const SizedBox(width: 12),
                      _LegendDot(label: 'Ingresos', filled: false),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(height: 196, child: _FlowBarChart(stats: stats)),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Destacados en cuadrícula 2x2.
          Row(
            children: [
              Expanded(
                child: _HighlightCard(
                  label: 'Día de mayor gasto',
                  value: stats.peakDay != null
                      ? formatCop(stats.peakDay!.total)
                      : '—',
                  subtitle: stats.peakDay != null
                      ? formatShortDate(stats.peakDay!.date)
                      : 'Sin datos',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _HighlightCard(
                  label: 'Gasto más alto',
                  value: stats.highestExpense != null
                      ? formatCop(stats.highestExpense!.amount)
                      : '—',
                  subtitle: stats.highestExpense != null
                      ? stats.highestExpense!.description
                      : 'Sin datos',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _HighlightCard(
                  label: 'Promedio diario',
                  value: stats.dailyAverageExpense > 0
                      ? formatCop(stats.dailyAverageExpense)
                      : '—',
                  subtitle: stats.dailyAverageExpense > 0
                      ? 'en gastos'
                      : 'Sin datos',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _HighlightCard(
                  label: 'Mayor ingreso',
                  value: stats.highestIncome != null
                      ? formatCopSigned(stats.highestIncome!.amount)
                      : '—',
                  subtitle: stats.highestIncome != null
                      ? stats.highestIncome!.description
                      : 'Sin ingresos',
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),

          // Ranking de gastos por categoría.
          Text(
            'En qué gastaste',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 12),

          if (stats.expenseRanking.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 24),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                hasAnyData
                    ? 'Sin gastos en este periodo'
                    : 'Sin movimientos en este periodo',
                style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
              ),
            )
          else
            Column(
              children: stats.expenseRanking
                  .map((cat) => _CategoryRankingRow(stat: cat, isIncome: false))
                  .toList(),
            ),

          // Ranking de fuentes de ingreso (si hubo ingresos en el periodo).
          if (stats.incomeRanking.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'De dónde entró la plata',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Column(
              children: stats.incomeRanking
                  .map((cat) => _CategoryRankingRow(stat: cat, isIncome: true))
                  .toList(),
            ),
          ],

          const SizedBox(height: 28),

          // Respaldo: un solo botón para exportar todo a CSV.
          OutlinedButton.icon(
            onPressed: _exporting ? null : _exportCsv,
            icon: _exporting
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onSurface,
                    ),
                  )
                : const Icon(Icons.file_download_outlined, size: 19),
            label: Text(
              _exporting ? 'Exportando CSV...' : 'Exportar todo a CSV',
            ),
          ),
        ],
      ),
    );
  }
}

class _BalanceHeroCard extends StatelessWidget {
  const _BalanceHeroCard({required this.stats});

  final StatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasIncome = stats.totalIncome > 0;

    final String heroLabel;
    final String heroValue;
    if (hasIncome) {
      heroLabel = stats.netBalance >= 0 ? 'Te quedaron' : 'Balance del periodo';
      heroValue = formatCopSigned(stats.netBalance);
    } else {
      heroLabel = 'Total gastado';
      heroValue = formatCop(stats.totalExpenses);
    }

    final spentPct = stats.spentOfIncomeRatio != null
        ? (stats.spentOfIncomeRatio! * 100).round()
        : null;
    final savedPct = stats.savingsRatePercent?.round();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heroLabel,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            heroValue,
            style: TextStyle(
              fontSize: 38,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.4,
              fontFeatures: tabularFigures,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),

          // Dos columnas limpias: Recibiste vs Gastaste.
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recibiste',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      stats.totalIncome > 0
                          ? formatCopSigned(stats.totalIncome)
                          : '\$0',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        fontFeatures: tabularFigures,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 32, color: scheme.outlineVariant),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gastaste',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatCop(stats.totalExpenses),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                        fontFeatures: tabularFigures,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Barra proporcional estilo Apple cuando hay ingresos.
          if (hasIncome && stats.spentOfIncomeRatio != null) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: stats.spentOfIncomeRatio!.clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: scheme.outlineVariant,
                valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              stats.netBalance >= 0
                  ? 'Gastaste el $spentPct% de lo que recibiste · Conservaste $savedPct%'
                  : 'Tus gastos superaron lo recibido en ${formatCop(stats.netBalance.abs())}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                fontFeatures: tabularFigures,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],

          const SizedBox(height: 12),
          _ComparisonPill(stats: stats),
        ],
      ),
    );
  }
}

class _ComparisonPill extends StatelessWidget {
  const _ComparisonPill({required this.stats});

  final StatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final delta = stats.expenseDeltaPercent;

    String text;
    if (delta == null) {
      if (stats.totalExpenses == 0) {
        text = 'Sin gastos comparados con ${stats.previousPeriodLabel}';
      } else {
        text = 'Sin gastos registrados en ${stats.previousPeriodLabel}';
      }
    } else {
      final rounded = delta.abs().round();
      final arrow = delta > 0 ? '↑' : (delta < 0 ? '↓' : '→');
      text =
          'Gastos $arrow $rounded% vs ${stats.previousPeriodLabel} (${formatCop(stats.previousExpenses)})';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          fontFeatures: tabularFigures,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _NarrativeReportCard extends StatelessWidget {
  const _NarrativeReportCard({required this.insights});

  final List<String> insights;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: scheme.onPrimary,
              ),
              const SizedBox(width: 8),
              Text(
                'Resumen rápido',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.1,
                  color: scheme.onPrimary.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...insights.asMap().entries.map((entry) {
            final isFirst = entry.key == 0;
            return Padding(
              padding: EdgeInsets.only(top: isFirst ? 0 : 8),
              child: Text(
                entry.value,
                style: TextStyle(
                  fontSize: isFirst ? 15 : 13.5,
                  height: 1.4,
                  fontWeight: isFirst ? FontWeight.w600 : FontWeight.w400,
                  letterSpacing: -0.1,
                  fontFeatures: tabularFigures,
                  color: isFirst
                      ? scheme.onPrimary
                      : scheme.onPrimary.withValues(alpha: 0.85),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.label, required this.filled});

  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: filled
                ? scheme.primary
                : scheme.primary.withValues(alpha: 0.16),
            border: filled
                ? null
                : Border.all(color: scheme.primary, width: 1.3),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _PeriodSegmentedControl extends StatelessWidget {
  const _PeriodSegmentedControl({
    required this.selected,
    required this.onChanged,
  });

  final StatsPeriod selected;
  final ValueChanged<StatsPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: StatsPeriod.values.map((period) {
          final isSelected = period == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(period),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected ? scheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  period.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected ? scheme.onPrimary : scheme.onSurface,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _FlowBarChart extends StatelessWidget {
  const _FlowBarChart({required this.stats});

  final StatsSnapshot stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final buckets = stats.buckets;
    final showIncomeBars = stats.totalIncome > 0;

    final maxVal = buckets.fold<int>(
      0,
      (m, b) => math.max(m, math.max(b.expenseTotal, b.incomeTotal)),
    );
    final chartMaxY = maxVal <= 0 ? 10000.0 : (maxVal * 1.18);

    final double barWidth = switch (stats.period) {
      StatsPeriod.week => showIncomeBars ? 12.0 : 22.0,
      StatsPeriod.month => showIncomeBars ? 3.4 : 6.0,
      StatsPeriod.year => showIncomeBars ? 8.0 : 14.0,
    };

    return BarChart(
      BarChartData(
        maxY: chartMaxY,
        minY: 0,
        alignment: BarChartAlignment.spaceAround,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: chartMaxY / 3,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: scheme.outlineVariant, strokeWidth: 0.7),
        ),
        borderData: FlBorderData(show: false),
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => scheme.primary,
            tooltipBorderRadius: BorderRadius.circular(10),
            tooltipPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 7,
            ),
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final bucket = buckets[group.x];
              final lines = <String>[bucket.tooltipTitle];
              if (bucket.incomeTotal > 0) {
                lines.add('Recibido: ${formatCopSigned(bucket.incomeTotal)}');
              }
              if (bucket.expenseTotal > 0 || bucket.incomeTotal == 0) {
                lines.add('Gastado: ${formatCop(bucket.expenseTotal)}');
              }
              return BarTooltipItem(
                lines.join('\n'),
                TextStyle(
                  color: scheme.onPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: tabularFigures,
                ),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              interval: chartMaxY / 3,
              getTitlesWidget: (value, meta) {
                if (value == meta.max) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    formatCopCompact(value.round()),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 10,
                      fontFeatures: tabularFigures,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              getTitlesWidget: (value, _) {
                final idx = value.toInt();
                if (idx < 0 || idx >= buckets.length) {
                  return const SizedBox.shrink();
                }

                if (stats.period == StatsPeriod.month) {
                  final day = idx + 1;
                  if (day != 1 && day % 5 != 0 && day != buckets.length) {
                    return const SizedBox.shrink();
                  }
                }
                final rawLabel = buckets[idx].label;
                final label = stats.period == StatsPeriod.year
                    ? rawLabel.substring(0, 1)
                    : rawLabel;

                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: List.generate(buckets.length, (i) {
          final bucket = buckets[i];
          final rods = <BarChartRodData>[
            BarChartRodData(
              toY: bucket.expenseTotal.toDouble(),
              width: barWidth,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(4),
              ),
              color: bucket.expenseTotal == 0
                  ? scheme.outlineVariant.withValues(alpha: 0.4)
                  : scheme.primary,
            ),
            if (showIncomeBars)
              BarChartRodData(
                toY: bucket.incomeTotal.toDouble(),
                width: barWidth,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(4),
                ),
                color: bucket.incomeTotal == 0
                    ? Colors.transparent
                    : scheme.primary.withValues(alpha: 0.16),
                borderSide: bucket.incomeTotal == 0
                    ? BorderSide.none
                    : BorderSide(color: scheme.primary, width: 1.2),
              ),
          ];

          return BarChartGroupData(
            x: i,
            barsSpace: stats.period == StatsPeriod.month ? 1 : 3,
            barRods: rods,
          );
        }),
      ),
    );
  }
}

class _HighlightCard extends StatelessWidget {
  const _HighlightCard({
    required this.label,
    required this.value,
    required this.subtitle,
  });

  final String label;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
              fontFeatures: tabularFigures,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _CategoryRankingRow extends StatelessWidget {
  const _CategoryRankingRow({required this.stat, required this.isIncome});

  final CategoryStat stat;
  final bool isIncome;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pctText = '${stat.percentage.round()}%';
    final factor = (stat.percentage / 100.0).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: isIncome ? scheme.primary : scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  stat.category.icon,
                  size: 18,
                  color: isIncome ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  stat.category.label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Text(
                isIncome ? formatCopSigned(stat.total) : formatCop(stat.total),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  fontFeatures: tabularFigures,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 38,
                child: Text(
                  pctText,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 13,
                    fontFeatures: tabularFigures,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: factor,
              minHeight: 4,
              backgroundColor: scheme.surfaceContainer,
              valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}
