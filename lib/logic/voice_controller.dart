import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/expense_repository.dart';
import 'android_audio_silencer.dart';
import 'providers.dart';

enum VoicePhase { idle, listening, saved, notice }

enum VoiceNoticeKind {
  noAmount,
  silence,
  permissionDenied,
  permissionPermanentlyDenied,
  unavailable,
  error,
  undone,
}

class VoiceCaptureState {
  const VoiceCaptureState({
    this.phase = VoicePhase.idle,
    this.liveTranscript = '',
    this.soundLevel = 0.0,
    this.savedExpenses = const [],
    this.noticeKind,
    this.noticeMessage,
    this.lastRawTranscript = '',
  });

  final VoicePhase phase;
  final String liveTranscript;
  final double soundLevel;
  final List<ExpenseItem> savedExpenses;
  final VoiceNoticeKind? noticeKind;
  final String? noticeMessage;
  final String lastRawTranscript;

  bool get isListening => phase == VoicePhase.listening;

  VoiceCaptureState copyWith({
    VoicePhase? phase,
    String? liveTranscript,
    double? soundLevel,
    List<ExpenseItem>? savedExpenses,
    VoiceNoticeKind? noticeKind,
    bool clearNotice = false,
    String? noticeMessage,
    String? lastRawTranscript,
  }) {
    return VoiceCaptureState(
      phase: phase ?? this.phase,
      liveTranscript: liveTranscript ?? this.liveTranscript,
      soundLevel: soundLevel ?? this.soundLevel,
      savedExpenses: savedExpenses ?? this.savedExpenses,
      noticeKind: clearNotice ? null : (noticeKind ?? this.noticeKind),
      noticeMessage: clearNotice ? null : (noticeMessage ?? this.noticeMessage),
      lastRawTranscript: lastRawTranscript ?? this.lastRawTranscript,
    );
  }
}

class VoiceCaptureNotifier extends Notifier<VoiceCaptureState> {
  final SpeechToText _speech = SpeechToText();
  final AndroidBeepSilencer _beepSilencer = const AndroidBeepSilencer();

  bool _speechInitialized = false;
  String _localeId = 'es_CO';
  String _latestTranscript = '';
  bool _sessionHandled = false;
  Timer? _finalizeTimer;
  Timer? _autoDismissTimer;

  @override
  VoiceCaptureState build() {
    ref.onDispose(() {
      _finalizeTimer?.cancel();
      _autoDismissTimer?.cancel();
      _speech.cancel();
      _beepSilencer.unmute(delayMs: 0);
    });
    return const VoiceCaptureState();
  }

  Future<void> toggleListening() async {
    if (state.isListening) {
      await stopAndProcess();
    } else {
      await startListening();
    }
  }

  Future<void> startListening() async {
    _finalizeTimer?.cancel();
    _autoDismissTimer?.cancel();
    _latestTranscript = '';
    _sessionHandled = false;

    var micStatus = await Permission.microphone.status;
    if (micStatus.isDenied) {
      micStatus = await Permission.microphone.request();
    }
    if (micStatus.isPermanentlyDenied || micStatus.isRestricted) {
      state = const VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.permissionPermanentlyDenied,
        noticeMessage: 'El permiso de micrófono está bloqueado. Actívalo en ajustes o escríbelo manualmente.',
      );
      return;
    }
    if (!micStatus.isGranted) {
      state = const VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.permissionDenied,
        noticeMessage: 'Necesito acceso al micrófono para escucharte. También puedes escribir el movimiento.',
      );
      return;
    }

    try {
      if (!_speechInitialized) {
        _speechInitialized = await _speech.initialize(
          onError: _onSpeechError,
          onStatus: _onSpeechStatus,
          finalTimeout: const Duration(milliseconds: 1400),
        );
        if (_speechInitialized) {
          _localeId = await _resolveColombianLocale();
        }
      }
    } catch (_) {
      _speechInitialized = false;
    }

    if (!_speechInitialized) {
      state = const VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.unavailable,
        noticeMessage: 'El reconocimiento de voz no está disponible en este teléfono. Puedes escribirlo.',
      );
      return;
    }

    // Silenciar el pitido fuerte de Android antes de activar el micrófono.
    await _beepSilencer.mute();

    state = const VoiceCaptureState(
      phase: VoicePhase.listening,
      liveTranscript: '',
      soundLevel: 0.0,
    );

    try {
      await _speech.listen(
        onResult: _onSpeechResult,
        onSoundLevelChange: _onSoundLevelChange,
        listenOptions: SpeechListenOptions(
          localeId: _localeId,
          // Margen cómodo para dictar varios gastos seguidos sin cortes prematuros.
          listenFor: const Duration(seconds: 45),
          pauseFor: const Duration(seconds: 4),
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.dictation,
        ),
      );
    } catch (_) {
      await _beepSilencer.unmute(delayMs: 200);
      state = const VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.unavailable,
        noticeMessage:
            'No se pudo iniciar el micrófono. Intenta de nuevo o escríbelo.',
      );
    }
  }

  Future<void> stopAndProcess() async {
    _finalizeTimer?.cancel();
    // Asegurar que siga silenciado mientras Android reproduce el tono de cierre.
    await _beepSilencer.mute();
    try {
      await _speech.stop();
    } catch (_) {}
    if (!_sessionHandled) {
      await _processTranscript(_latestTranscript);
    } else {
      await _beepSilencer.unmute(delayMs: 650);
    }
  }

  Future<void> cancelListening() async {
    _finalizeTimer?.cancel();
    _autoDismissTimer?.cancel();
    _sessionHandled = true;
    _latestTranscript = '';
    try {
      await _speech.cancel();
    } catch (_) {}
    await _beepSilencer.unmute(delayMs: 300);
    state = const VoiceCaptureState();
  }

  Future<void> undoLastSaved() async {
    _autoDismissTimer?.cancel();
    final toDelete = state.savedExpenses;
    if (toDelete.isEmpty) return;

    final repo = ref.read(expenseRepositoryProvider);
    await repo.deleteExpenses(toDelete.map((e) => e.id).toList());

    state = const VoiceCaptureState(
      phase: VoicePhase.notice,
      noticeKind: VoiceNoticeKind.undone,
      noticeMessage: 'Registro borrado',
    );
    _scheduleAutoDismiss(const Duration(seconds: 3));
  }

  Future<void> deleteSavedItem(ExpenseItem item) async {
    _autoDismissTimer?.cancel();
    await ref.read(expenseRepositoryProvider).deleteExpense(item.id);
    final remaining = state.savedExpenses
        .where((e) => e.id != item.id)
        .toList();
    if (remaining.isEmpty) {
      state = const VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.undone,
        noticeMessage: 'Registro borrado',
      );
      _scheduleAutoDismiss(const Duration(seconds: 3));
    } else {
      state = state.copyWith(savedExpenses: remaining);
      _scheduleAutoDismiss(const Duration(seconds: 8));
    }
  }

  void removeDeletedFromView(int id) {
    if (!state.savedExpenses.any((e) => e.id == id)) return;
    final remaining = state.savedExpenses.where((e) => e.id != id).toList();
    if (remaining.isEmpty && state.phase == VoicePhase.saved) {
      _autoDismissTimer?.cancel();
      state = const VoiceCaptureState();
    } else {
      state = state.copyWith(savedExpenses: remaining);
    }
  }

  void updateSavedExpenseInView(ExpenseItem updated) {
    if (state.phase != VoicePhase.saved) return;
    final updatedList = state.savedExpenses
        .map((e) => e.id == updated.id ? updated : e)
        .toList();
    state = state.copyWith(savedExpenses: updatedList);
  }

  void notifyManualSaved(ExpenseItem item) {
    _autoDismissTimer?.cancel();
    state = VoiceCaptureState(phase: VoicePhase.saved, savedExpenses: [item]);
    _scheduleAutoDismiss(const Duration(seconds: 8));
  }

  void dismissBanner() {
    _autoDismissTimer?.cancel();
    if (!state.isListening) {
      state = const VoiceCaptureState();
    }
  }

  Future<void> openMicrophoneSettings() async {
    await openAppSettings();
  }

  Future<String> _resolveColombianLocale() async {
    try {
      final locales = await _speech.locales();
      for (final loc in locales) {
        final normalized = loc.localeId.toLowerCase().replaceAll('-', '_');
        if (normalized == 'es_co') return loc.localeId;
      }
      for (final loc in locales) {
        final normalized = loc.localeId.toLowerCase().replaceAll('-', '_');
        if (normalized.startsWith('es_')) return loc.localeId;
      }
    } catch (_) {}
    return 'es_CO';
  }

  void _onSpeechResult(SpeechRecognitionResult result) {
    if (_sessionHandled) return;
    final words = result.recognizedWords.trim();
    if (words.isNotEmpty) {
      _latestTranscript = words;
    }

    if (state.isListening) {
      state = state.copyWith(liveTranscript: _latestTranscript);
    }

    if (result.finalResult) {
      _finalizeTimer?.cancel();
      _processTranscript(_latestTranscript);
    }
  }

  void _onSoundLevelChange(double level) {
    if (!state.isListening) return;
    final normalized = ((level + 2.0) / 12.0).clamp(0.0, 1.0);
    state = state.copyWith(soundLevel: normalized);
  }

  void _onSpeechStatus(String status) {
    if (_sessionHandled) return;
    if (status == 'done' || status == 'notListening') {
      if (!state.isListening) return;
      _finalizeTimer?.cancel();
      _finalizeTimer = Timer(const Duration(milliseconds: 350), () {
        if (!_sessionHandled) {
          _processTranscript(_latestTranscript);
        }
      });
    }
  }

  void _onSpeechError(SpeechRecognitionError error) {
    if (_sessionHandled) return;
    _finalizeTimer?.cancel();

    if (_latestTranscript.isNotEmpty) {
      _processTranscript(_latestTranscript);
      return;
    }

    _sessionHandled = true;
    _beepSilencer.unmute(delayMs: 650);
    final msg = error.errorMsg.toLowerCase();

    if (msg.contains('permission')) {
      state = const VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.permissionDenied,
        noticeMessage: 'Sin permiso de micrófono. Actívalo o escribe el movimiento manualmente.',
      );
      return;
    }

    if (msg.contains('no_match') || msg.contains('speech_timeout')) {
      state = const VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.silence,
        noticeMessage: 'No escuché ningún monto. Toca el micrófono para repetir o escríbelo.',
      );
      return;
    }

    state = const VoiceCaptureState(
      phase: VoicePhase.notice,
      noticeKind: VoiceNoticeKind.error,
      noticeMessage: 'No pude reconocer tu voz. Intenta de nuevo o escríbelo.',
    );
  }

  Future<void> _processTranscript(String transcript) async {
    if (_sessionHandled) return;
    _sessionHandled = true;
    _finalizeTimer?.cancel();

    // Restaurar volumen del sistema después de que termine silenciosamente el tono de cierre.
    unawaited(_beepSilencer.unmute(delayMs: 650));

    final trimmed = transcript.trim();
    if (trimmed.isEmpty) {
      state = const VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.silence,
        noticeMessage:
            'No escuché nada. Toca el micrófono para repetir o escríbelo.',
      );
      return;
    }

    final repo = ref.read(expenseRepositoryProvider);
    final parser = ref.read(expenseParserProvider);
    final learned = await repo.getLearnedCategories();
    final parsed = parser.parse(
      trimmed,
      referenceDate: DateTime.now(),
      learnedCategories: learned,
    );

    if (!parsed.hasExpenses) {
      state = VoiceCaptureState(
        phase: VoicePhase.notice,
        noticeKind: VoiceNoticeKind.noAmount,
        noticeMessage: 'No detecté el monto en "$trimmed". Repite o escríbelo.',
        lastRawTranscript: trimmed,
      );
      return;
    }

    final drafts = parsed.expenses
        .map(
          (e) => ExpenseDraft(
            amount: e.amount,
            description: e.description,
            category: e.category,
            type: e.type,
            date: e.date,
          ),
        )
        .toList();

    final saved = await repo.insertExpenses(drafts);

    // Feedback háptico ultra sutil en lugar del pitido fuerte de Android.
    unawaited(HapticFeedback.selectionClick());

    state = VoiceCaptureState(
      phase: VoicePhase.saved,
      savedExpenses: saved,
      lastRawTranscript: trimmed,
    );
    _scheduleAutoDismiss(Duration(seconds: saved.length > 1 ? 12 : 9));
  }

  void _scheduleAutoDismiss(Duration duration) {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = Timer(duration, () {
      if (!state.isListening) {
        state = const VoiceCaptureState();
      }
    });
  }
}

final voiceCaptureProvider =
    NotifierProvider<VoiceCaptureNotifier, VoiceCaptureState>(
      VoiceCaptureNotifier.new,
    );
