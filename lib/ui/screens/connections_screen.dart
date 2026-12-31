import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/expense_repository.dart';
import '../../logic/app_lock_controller.dart';
import '../../logic/bank_connectors.dart';
import '../../logic/bank_sync_controller.dart';
import '../../logic/formatters.dart';
import '../../logic/google_backup_controller.dart';
import '../../logic/providers.dart';
import '../theme.dart';
import '../widgets/expense_editor_sheet.dart';

class ConnectionsScreen extends ConsumerStatefulWidget {
  const ConnectionsScreen({super.key});

  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends ConsumerState<ConnectionsScreen>
    with WidgetsBindingObserver {
  final TextEditingController _testBodyCtrl = TextEditingController();
  BankConnector _testBank = BankConnector.nequi;
  bool _runningTest = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(
      () => ref.read(bankSyncProvider.notifier).refreshAndSync(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _testBodyCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(bankSyncProvider.notifier).refreshAndSync();
    }
  }

  Future<void> _runSimulation({
    required BankConnector bank,
    required String title,
    required String body,
  }) async {
    if (_runningTest) return;
    setState(() => _runningTest = true);
    try {
      final outcome = await ref
          .read(bankSyncProvider.notifier)
          .simulateNotification(bank: bank, title: title, body: body);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(outcome.message),
          duration: const Duration(seconds: 4),
          action: outcome.item != null
              ? SnackBarAction(
                  label: 'Deshacer',
                  onPressed: () {
                    ref
                        .read(expenseRepositoryProvider)
                        .deleteExpense(outcome.item!.id);
                  },
                )
              : null,
        ),
      );
    } finally {
      if (mounted) setState(() => _runningTest = false);
    }
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        content: const Text(
          'Tus movimientos ya están respaldados en Google Drive y seguirán guardados en este celular.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref
        .read(googleBackupProvider.notifier)
        .disconnectGoogleAccount(showLoginScreen: true);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(bankSyncProvider);
    final googleBackup = ref.watch(googleBackupProvider);
    final appLock = ref.watch(appLockProvider);
    final pending = ref.watch(pendingExpensesProvider).value ?? const [];
    final logs = ref.watch(bankCaptureLogsProvider).value ?? const [];
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Cuenta y conexiones')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
        children: [
          // 0. Cuenta de Google y respaldo privado en Google Drive.
          Text(
            'Cuenta de Google',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          _GoogleBackupSection(
            backup: googleBackup,
            onConnect: () {
              HapticFeedback.selectionClick();
              ref.read(googleBackupProvider.notifier).connectGoogleAccount();
            },
            onDisconnect: () {
              HapticFeedback.lightImpact();
              _confirmSignOut();
            },
            onToggleAutoSync: (val) {
              HapticFeedback.selectionClick();
              ref.read(googleBackupProvider.notifier).setAutoSyncEnabled(val);
            },
            onBackupNow: () {
              HapticFeedback.selectionClick();
              ref.read(googleBackupProvider.notifier).backupNow();
            },
            onRestoreNow: () {
              HapticFeedback.selectionClick();
              ref.read(googleBackupProvider.notifier).restoreNow();
            },
          ),

          const SizedBox(height: 26),

          // 0.5. Seguridad biométrica (huella dactilar / PIN del teléfono).
          Text(
            'Seguridad',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          _BiometricSecuritySection(
            lock: appLock,
            onToggle: (enabled) {
              HapticFeedback.selectionClick();
              ref.read(appLockProvider.notifier).setBiometricEnabled(enabled);
            },
            onSelectTimeout: (timeout) {
              HapticFeedback.selectionClick();
              ref.read(appLockProvider.notifier).setLockTimeout(timeout);
            },
            onLockNow: () {
              HapticFeedback.selectionClick();
              ref.read(appLockProvider.notifier).lockNow();
            },
          ),

          const SizedBox(height: 26),

          // 1. Tarjeta de estado en vivo + permiso Android (Nequi y bancos).
          Text(
            'Bancos y billeteras',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          _StatusHeroCard(
            sync: sync,
            onOpenNotificationSettings: () {
              HapticFeedback.selectionClick();
              ref.read(appLockProvider.notifier).suppressNextLock();
              ref
                  .read(bankSyncProvider.notifier)
                  .openNotificationAccessSettings();
            },
            onOpenAppDetails: () {
              HapticFeedback.selectionClick();
              ref.read(appLockProvider.notifier).suppressNextLock();
              ref.read(bankSyncProvider.notifier).openAppDetailsSettings();
            },
            onOpenAutostartSettings: () {
              HapticFeedback.selectionClick();
              ref.read(appLockProvider.notifier).suppressNextLock();
              ref.read(bankSyncProvider.notifier).openAutostartSettings();
            },
            onReconnectListener: () async {
              HapticFeedback.mediumImpact();
              final ok = await ref
                  .read(bankSyncProvider.notifier)
                  .reconnectListener();
              if (!context.mounted) return;
              final messenger = ScaffoldMessenger.of(context);
              messenger.clearSnackBars();
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    ok ? 'Servicio bancario reconectado en vivo.' : 'Xiaomi/Android bloqueó el servicio. Activa "Inicio automático" para MicrofGastos.',
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 12),
          _NequiReceiptTipCard(
            onRequestQuickAlerts: () async {
              HapticFeedback.selectionClick();
              ref.read(appLockProvider.notifier).suppressNextLock();
              final status = await Permission.notification.request();
              if (status.isGranted) {
                final shown = await ref
                    .read(bankSyncProvider.notifier)
                    .testQuickReplyPrompt();
                if (!context.mounted) return;
                final messenger = ScaffoldMessenger.of(context);
                messenger.clearSnackBars();
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      shown
                          ? '¡Listo! Mira arriba la notificación de prueba y responde un monto ahí mismo.'
                          : 'Avisos rápidos activados para envíos Nequi sin monto.',
                    ),
                  ),
                );
              } else {
                if (!context.mounted) return;
                final messenger = ScaffoldMessenger.of(context);
                messenger.clearSnackBars();
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Activa las notificaciones de MicrofGastos en Ajustes para recibir la respuesta rápida.',
                    ),
                  ),
                );
              }
            },
          ),

          // 2. Bandeja de pendientes (solo visible si hay movimientos por aprobar).
          if (pending.isNotEmpty) ...[
            const SizedBox(height: 24),
            _PendingInboxSection(
              items: pending,
              onConfirm: (item) async {
                HapticFeedback.selectionClick();
                await ref
                    .read(expenseRepositoryProvider)
                    .confirmPendingExpense(item.id);
              },
              onConfirmAll: () async {
                HapticFeedback.mediumImpact();
                await ref.read(expenseRepositoryProvider).confirmAllPending();
              },
              onEdit: (item) => showExpenseEditorSheet(context, existing: item),
              onDiscard: (item) async {
                HapticFeedback.lightImpact();
                await ref
                    .read(expenseRepositoryProvider)
                    .deleteExpense(item.id);
              },
            ),
          ],

          const SizedBox(height: 24),

          // 3. Control maestro y modo de registro.
          Text(
            'Comportamiento',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                SwitchListTile(
                  value: sync.captureEnabled,
                  onChanged: (value) {
                    HapticFeedback.selectionClick();
                    ref
                        .read(bankSyncProvider.notifier)
                        .setCaptureEnabled(value);
                  },
                  title: Text(
                    'Captura automática',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'Detecta transferencias en segundo plano sin abrir la app',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                ),
                Divider(height: 1, color: scheme.outlineVariant),
                SwitchListTile(
                  value: sync.smsEmailCaptureEnabled,
                  onChanged: (value) {
                    HapticFeedback.selectionClick();
                    ref
                        .read(bankSyncProvider.notifier)
                        .setSmsEmailCaptureEnabled(value);
                  },
                  title: Text(
                    'Leer SMS y correos de bancos (Bre-B)',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'Captura alertas SMS/Gmail de Bre-B, Nequi y tus bancos activos; ignora chats y correos personales',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                ),
                Divider(height: 1, color: scheme.outlineVariant),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Al detectar un movimiento',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: BankCaptureMode.values.map((mode) {
                            final selected = sync.mode == mode;
                            return Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  ref
                                      .read(bankSyncProvider.notifier)
                                      .setMode(mode);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? scheme.primary
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    mode.label,
                                    style: TextStyle(
                                      fontSize: 13.5,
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
                      const SizedBox(height: 8),
                      Text(
                        sync.mode == BankCaptureMode.automatic
                            ? 'Se guarda al instante en tu balance e historial con opción de editar o deshacer.'
                            : 'Se guarda en la bandeja superior hasta que confirmes con un toque.',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // 4. Lista de bancos/billeteras autorizadas (Nequi + 4 bancos colombianos).
          Text(
            'Billeteras y bancos autorizados',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: BankConnector.values.asMap().entries.map((entry) {
                final idx = entry.key;
                final bank = entry.value;
                final enabled = sync.enabledBanks.contains(bank);
                return Column(
                  children: [
                    if (idx > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color: scheme.outlineVariant,
                      ),
                    SwitchListTile(
                      value: enabled,
                      onChanged: sync.captureEnabled
                          ? (val) {
                              HapticFeedback.selectionClick();
                              ref
                                  .read(bankSyncProvider.notifier)
                                  .toggleBank(bank, val);
                            }
                          : null,
                      title: Text(
                        bank.displayName,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      subtitle: Text(
                        bank.subtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 24),

          // 5. Probador en vivo para validar alertas de Nequi sin mover dinero real.
          Text(
            'Probar detección',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Simula una notificación real para comprobar cómo MicrofGastos clasifica y filtra spam:',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _QuickTestChip(
                      label: 'Ingreso Nequi +\$50.000',
                      onTap: () => _runSimulation(
                        bank: BankConnector.nequi,
                        title: '¡Te enviaron plata!',
                        body: 'Juan Perez te envió \$50.000 a tu Nequi',
                      ),
                    ),
                    _QuickTestChip(
                      label: 'Bre-B SMS \$8.000',
                      onTap: () => _runSimulation(
                        bank: BankConnector.nequi,
                        title: 'Nequi · SMS',
                        body: 'Te contamos que el envío de plata por \$8.000 fue exitoso. Puedes revisar en tus movimientos el detalle del envío.',
                      ),
                    ),
                    _QuickTestChip(
                      label: 'Envío Nequi \$25.000',
                      onTap: () => _runSimulation(
                        bank: BankConnector.nequi,
                        title: 'Enviaste plata',
                        body: 'Enviaste \$25.000 a Carlos Gomez',
                      ),
                    ),
                    _QuickTestChip(
                      label: 'Compra D1 \$18.500',
                      onTap: () => _runSimulation(
                        bank: BankConnector.nequi,
                        title: 'Pago exitoso',
                        body: 'Pagaste \$18.500 en D1 con tu Nequi',
                      ),
                    ),
                    _QuickTestChip(
                      label: 'Promo Nequi (ignorar)',
                      onTap: () => _runSimulation(
                        bank: BankConnector.nequi,
                        title: '¡Gana \$1.000.000 con Nequi!',
                        body:
                            'Pide tu Préstamo Propulsor preaprobado hoy mismo',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _testBodyCtrl,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: scheme.surface,
                    hintText:
                        'O pega aquí una notificación real de ${_testBank.displayName}',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    DropdownButtonHideUnderline(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: DropdownButton<BankConnector>(
                          value: _testBank,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurface,
                          ),
                          items: BankConnector.values
                              .map(
                                (b) => DropdownMenuItem(
                                  value: b,
                                  child: Text(b.displayName),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) setState(() => _testBank = val);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _runningTest
                            ? null
                            : () {
                                final txt = _testBodyCtrl.text.trim();
                                if (txt.isEmpty) return;
                                _testBodyCtrl.clear();
                                _runSimulation(
                                  bank: _testBank,
                                  title: _testBank.displayName,
                                  body: txt,
                                );
                              },
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        child: const Text('Probar texto'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 6. Bitácora diagnóstica compacta (útil para revisar alertas capturadas/ignoradas).
          if (logs.isNotEmpty) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                Text(
                  'Últimos eventos detectados',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    ref.read(expenseRepositoryProvider).clearBankLogs();
                  },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: scheme.onSurfaceVariant,
                  ),
                  child: const Text('Limpiar'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: logs.take(8).toList().asMap().entries.map((entry) {
                  final idx = entry.key;
                  final log = entry.value;
                  final bankName =
                      BankConnector.fromId(log.bankId)?.displayName ??
                      log.bankId;
                  final statusLabel = switch (log.outcome) {
                    'saved' => 'Guardado',
                    'pending' => 'Pendiente',
                    'duplicate' => 'Duplicado',
                    _ => 'Ignorada',
                  };
                  return Column(
                    children: [
                      if (idx > 0)
                        Divider(
                          height: 1,
                          indent: 16,
                          endIndent: 16,
                          color: scheme.outlineVariant,
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    log.summary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight:
                                          log.outcome == 'saved' ||
                                              log.outcome == 'pending'
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      fontFeatures: tabularFigures,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$bankName · ${log.body.isNotEmpty ? log.body : log.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: log.outcome == 'saved'
                                    ? scheme.primary
                                    : scheme.surface,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                statusLabel,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: log.outcome == 'saved'
                                      ? scheme.onPrimary
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],

          const SizedBox(height: 20),
          Text(
            'Privacidad: MicrofGastos nunca pide claves bancarias ni envía tus notificaciones a internet. Todo se procesa localmente en tu teléfono.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusHeroCard extends StatelessWidget {
  const _StatusHeroCard({
    required this.sync,
    required this.onOpenNotificationSettings,
    required this.onOpenAppDetails,
    required this.onOpenAutostartSettings,
    required this.onReconnectListener,
  });

  final BankSyncState sync;
  final VoidCallback onOpenNotificationSettings;
  final VoidCallback onOpenAppDetails;
  final VoidCallback onOpenAutostartSettings;
  final VoidCallback onReconnectListener;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = sync.isActivelyListening;

    if (active) {
      final bankNames = sync.enabledBanks.map((b) => b.displayName).join(', ');
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scheme.onPrimary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'ESCUCHANDO EN VIVO · 100% LOCAL',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: scheme.onPrimary.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Escuchando $bankNames',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                color: scheme.onPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Cuando recibas o envíes plata, se registrará en modo ${sync.mode.label.toLowerCase()} incluso con la app cerrada.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.38,
                color: scheme.onPrimary.withValues(alpha: 0.84),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: onOpenAutostartSettings,
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.onPrimary,
                side: BorderSide(
                  color: scheme.onPrimary.withValues(alpha: 0.35),
                ),
                minimumSize: const Size(double.infinity, 40),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Inicio automático Xiaomi / POCO'),
            ),
          ],
        ),
      );
    }

    if (sync.needsRebind) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: scheme.onSurface.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.sync_problem_rounded,
                  size: 16,
                  color: scheme.onSurface,
                ),
                const SizedBox(width: 8),
                Text(
                  'SERVICIO PAUSADO POR EL SISTEMA',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Falta reactivar el servicio en segundo plano',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'El permiso está activo, pero Xiaomi / Android desconectó el servicio al actualizar la app. Activa "Inicio automático" para MicrofGastos y luego toca "Reconectar ahora".',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: onOpenAutostartSettings,
              child: const Text('1. Activar Inicio automático (Xiaomi/POCO)'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: onReconnectListener,
              child: const Text('2. Reconectar servicio ahora'),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.onSurface, width: 1.6),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                sync.hasPermission ? 'PAUSADO' : 'PERMISO REQUERIDO',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            sync.hasPermission
                ? 'Captura automática en pausa'
                : 'Conecta tus alertas de Nequi',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            sync.hasPermission
                ? 'Activa el interruptor abajo y selecciona al menos un banco.'
                : 'Autoriza el acceso a notificaciones de Android para detectar transferencias y pagos automáticamente sin pedir tus claves.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (!sync.hasPermission) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onOpenNotificationSettings,
              child: const Text('Activar acceso a notificaciones'),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '¿Android te muestra "Configuración restringida"?',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '1. Toca "Abrir ajustes de la app" abajo.\n'
                    '2. Toca el menú ⋮ (arriba a la derecha) → "Permitir configuración restringida".\n'
                    '3. Vuelve aquí y activa el permiso arriba.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: onOpenAppDetails,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 40),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Abrir ajustes de la app'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PendingInboxSection extends StatelessWidget {
  const _PendingInboxSection({
    required this.items,
    required this.onConfirm,
    required this.onConfirmAll,
    required this.onEdit,
    required this.onDiscard,
  });

  final List<ExpenseItem> items;
  final ValueChanged<ExpenseItem> onConfirm;
  final VoidCallback onConfirmAll;
  final ValueChanged<ExpenseItem> onEdit;
  final ValueChanged<ExpenseItem> onDiscard;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Por confirmar (${items.length})',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: onConfirmAll,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: const Text('Confirmar todos'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ...items.map(
          (item) => Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: item.isIncome ? scheme.primary : scheme.surface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        item.category.icon,
                        size: 17,
                        color: item.isIncome
                            ? scheme.onPrimary
                            : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                          Text(
                            '${item.category.label} · ${item.source.label}',
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      item.isIncome
                          ? formatCopSigned(item.amount)
                          : formatCop(item.amount),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        fontFeatures: tabularFigures,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => onDiscard(item),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: scheme.onSurfaceVariant,
                      ),
                      child: const Text('Descartar'),
                    ),
                    TextButton(
                      onPressed: () => onEdit(item),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: scheme.onSurface,
                      ),
                      child: const Text('Editar'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton(
                      onPressed: () => onConfirm(item),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('Confirmar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _GoogleBackupSection extends StatefulWidget {
  const _GoogleBackupSection({
    required this.backup,
    required this.onConnect,
    required this.onDisconnect,
    required this.onToggleAutoSync,
    required this.onBackupNow,
    required this.onRestoreNow,
  });

  final GoogleBackupState backup;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final ValueChanged<bool> onToggleAutoSync;
  final VoidCallback onBackupNow;
  final VoidCallback onRestoreNow;

  @override
  State<_GoogleBackupSection> createState() => _GoogleBackupSectionState();
}

class _GoogleBackupSectionState extends State<_GoogleBackupSection> {
  bool _showSetupGuide = false;

  String _formatSyncTime(DateTime dt) {
    final dayLabel = formatShortDate(dt);
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$dayLabel · $hour:$minute';
  }

  void _copyValue(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copiado'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final backup = widget.backup;
    final scheme = Theme.of(context).colorScheme;
    final showGuide = _showSetupGuide || backup.needsOAuthSetupHint;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (backup.isConnected) ...[
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.cloud_done_outlined,
                    size: 19,
                    color: scheme.onPrimary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        backup.account!.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        backup.lastSyncedAt != null
                            ? 'Último respaldo: ${_formatSyncTime(backup.lastSyncedAt!)}'
                            : 'Carpeta privada de Google Drive',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (backup.isBusy)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onSurface,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SwitchListTile(
              value: backup.autoSyncEnabled,
              onChanged: widget.onToggleAutoSync,
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Respaldar automáticamente',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
              subtitle: Text(
                'Guarda cambios en tu Drive al registrar o editar',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: backup.isBusy ? null : widget.onBackupNow,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Respaldar ahora'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: backup.isBusy ? null : widget.onRestoreNow,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Restaurar'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: backup.isBusy ? null : widget.onDisconnect,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: scheme.onSurfaceVariant,
                ),
                child: const Text('Cerrar sesión'),
              ),
            ),
          ] else ...[
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.cloud_outlined,
                    size: 19,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Vincula tu cuenta de Google',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Respaldo automático en tu Drive privado para no perder datos al cambiar de celular.',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: backup.isBusy ? null : widget.onConnect,
              icon: backup.isBusy
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.onPrimary,
                      ),
                    )
                  : const Icon(Icons.login_rounded, size: 18),
              label: Text(
                backup.isBusy ? 'Conectando...' : 'Conectar con Google',
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () =>
                    setState(() => _showSetupGuide = !_showSetupGuide),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: scheme.onSurfaceVariant,
                ),
                child: Text(
                  showGuide
                      ? 'Ocultar datos de configuración OAuth'
                      : 'Datos para activar Google Drive (una sola vez)',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            if (showGuide) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Configuración única gratis en Google Cloud Console:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '1. Activa Google Drive API.\n'
                      '2. En Pantalla de consentimiento OAuth (Externo → Prueba), agrega tu correo Gmail.\n'
                      '3. Crea una credencial ID de cliente OAuth → Android con estos datos:',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _copyValue(
                              context,
                              'Paquete',
                              GoogleBackupNotifier.androidPackageName,
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 36),
                              textStyle: const TextStyle(fontSize: 12),
                            ),
                            child: const Text('Copiar paquete'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _copyValue(
                              context,
                              'SHA-1',
                              GoogleBackupNotifier.releaseSha1,
                            ),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 36),
                              textStyle: const TextStyle(fontSize: 12),
                            ),
                            child: const Text('Copiar SHA-1'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
          if (backup.statusMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              backup.statusMessage!,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NequiReceiptTipCard extends StatelessWidget {
  const _NequiReceiptTipCard({required this.onRequestQuickAlerts});

  final VoidCallback onRequestQuickAlerts;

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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.receipt_long_rounded,
                size: 18,
                color: scheme.onSurface,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Respuesta rápida para envíos Nequi (tipo WhatsApp)',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Como Nequi no incluye el monto al enviar plata, MicrofGastos te saca un aviso al instante donde respondes ahí mismo (ej: "25 mil a Juan" o "15000") sin abrir la app.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: onRequestQuickAlerts,
            icon: const Icon(Icons.reply_rounded, size: 17),
            label: const Text('Activar y probar respuesta rápida ahora'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 42),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BiometricSecuritySection extends StatelessWidget {
  const _BiometricSecuritySection({
    required this.lock,
    required this.onToggle,
    required this.onSelectTimeout,
    required this.onLockNow,
  });

  final AppLockState lock;
  final ValueChanged<bool> onToggle;
  final ValueChanged<AppLockTimeout> onSelectTimeout;
  final VoidCallback onLockNow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: lock.biometricEnabled
                      ? scheme.primary
                      : scheme.surface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.fingerprint_rounded,
                  size: 20,
                  color: lock.biometricEnabled
                      ? scheme.onPrimary
                      : scheme.onSurface,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Desbloqueo con huella',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !lock.biometricAvailable
                          ? 'Registra una huella o PIN en Ajustes de Android para activarlo.'
                          : lock.biometricEnabled
                          ? 'Activo · Pide huella ${lock.timeout.label.toLowerCase()}.'
                          : 'Desactivado: entras directo al micrófono sin pedir huella.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: lock.biometricEnabled,
                onChanged: (!lock.biometricAvailable || lock.isAuthenticating)
                    ? null
                    : onToggle,
              ),
            ],
          ),
          if (lock.biometricEnabled) ...[
            const SizedBox(height: 12),
            Text(
              'Frecuencia',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: AppLockTimeout.values.map((t) {
                final selected = lock.timeout == t;
                return GestureDetector(
                  onTap: () => onSelectTimeout(t),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? scheme.primary : scheme.surface,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      t.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: selected ? scheme.onPrimary : scheme.onSurface,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: lock.isAuthenticating ? null : onLockNow,
                icon: const Icon(Icons.lock_outline_rounded, size: 16),
                label: const Text('Probar bloqueo ahora'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          if (lock.statusMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              lock.statusMessage!,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickTestChip extends StatelessWidget {
  const _QuickTestChip({required this.label, required this.onTap});

  final String label;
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
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
