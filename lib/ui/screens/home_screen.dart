import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/expense_repository.dart';
import '../../logic/formatters.dart';
import '../../logic/providers.dart';
import '../../logic/voice_controller.dart';
import '../theme.dart';
import '../widgets/expense_editor_sheet.dart';
import 'history_screen.dart';
import 'stats_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _openManualEntry({String? initialDescription}) async {
    final saved = await showExpenseEditorSheet(
      context,
      initialDescription: initialDescription,
    );
    if (saved != null) {
      ref.read(voiceCaptureProvider.notifier).notifyManualSaved(saved);
    }
  }

  Future<void> _editSavedExpense(ExpenseItem item) async {
    final updated = await showExpenseEditorSheet(context, existing: item);
    if (updated != null) {
      ref.read(voiceCaptureProvider.notifier).updateSavedExpenseInView(updated);
    }
  }

  void _openStats() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const StatsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(homeSummaryProvider);
    final voice = ref.watch(voiceCaptureProvider);
    final scheme = Theme.of(context).colorScheme;

    if (voice.isListening && !_pulseController.isAnimating) {
      _pulseController.repeat();
    } else if (!voice.isListening && _pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.reset();
    }

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            children: [
              // 1. Arriba: total gastado hoy + señal silenciosa de lo recibido hoy / balance del mes.
              const SizedBox(height: 14),
              Text(
                'Hoy',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 0.1,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Text(
                  formatCop(summary.todayExpenses),
                  key: ValueKey(summary.todayExpenses),
                  style: TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.6,
                    fontFeatures: tabularFigures,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (summary.todayIncome > 0 || summary.monthIncome > 0) ...[
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: _openStats,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      summary.todayIncome > 0
                          ? 'Recibido hoy ${formatCopSigned(summary.todayIncome)} · Mes ${formatCopSigned(summary.monthBalance)}'
                          : 'Balance mes ${formatCopSigned(summary.monthBalance)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        fontFeatures: tabularFigures,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],

              // 2. Centro: botón grande de micrófono + transcripción en vivo.
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _MicButton(
                      isListening: voice.isListening,
                      soundLevel: voice.soundLevel,
                      pulseController: _pulseController,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        ref
                            .read(voiceCaptureProvider.notifier)
                            .toggleListening();
                      },
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 112,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _buildLiveZone(context, voice),
                      ),
                    ),
                  ],
                ),
              ),

              // 3. Confirmación breve o aviso con respaldo manual.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _buildFeedbackBanner(context, voice),
              ),

              const SizedBox(height: 20),

              // 4. Dos accesos discretos: Historial y Estadísticas.
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _DiscreetNavButton(
                    icon: Icons.format_list_bulleted_rounded,
                    label: 'Historial',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const HistoryScreen(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 28),
                  Container(width: 1, height: 18, color: scheme.outlineVariant),
                  const SizedBox(width: 28),
                  _DiscreetNavButton(
                    icon: Icons.bar_chart_rounded,
                    label: 'Estadísticas',
                    onTap: _openStats,
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveZone(BuildContext context, VoiceCaptureState voice) {
    final scheme = Theme.of(context).colorScheme;

    if (voice.isListening) {
      final hasText = voice.liveTranscript.isNotEmpty;
      return Column(
        key: const ValueKey('listening'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            hasText ? '“${voice.liveTranscript}”' : 'Escuchando...',
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: !hasText
                  ? 16
                  : (voice.liveTranscript.length > 48 ? 16 : 19),
              height: 1.3,
              fontWeight: hasText ? FontWeight.w500 : FontWeight.w400,
              letterSpacing: -0.3,
              color: hasText ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Toca para terminar',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ],
      );
    }

    return Text(
      'Di un gasto o plata que recibiste',
      key: const ValueKey('idle_hint'),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 15,
        color: scheme.onSurfaceVariant,
        letterSpacing: -0.1,
      ),
    );
  }

  Widget _buildFeedbackBanner(BuildContext context, VoiceCaptureState voice) {
    final scheme = Theme.of(context).colorScheme;

    if (voice.phase == VoicePhase.saved && voice.savedExpenses.isNotEmpty) {
      final items = voice.savedExpenses;
      final isMultiple = items.length > 1;
      final first = items.first;

      return Container(
        key: ValueKey('saved_${items.map((e) => e.id).join("_")}'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isMultiple)
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: first.isIncome
                          ? scheme.primary
                          : scheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      first.category.icon,
                      size: 15,
                      color: first.isIncome
                          ? scheme.onPrimary
                          : scheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${first.isIncome ? formatCopSigned(first.amount) : formatCop(first.amount)} · ${first.description} · ${first.category.label}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        fontFeatures: tabularFigures,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              )
            else ...[
              Text(
                '${items.length} registros guardados',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: items
                        .map(
                          (item) => InkWell(
                            onTap: () => _editSavedExpense(item),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                      color: item.isIncome
                                          ? scheme.primary
                                          : scheme.surfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Icon(
                                      item.category.icon,
                                      size: 13,
                                      color: item.isIncome
                                          ? scheme.onPrimary
                                          : scheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${item.isIncome ? formatCopSigned(item.amount) : formatCop(item.amount)} · ${item.description} · ${item.category.label}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        fontFeatures: tabularFigures,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    ref.read(voiceCaptureProvider.notifier).undoLastSaved();
                  },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  child: const Text('Deshacer'),
                ),
                const SizedBox(width: 4),
                TextButton(
                  onPressed: () => _editSavedExpense(first),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: scheme.onSurface,
                  ),
                  child: const Text('Editar'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (voice.phase == VoicePhase.notice && voice.noticeMessage != null) {
      final kind = voice.noticeKind;
      final isUndone = kind == VoiceNoticeKind.undone;
      final isPermBlocked = kind == VoiceNoticeKind.permissionPermanentlyDenied;

      return Container(
        key: ValueKey('notice_${kind?.name}_${voice.noticeMessage}'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              voice.noticeMessage!,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                color: scheme.onSurface,
              ),
            ),
            if (!isUndone) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (isPermBlocked)
                    TextButton(
                      onPressed: () {
                        ref
                            .read(voiceCaptureProvider.notifier)
                            .openMicrophoneSettings();
                      },
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: scheme.onSurfaceVariant,
                      ),
                      child: const Text('Abrir ajustes'),
                    ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () => _openManualEntry(
                      initialDescription: kind == VoiceNoticeKind.noAmount
                          ? voice.lastRawTranscript
                          : null,
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Escribir'),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }

    return const SizedBox(key: ValueKey('empty_banner'), height: 0);
  }
}

class _MicButton extends StatelessWidget {
  const _MicButton({
    required this.isListening,
    required this.soundLevel,
    required this.pulseController,
    required this.onTap,
  });

  final bool isListening;
  final double soundLevel;
  final AnimationController pulseController;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const baseSize = 136.0;

    return SizedBox(
      width: 210,
      height: 210,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (isListening)
            AnimatedBuilder(
              animation: pulseController,
              builder: (context, _) {
                final t = pulseController.value;
                final levelBoost = soundLevel * 18.0;
                final outerSize = baseSize + 20 + (t * 46) + levelBoost;
                final outerOpacity = (1.0 - t) * 0.22;
                final innerSize = baseSize + 10 + (levelBoost * 0.8);

                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: outerSize,
                      height: outerSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: outerOpacity),
                          width: 1.5,
                        ),
                      ),
                    ),
                    Container(
                      width: innerSize,
                      height: innerSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.primary.withValues(alpha: 0.08),
                      ),
                    ),
                  ],
                );
              },
            ),
          GestureDetector(
            onTap: onTap,
            child: AnimatedScale(
              scale: isListening ? 0.94 : 1.0,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: Container(
                width: baseSize,
                height: baseSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary,
                  boxShadow: [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.14),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    isListening ? Icons.stop_rounded : Icons.mic_rounded,
                    key: ValueKey(isListening),
                    size: 52,
                    color: scheme.onPrimary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscreetNavButton extends StatelessWidget {
  const _DiscreetNavButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
                letterSpacing: -0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
