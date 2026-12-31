import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/expense_repository.dart';
import 'bank_connectors.dart';
import 'bank_notification_bridge.dart';
import 'bank_notification_parser.dart';
import 'formatters.dart';
import 'providers.dart';

class BankSyncState {
  const BankSyncState({
    this.initialized = false,
    this.hasPermission = false,
    this.isListenerConnected = false,
    this.captureEnabled = true,
    this.smsEmailCaptureEnabled = true,
    this.mode = BankCaptureMode.automatic,
    this.enabledBanks = const {BankConnector.nequi},
    this.recentlyCaptured = const [],
  });

  final bool initialized;
  final bool hasPermission;
  final bool isListenerConnected;
  final bool captureEnabled;
  final bool smsEmailCaptureEnabled;
  final BankCaptureMode mode;
  final Set<BankConnector> enabledBanks;

  /// Movimientos recién capturados automáticamente para mostrar aviso breve en Inicio.
  final List<ExpenseItem> recentlyCaptured;

  bool get isActivelyListening =>
      hasPermission &&
      isListenerConnected &&
      captureEnabled &&
      enabledBanks.isNotEmpty;

  /// El usuario dio permiso, pero Android/HyperOS tiene el servicio desconectado.
  bool get needsRebind =>
      hasPermission &&
      !isListenerConnected &&
      captureEnabled &&
      enabledBanks.isNotEmpty;

  BankSyncState copyWith({
    bool? initialized,
    bool? hasPermission,
    bool? isListenerConnected,
    bool? captureEnabled,
    bool? smsEmailCaptureEnabled,
    BankCaptureMode? mode,
    Set<BankConnector>? enabledBanks,
    List<ExpenseItem>? recentlyCaptured,
  }) {
    return BankSyncState(
      initialized: initialized ?? this.initialized,
      hasPermission: hasPermission ?? this.hasPermission,
      isListenerConnected: isListenerConnected ?? this.isListenerConnected,
      captureEnabled: captureEnabled ?? this.captureEnabled,
      smsEmailCaptureEnabled:
          smsEmailCaptureEnabled ?? this.smsEmailCaptureEnabled,
      mode: mode ?? this.mode,
      enabledBanks: enabledBanks ?? this.enabledBanks,
      recentlyCaptured: recentlyCaptured ?? this.recentlyCaptured,
    );
  }
}

class BankSimulationOutcome {
  const BankSimulationOutcome({
    required this.saved,
    required this.message,
    this.item,
  });

  final bool saved;
  final String message;
  final ExpenseItem? item;
}

class BankSyncNotifier extends Notifier<BankSyncState> {
  static const _prefEnabled = 'bank_capture_enabled';
  static const _prefSmsEmail = 'bank_capture_sms_email';
  static const _prefMode = 'bank_capture_mode';
  static const _prefBanks = 'bank_capture_banks';

  final BankNotificationBridge _bridge = const BankNotificationBridge();
  StreamSubscription<RawBankNotification>? _liveSub;
  bool _draining = false;

  @override
  BankSyncState build() {
    ref.onDispose(() {
      _liveSub?.cancel();
    });
    Future.microtask(_initialize);
    return const BankSyncState();
  }

  Future<void> _initialize() async {
    final repo = ref.read(expenseRepositoryProvider);

    final enabledRaw = await repo.getPreference(_prefEnabled);
    final smsEmailRaw = await repo.getPreference(_prefSmsEmail);
    final modeRaw = await repo.getPreference(_prefMode);
    final banksRaw = await repo.getPreference(_prefBanks);

    final captureEnabled = enabledRaw == null ? true : enabledRaw == 'true';
    final smsEmailEnabled = smsEmailRaw == null ? true : smsEmailRaw == 'true';
    final mode = BankCaptureMode.fromStorageKey(modeRaw);
    final enabledBanks = _decodeBanks(banksRaw);
    final hasPermission = await _bridge.isNotificationAccessGranted();
    var isConnected = await _bridge.isListenerConnected();

    if (hasPermission && !isConnected) {
      await _bridge.requestRebind(forceToggle: false);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      isConnected = await _bridge.isListenerConnected();
    }

    state = BankSyncState(
      initialized: true,
      hasPermission: hasPermission,
      isListenerConnected: isConnected,
      captureEnabled: captureEnabled,
      smsEmailCaptureEnabled: smsEmailEnabled,
      mode: mode,
      enabledBanks: enabledBanks,
    );

    await _syncNativeConfig();

    // Escuchar eventos en vivo cuando la app está en primer plano.
    _liveSub?.cancel();
    _liveSub = _bridge.liveEvents().listen((_) {
      drainNativeQueue();
    });

    // Drenar notificaciones capturadas mientras la app estuvo cerrada.
    await drainNativeQueue();
  }

  /// Refresca el estado real del permiso y la conexión viva del servicio,
  /// solicitando reconexión automática si Xiaomi/Android lo desconectó.
  Future<void> refreshAndSync() async {
    final granted = await _bridge.isNotificationAccessGranted();
    var connected = await _bridge.isListenerConnected();

    if (granted && !connected) {
      await _bridge.requestRebind(forceToggle: false);
      await Future<void>.delayed(const Duration(milliseconds: 450));
      connected = await _bridge.isListenerConnected();
    }

    if (granted != state.hasPermission ||
        connected != state.isListenerConnected) {
      state = state.copyWith(
        hasPermission: granted,
        isListenerConnected: connected,
      );
    }
    await _syncNativeConfig();
    await drainNativeQueue();
  }

  /// Fuerza la reconexión del NotificationListenerService (útil en HyperOS/MIUI).
  Future<bool> reconnectListener() async {
    await _bridge.requestRebind(forceToggle: true);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final granted = await _bridge.isNotificationAccessGranted();
    final connected = await _bridge.isListenerConnected();
    state = state.copyWith(
      hasPermission: granted,
      isListenerConnected: connected,
    );
    await _syncNativeConfig();
    await drainNativeQueue();
    return connected;
  }

  Future<void> setCaptureEnabled(bool enabled) async {
    state = state.copyWith(captureEnabled: enabled);
    await ref
        .read(expenseRepositoryProvider)
        .setPreference(_prefEnabled, enabled.toString());
    await _syncNativeConfig();
  }

  Future<void> setSmsEmailCaptureEnabled(bool enabled) async {
    state = state.copyWith(smsEmailCaptureEnabled: enabled);
    await ref
        .read(expenseRepositoryProvider)
        .setPreference(_prefSmsEmail, enabled.toString());
    await _syncNativeConfig();
  }

  Future<void> setMode(BankCaptureMode mode) async {
    state = state.copyWith(mode: mode);
    await ref
        .read(expenseRepositoryProvider)
        .setPreference(_prefMode, mode.storageKey);
  }

  Future<void> toggleBank(BankConnector bank, bool enabled) async {
    final next = Set<BankConnector>.from(state.enabledBanks);
    if (enabled) {
      next.add(bank);
    } else {
      next.remove(bank);
    }
    state = state.copyWith(enabledBanks: next);
    await ref
        .read(expenseRepositoryProvider)
        .setPreference(_prefBanks, next.map((b) => b.id).join(','));
    await _syncNativeConfig();
  }

  Future<void> openNotificationAccessSettings() =>
      _bridge.openNotificationAccessSettings();

  Future<void> openAppDetailsSettings() => _bridge.openAppDetailsSettings();

  Future<void> openAutostartSettings() => _bridge.openAutostartSettings();

  Future<bool> testQuickReplyPrompt() => _bridge.testQuickReplyPrompt();

  void dismissRecentlyCaptured() {
    if (state.recentlyCaptured.isNotEmpty) {
      state = state.copyWith(recentlyCaptured: const []);
    }
  }

  /// Muestra un movimiento recién capturado (ej. comprobante compartido desde Nequi)
  /// en la tarjeta de confirmación de Inicio con opciones Deshacer y Editar.
  void notifyCapturedItem(ExpenseItem item) {
    state = state.copyWith(
      recentlyCaptured: [item, ...state.recentlyCaptured].take(5).toList(),
    );
  }

  Future<void> undoRecentlyCaptured() async {
    final items = state.recentlyCaptured;
    if (items.isEmpty) return;
    await ref
        .read(expenseRepositoryProvider)
        .deleteExpenses(items.map((e) => e.id).toList());
    state = state.copyWith(recentlyCaptured: const []);
  }

  Future<void> deleteSingleCaptured(ExpenseItem item) async {
    await ref.read(expenseRepositoryProvider).deleteExpense(item.id);
    final next = state.recentlyCaptured.where((e) => e.id != item.id).toList();
    state = state.copyWith(recentlyCaptured: next);
  }

  void removeDeletedFromView(int id) {
    if (!state.recentlyCaptured.any((e) => e.id == id)) return;
    final next = state.recentlyCaptured.where((e) => e.id != id).toList();
    state = state.copyWith(recentlyCaptured: next);
  }

  void updateCapturedItemInView(ExpenseItem updated) {
    if (state.recentlyCaptured.isEmpty) return;
    final next = state.recentlyCaptured
        .map((e) => e.id == updated.id ? updated : e)
        .toList();
    state = state.copyWith(recentlyCaptured: next);
  }

  /// Drena las notificaciones capturadas nativamente en segundo plano.
  Future<int> drainNativeQueue() async {
    if (_draining) return 0;
    _draining = true;
    try {
      final rawEvents = await _bridge.drainPendingEvents();
      if (rawEvents.isEmpty) return 0;

      final captured = <ExpenseItem>[];
      for (final raw in rawEvents) {
        final saved = await _processSingleEvent(raw, bypassEnabledCheck: false);
        if (saved != null) {
          captured.add(saved);
        }
      }

      if (captured.isNotEmpty) {
        unawaited(HapticFeedback.selectionClick());
        final confirmedOnly = captured.where((e) => e.isConfirmed).toList();
        if (confirmedOnly.isNotEmpty) {
          state = state.copyWith(
            recentlyCaptured: [
              ...confirmedOnly,
              ...state.recentlyCaptured,
            ].take(5).toList(),
          );
        }

        // Mostrar confirmación discreta con toque directo para renombrar/categorizar
        // (ej. cambiar "Envío Nequi" por "Batido de prote" en 1 toque).
        final latest = captured.last;
        final amt = latest.isIncome
            ? formatCopSigned(latest.amount)
            : formatCop(latest.amount);
        unawaited(
          _bridge.showCapturedNotification(
            title: latest.isPending
                ? 'Por confirmar: $amt · ${latest.source.label}'
                : '✓ $amt · ${latest.description}',
            body: latest.isPending
                ? 'Toca para ponerle nombre y guardar.'
                : 'Guardado (${latest.category.label}) · Toca para cambiar nombre o categoría.',
            expenseId: latest.id,
          ),
        );
      }
      return captured.length;
    } finally {
      _draining = false;
    }
  }

  /// Permite probar en vivo el intérprete bancario con alertas de ejemplo o
  /// texto pegado de una notificación real de Nequi sin mover dinero real.
  Future<BankSimulationOutcome> simulateNotification({
    required BankConnector bank,
    required String title,
    required String body,
  }) async {
    final now = DateTime.now();
    // Usar timestamp con milisegundos únicos en pruebas para permitir repetir tests del usuario.
    final raw = RawBankNotification(
      packageName: bank.packageNames.first,
      title: title.trim(),
      body: body.trim(),
      timestamp: now,
      bankOverride: bank,
      fingerprintOverride: 'sim_${now.microsecondsSinceEpoch}',
    );

    final repo = ref.read(expenseRepositoryProvider);
    final parser = ref.read(bankNotificationParserProvider);
    final learned = await repo.getLearnedCategories();
    final result = parser.parse(raw, learnedCategories: learned);

    if (!result.isAccepted) {
      await repo.addBankLog(
        bankId: bank.id,
        title: raw.title,
        body: raw.body,
        outcome: 'ignored',
        summary: result.ignoreReason ?? 'Ignorada',
      );
      return BankSimulationOutcome(
        saved: false,
        message: 'Ignorada correctamente: ${result.ignoreReason}',
      );
    }

    final saved = await _processSingleEvent(raw, bypassEnabledCheck: true);
    if (saved == null) {
      return const BankSimulationOutcome(
        saved: false,
        message: 'No se registró (duplicado o descartado)',
      );
    }

    final signAmt = saved.isIncome
        ? formatCopSigned(saved.amount)
        : formatCop(saved.amount);
    final statusNote = saved.isPending ? ' (en bandeja por confirmar)' : '';
    return BankSimulationOutcome(
      saved: true,
      item: saved,
      message:
          'Registrado$statusNote: $signAmt · ${saved.description} · ${saved.category.label}',
    );
  }

  Future<ExpenseItem?> _processSingleEvent(
    RawBankNotification raw, {
    required bool bypassEnabledCheck,
  }) async {
    final repo = ref.read(expenseRepositoryProvider);
    final parser = ref.read(bankNotificationParserProvider);
    final bank = raw.bank;

    if (bank == null) return null;
    if (!bypassEnabledCheck &&
        (!state.captureEnabled || !state.enabledBanks.contains(bank))) {
      return null;
    }

    final learned = await repo.getLearnedCategories();
    final parsed = parser.parse(raw, learnedCategories: learned);

    if (!parsed.isAccepted) {
      await repo.addBankLog(
        bankId: bank.id,
        title: raw.title,
        body: raw.body,
        outcome: 'ignored',
        summary: parsed.ignoreReason ?? 'Ignorada',
      );
      return null;
    }

    final hash = parsed.fingerprint!;
    if (await repo.hasExternalHash(hash)) {
      await repo.addBankLog(
        bankId: bank.id,
        title: raw.title,
        body: raw.body,
        outcome: 'duplicate',
        summary: 'Duplicado evitado (${formatCop(parsed.amount!)})',
      );
      return null;
    }

    final isQuickReply = raw.title.startsWith('__QUICK_REPLY__:');
    final status = (!isQuickReply && state.mode == BankCaptureMode.reviewFirst)
        ? MovementStatus.pending
        : MovementStatus.confirmed;

    final saved = await repo.insertExpense(
      ExpenseDraft(
        amount: parsed.amount!,
        description: parsed.description!,
        category: parsed.category!,
        type: parsed.type!,
        source: MovementSource.fromBank(bank),
        externalHash: hash,
        status: status,
        date: parsed.date!,
      ),
    );

    final formattedAmount = saved.isIncome
        ? formatCopSigned(saved.amount)
        : formatCop(saved.amount);
    await repo.addBankLog(
      bankId: bank.id,
      title: raw.title,
      body: raw.body,
      outcome: status == MovementStatus.pending ? 'pending' : 'saved',
      summary:
          '$formattedAmount · ${saved.description} · ${saved.category.label}',
    );

    return saved;
  }

  Future<void> _syncNativeConfig() async {
    final packages = <String>[];
    for (final bank in state.enabledBanks) {
      packages.addAll(bank.packageNames);
    }
    await _bridge.syncConfig(
      enabled: state.captureEnabled,
      packages: packages,
      smsEmailEnabled: state.smsEmailCaptureEnabled,
    );
  }

  Set<BankConnector> _decodeBanks(String? raw) {
    if (raw == null) {
      return BankConnector.values.where((b) => b.enabledByDefault).toSet();
    }
    if (raw.trim().isEmpty) return <BankConnector>{};
    final result = <BankConnector>{};
    for (final id in raw.split(',')) {
      final bank = BankConnector.fromId(id.trim());
      if (bank != null) result.add(bank);
    }
    return result;
  }
}

final bankSyncProvider = NotifierProvider<BankSyncNotifier, BankSyncState>(
  BankSyncNotifier.new,
);
