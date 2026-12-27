import 'dart:io';

import 'package:flutter/services.dart';

/// Puente nativo mínimo para silenciar los pitidos del micrófono de Android
/// (`SpeechRecognizer`) al iniciar y al detener la escucha.
class AndroidBeepSilencer {
  const AndroidBeepSilencer();

  static const _channel = MethodChannel('com.microfgastos/audio');

  Future<void> mute() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('muteBeep');
    } catch (_) {
      // No bloquear la captura de voz si el canal no está disponible.
    }
  }

  Future<void> unmute({int delayMs = 600}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('unmuteBeep', {'delayMs': delayMs});
    } catch (_) {
      // Ignorar fallos silenciosamente.
    }
  }
}
