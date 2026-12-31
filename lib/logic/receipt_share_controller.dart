import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/expense_repository.dart';
import 'bank_connectors.dart';
import 'bank_receipt_parser.dart';
import 'bank_sync_controller.dart';
import 'categories.dart';
import 'providers.dart';

/// Solicitud para abrir el editor rápido (ya sea desde la notificación
/// "Envío en Nequi detectado" sin monto, o desde un comprobante sin monto legible).
class QuickBankEntryRequest {
  const QuickBankEntryRequest({
    required this.id,
    required this.source,
    required this.type,
    required this.description,
    this.helperMessage,
  });

  final int id;
  final MovementSource source;
  final MovementType type;
  final String description;
  final String? helperMessage;
}

class ReceiptShareState {
  const ReceiptShareState({
    this.isProcessing = false,
    this.pendingQuickEntry,
    this.pendingEditItem,
    this.pendingEditRequestId = 0,
    this.feedbackMessage,
  });

  final bool isProcessing;
  final QuickBankEntryRequest? pendingQuickEntry;
  final ExpenseItem? pendingEditItem;
  final int pendingEditRequestId;
  final String? feedbackMessage;

  ReceiptShareState copyWith({
    bool? isProcessing,
    QuickBankEntryRequest? pendingQuickEntry,
    bool clearQuickEntry = false,
    ExpenseItem? pendingEditItem,
    int? pendingEditRequestId,
    bool clearEditItem = false,
    String? feedbackMessage,
    bool clearFeedback = false,
  }) {
    return ReceiptShareState(
      isProcessing: isProcessing ?? this.isProcessing,
      pendingQuickEntry: clearQuickEntry
          ? null
          : (pendingQuickEntry ?? this.pendingQuickEntry),
      pendingEditItem: clearEditItem
          ? null
          : (pendingEditItem ?? this.pendingEditItem),
      pendingEditRequestId: pendingEditRequestId ?? this.pendingEditRequestId,
      feedbackMessage: clearFeedback
          ? null
          : (feedbackMessage ?? this.feedbackMessage),
    );
  }
}

final bankReceiptParserProvider = Provider<BankReceiptParser>((ref) {
  return const BankReceiptParser();
});

class ReceiptShareNotifier extends Notifier<ReceiptShareState> {
  static const _methodChannel = MethodChannel('com.microfgastos/receipt_share');
  static const _eventChannel = EventChannel(
    'com.microfgastos/receipt_share_events',
  );

  StreamSubscription<dynamic>? _sub;
  int _requestCounter = 0;

  @override
  ReceiptShareState build() {
    ref.onDispose(() {
      _sub?.cancel();
    });
    if (Platform.isAndroid) {
      Future.microtask(_initialize);
    }
    return const ReceiptShareState();
  }

  Future<void> _initialize() async {
    _sub?.cancel();
    _sub = _eventChannel.receiveBroadcastStream().listen((event) {
      if (event is Map) {
        _handlePayload(event);
      }
    });

    try {
      final pending = await _methodChannel.invokeMethod<List<dynamic>>(
        'consumePendingPayloads',
      );
      if (pending != null) {
        for (final item in pending) {
          if (item is Map) {
            await _handlePayload(item);
          }
        }
      }
    } catch (_) {}
  }

  void consumeQuickEntry() {
    if (state.pendingQuickEntry != null) {
      state = state.copyWith(clearQuickEntry: true);
    }
  }

  void consumeEditItem() {
    if (state.pendingEditItem != null) {
      state = state.copyWith(clearEditItem: true);
    }
  }

  void clearFeedback() {
    if (state.feedbackMessage != null) {
      state = state.copyWith(clearFeedback: true);
    }
  }

  Future<void> _handlePayload(Map<dynamic, dynamic> raw) async {
    final kind = (raw['kind'] as String?) ?? '';

    if (kind == 'edit_captured') {
      final expenseId = (raw['expenseId'] as num?)?.toInt() ?? -1;
      await ref.read(bankSyncProvider.notifier).drainNativeQueue();
      final repo = ref.read(expenseRepositoryProvider);
      final item = expenseId > 0
          ? await repo.getExpenseById(expenseId)
          : await repo.getLatestBankExpense();
      if (item != null) {
        state = state.copyWith(
          pendingEditItem: item,
          pendingEditRequestId: ++_requestCounter,
        );
      }
      return;
    }

    if (kind == 'quick_prompt') {
      final bankId = (raw['bankId'] as String?) ?? 'nequi';
      final typeRaw = (raw['type'] as String?) ?? 'expense';
      final bank = BankConnector.fromId(bankId) ?? BankConnector.nequi;
      final type = typeRaw == 'income'
          ? MovementType.income
          : MovementType.expense;
      state = state.copyWith(
        pendingQuickEntry: QuickBankEntryRequest(
          id: ++_requestCounter,
          source: MovementSource.fromBank(bank),
          type: type,
          description: type == MovementType.income
              ? 'Ingreso ${bank.displayName}'
              : 'Envío ${bank.displayName}',
          helperMessage:
              '${bank.displayName} confirmó el movimiento sin monto. Anota cuánto fue.',
        ),
      );
      return;
    }

    if (kind == 'receipt_error') {
      final msg =
          (raw['message'] as String?) ??
          'No se pudo leer el comprobante compartido.';
      state = state.copyWith(isProcessing: false, feedbackMessage: msg);
      return;
    }

    if (kind == 'receipt_text') {
      final text = (raw['text'] as String?)?.trim() ?? '';
      await processReceiptText(text);
    }
  }

  Future<ExpenseItem?> processReceiptText(String rawText) async {
    if (rawText.isEmpty) {
      state = state.copyWith(
        isProcessing: false,
        pendingQuickEntry: QuickBankEntryRequest(
          id: ++_requestCounter,
          source: MovementSource.nequi,
          type: MovementType.expense,
          description: 'Envío Nequi',
          helperMessage:
              'No se detectó texto en la imagen. Ingresa el monto manualmente.',
        ),
      );
      return null;
    }

    state = state.copyWith(isProcessing: true, clearFeedback: true);
    try {
      final repo = ref.read(expenseRepositoryProvider);
      final parser = ref.read(bankReceiptParserProvider);
      final learned = await repo.getLearnedCategories();
      final parsed = parser.parse(rawText, learnedCategories: learned);

      if (!parsed.hasValidAmount) {
        state = state.copyWith(
          isProcessing: false,
          pendingQuickEntry: QuickBankEntryRequest(
            id: ++_requestCounter,
            source: MovementSource.fromBank(parsed.bank),
            type: parsed.type,
            description: parsed.description,
            helperMessage:
                'Leímos "${parsed.description}", pero faltó confirmar el monto.',
          ),
        );
        return null;
      }

      final saved = await repo.insertExpense(
        ExpenseDraft(
          amount: parsed.amount!,
          description: parsed.description,
          category: parsed.category,
          type: parsed.type,
          source: MovementSource.fromBank(parsed.bank),
          status: MovementStatus.confirmed,
          date: parsed.date,
        ),
      );

      unawaited(HapticFeedback.mediumImpact());
      ref.read(bankSyncProvider.notifier).notifyCapturedItem(saved);
      state = state.copyWith(
        isProcessing: false,
        feedbackMessage:
            'Comprobante de ${parsed.bank.displayName} registrado.',
      );
      return saved;
    } catch (_) {
      state = state.copyWith(
        isProcessing: false,
        feedbackMessage: 'No se pudo procesar el comprobante.',
      );
      return null;
    }
  }
}

final receiptShareProvider =
    NotifierProvider<ReceiptShareNotifier, ReceiptShareState>(
      ReceiptShareNotifier.new,
    );
