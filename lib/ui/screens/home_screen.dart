import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/expense_repository.dart';
import '../../logic/bank_sync_controller.dart';
import '../../logic/formatters.dart';
import '../../logic/google_backup_controller.dart';
import '../../logic/providers.dart';
import '../../logic/receipt_share_controller.dart';
import '../../logic/voice_controller.dart';
import '../theme.dart';
import '../widgets/expense_editor_sheet.dart';
import 'connections_screen.dart';
import 'history_screen.dart';
import 'stats_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    // Inicializar sincronización bancaria, respaldo Google y comprobantes compartidos.
    Future.microtask(() {
      ref.read(bankSyncProvider);
      ref.read(googleBackupProvider);
      ref.read(receiptShareProvider);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(bankSyncProvider.notifier).refreshAndSync();
    }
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
      ref.read(bankSyncProvider.notifier).updateCapturedItemInView(updated);
    }
  }

  void _openStats() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const StatsScreen()));
  }

  void _openConnections() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ConnectionsScreen()));
  }

  Future<void> _openQuickBankEntry(QuickBankEntryRequest request) async {
    if (!mounted) return;
    if (request.helperMessage != null) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(request.helperMessage!),
          duration: const Duration(seconds: 4),
        ),
      );
    }
    final saved = await showExpenseEditorSheet(
      context,
      initialDescription: request.description,
      initialType: request.type,
      initialSource: request.source,
    );
    if (saved != null) {
      ref.read(bankSyncProvider.notifier).notifyCapturedItem(saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ReceiptShareState>(receiptShareProvider, (prev, next) {
      final quick = next.pendingQuickEntry;
      if (quick != null && quick.id != prev?.pendingQuickEntry?.id) {
        ref.read(receiptShareProvider.notifier).consumeQuickEntry();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _openQuickBankEntry(quick);
        });
      }
      final editItem = next.pendingEditItem;
      if (editItem != null &&
          next.pendingEditRequestId != prev?.pendingEditRequestId) {
        ref.read(receiptShareProvider.notifier).consumeEditItem();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _editSavedExpense(editItem);
        });
      }
      final msg = next.feedbackMessage;
      if (msg != null && msg != prev?.feedbackMessage && mounted) {
        ref.read(receiptShareProvider.notifier).clearFeedback();
        final messenger = ScaffoldMessenger.of(context);
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
        );
      }
    });

    final summary = ref.watch(homeSummaryProvider);
    final voice = ref.watch(voiceCaptureProvider);
    final bankSync = ref.watch(bankSyncProvider);
    final googleBackup = ref.watch(googleBackupProvider);
    final pendingBank = ref.watch(pendingExpensesProvider).value ?? const [];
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
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            children: [
              // Barra superior ultra discreta con acceso a Conexiones bancarias.
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _BankStatusPill(
                    active:
                        bankSync.isActivelyListening ||
                        googleBackup.isConnected,
                    pendingCount: pendingBank.length,
                    onTap: _openConnections,
                  ),
                ],
              ),

              // 1. Arriba: total gastado hoy + señal silenciosa del mes.
              const SizedBox(height: 6),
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
                      height: 140,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _buildLiveZone(context, voice),
                      ),
                    ),
                  ],
                ),
              ),

              // 3. Confirmación breve (voz, aviso o captura automática bancaria).
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _buildFeedbackBanner(
                  context,
                  voice: voice,
                  bankSync: bankSync,
                  pendingCount: pendingBank.length,
                ),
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
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              HapticFeedback.lightImpact();
              ref.read(voiceCaptureProvider.notifier).cancelListening();
            },
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: const Text('Borrar'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              visualDensity: VisualDensity.compact,
              foregroundColor: scheme.onSurface,
              side: BorderSide(color: scheme.outlineVariant),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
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

  Widget _buildFeedbackBanner(
    BuildContext context, {
    required VoiceCaptureState voice,
    required BankSyncState bankSync,
    required int pendingCount,
  }) {
    final scheme = Theme.of(context).colorScheme;

    if (voice.phase == VoicePhase.saved && voice.savedExpenses.isNotEmpty) {
      return _SavedItemsCard(
        key: ValueKey(
          'saved_${voice.savedExpenses.map((e) => e.id).join("_")}',
        ),
        headerLabel: voice.savedExpenses.length > 1
            ? '${voice.savedExpenses.length} registros guardados'
            : null,
        items: voice.savedExpenses,
        onUndo: () {
          HapticFeedback.lightImpact();
          ref.read(voiceCaptureProvider.notifier).undoLastSaved();
        },
        onDeleteItem: (item) {
          HapticFeedback.lightImpact();
          ref.read(voiceCaptureProvider.notifier).deleteSavedItem(item);
        },
        onEdit: _editSavedExpense,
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

    // Mostrar aviso breve si se capturaron movimientos automáticamente de Nequi/bancos.
    if (bankSync.recentlyCaptured.isNotEmpty) {
      final first = bankSync.recentlyCaptured.first;
      return _SavedItemsCard(
        key: ValueKey(
          'bank_${bankSync.recentlyCaptured.map((e) => e.id).join("_")}',
        ),
        headerLabel: bankSync.recentlyCaptured.length == 1
            ? 'Capturado automáticamente · ${first.source.label}'
            : '${bankSync.recentlyCaptured.length} capturados automáticamente',
        items: bankSync.recentlyCaptured,
        onUndo: () {
          HapticFeedback.lightImpact();
          ref.read(bankSyncProvider.notifier).undoRecentlyCaptured();
        },
        onDeleteItem: (item) {
          HapticFeedback.lightImpact();
          ref.read(bankSyncProvider.notifier).deleteSingleCaptured(item);
        },
        onEdit: _editSavedExpense,
        onDismiss: () {
          ref.read(bankSyncProvider.notifier).dismissRecentlyCaptured();
        },
      );
    }

    if (pendingCount > 0) {
      return GestureDetector(
        key: ValueKey('pending_$pendingCount'),
        onTap: _openConnections,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Icon(
                Icons.notifications_active_outlined,
                size: 18,
                color: scheme.onSurface,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  pendingCount == 1
                      ? '1 movimiento bancario por confirmar'
                      : '$pendingCount movimientos bancarios por confirmar',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Text(
                'Revisar',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return const SizedBox(key: ValueKey('empty_banner'), height: 0);
  }
}

class _BankStatusPill extends StatelessWidget {
  const _BankStatusPill({
    required this.active,
    required this.pendingCount,
    required this.onTap,
  });

  final bool active;
  final int pendingCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? scheme.primary : Colors.transparent,
                border: active
                    ? null
                    : Border.all(color: scheme.onSurfaceVariant, width: 1.4),
              ),
            ),
            const SizedBox(width: 7),
            Text(
              pendingCount > 0 ? 'Cuenta · $pendingCount' : 'Cuenta',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: active ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedItemsCard extends StatelessWidget {
  const _SavedItemsCard({
    super.key,
    required this.items,
    required this.onUndo,
    required this.onEdit,
    this.onDeleteItem,
    this.headerLabel,
    this.onDismiss,
  });

  final String? headerLabel;
  final List<ExpenseItem> items;
  final VoidCallback onUndo;
  final ValueChanged<ExpenseItem> onEdit;
  final ValueChanged<ExpenseItem>? onDeleteItem;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isMultiple = items.length > 1;
    final first = items.first;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (headerLabel != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    headerLabel!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (onDismiss != null)
                  GestureDetector(
                    onTap: onDismiss,
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
          ],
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
                    color: first.isIncome ? scheme.onPrimary : scheme.onSurface,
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
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: items
                      .map(
                        (item) => InkWell(
                          onTap: () => onEdit(item),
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
                                if (onDeleteItem != null)
                                  IconButton(
                                    onPressed: () => onDeleteItem!(item),
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    tooltip: 'Borrar',
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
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
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: onUndo,
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: Text(isMultiple ? 'Borrar todo' : 'Borrar'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () => onEdit(first),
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
