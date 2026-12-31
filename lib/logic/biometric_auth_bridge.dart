import 'package:flutter/services.dart';

/// Puente nativo hacia AndroidX BiometricPrompt (huella dactilar o PIN del equipo).
class BiometricAuthBridge {
  const BiometricAuthBridge();

  static const MethodChannel _channel = MethodChannel(
    'com.microfgastos/biometrics',
  );

  Future<bool> canAuthenticate() async {
    try {
      final result = await _channel.invokeMethod<bool>('canAuthenticate');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticate({
    required String title,
    required String subtitle,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>('authenticate', {
        'title': title,
        'subtitle': subtitle,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }
}
