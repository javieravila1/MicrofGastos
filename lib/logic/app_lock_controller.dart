import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'biometric_auth_bridge.dart';
import 'providers.dart';

class AppLockState {
  const AppLockState({
    this.initialized = false,
    this.biometricAvailable = false,
    this.biometricEnabled = false,
    this.isLocked = false,
    this.isAuthenticating = false,
    this.statusMessage,
  });

  final bool initialized;
  final bool biometricAvailable;
  final bool biometricEnabled;
  final bool isLocked;
  final bool isAuthenticating;
  final String? statusMessage;

  AppLockState copyWith({
    bool? initialized,
    bool? biometricAvailable,
    bool? biometricEnabled,
    bool? isLocked,
    bool? isAuthenticating,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return AppLockState(
      initialized: initialized ?? this.initialized,
      biometricAvailable: biometricAvailable ?? this.biometricAvailable,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      isLocked: isLocked ?? this.isLocked,
      isAuthenticating: isAuthenticating ?? this.isAuthenticating,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
    );
  }
}

final biometricAuthBridgeProvider = Provider<BiometricAuthBridge>((ref) {
  return const BiometricAuthBridge();
});

class AppLockNotifier extends Notifier<AppLockState> {
  static const String prefBiometricEnabled = 'app_lock_biometric_enabled';
  static const Duration _relockGrace = Duration(seconds: 2);

  DateTime? _pausedAt;
  bool _suppressNextLock = false;

  @override
  AppLockState build() {
    Future.microtask(initialize);
    return const AppLockState();
  }

  Future<void> initialize() async {
    final repo = ref.read(expenseRepositoryProvider);
    final bridge = ref.read(biometricAuthBridgeProvider);

    final raw = await repo.getPreference(prefBiometricEnabled);
    final available = await bridge.canAuthenticate();
    final enabled = raw == 'true' && available;

    state = AppLockState(
      initialized: true,
      biometricAvailable: available,
      biometricEnabled: enabled,
      isLocked: enabled,
    );
  }

  /// Evita que salir temporalmente a un diálogo del sistema (Google Sign-In,
  /// ajustes de notificaciones) vuelva a pedir huella al regresar.
  void suppressNextLock() {
    _suppressNextLock = true;
    _pausedAt = null;
  }

  void onAppPaused({DateTime? now}) {
    if (!state.biometricEnabled ||
        state.isAuthenticating ||
        _suppressNextLock) {
      return;
    }
    _pausedAt = now ?? DateTime.now();
  }

  void onAppResumed({DateTime? now}) {
    if (_suppressNextLock) {
      _suppressNextLock = false;
      _pausedAt = null;
      return;
    }
    if (!state.biometricEnabled || state.isAuthenticating) {
      _pausedAt = null;
      return;
    }
    final pausedAt = _pausedAt;
    _pausedAt = null;
    if (pausedAt == null) return;

    final elapsed = (now ?? DateTime.now()).difference(pausedAt);
    if (elapsed >= _relockGrace) {
      state = state.copyWith(isLocked: true, clearStatusMessage: true);
    }
  }

  Future<bool> unlock() async {
    if (!state.isLocked) return true;
    if (state.isAuthenticating) return false;

    state = state.copyWith(isAuthenticating: true, clearStatusMessage: true);
    final bridge = ref.read(biometricAuthBridgeProvider);
    final ok = await bridge.authenticate(
      title: 'Desbloquear MicrofGastos',
      subtitle: 'Usa tu huella dactilar o PIN para entrar',
    );
    _pausedAt = null;

    state = state.copyWith(
      isAuthenticating: false,
      isLocked: !ok,
      statusMessage: ok ? null : 'Toca el botón para intentar de nuevo.',
    );
    return ok;
  }

  Future<bool> setBiometricEnabled(bool enabled) async {
    if (state.isAuthenticating) return false;
    final repo = ref.read(expenseRepositoryProvider);
    final bridge = ref.read(biometricAuthBridgeProvider);

    if (!enabled) {
      await repo.setPreference(prefBiometricEnabled, 'false');
      _pausedAt = null;
      state = state.copyWith(
        biometricEnabled: false,
        isLocked: false,
        statusMessage: 'Desbloqueo con huella desactivado.',
      );
      return true;
    }

    final available = await bridge.canAuthenticate();
    if (!available) {
      state = state.copyWith(
        biometricAvailable: false,
        biometricEnabled: false,
        statusMessage:
            'Primero registra una huella o PIN en los ajustes de tu teléfono.',
      );
      return false;
    }

    state = state.copyWith(isAuthenticating: true, clearStatusMessage: true);
    final verified = await bridge.authenticate(
      title: 'Activar huella dactilar',
      subtitle: 'Confirma tu huella para proteger MicrofGastos',
    );
    _pausedAt = null;

    if (!verified) {
      state = state.copyWith(
        isAuthenticating: false,
        biometricAvailable: true,
        statusMessage: 'No se confirmó la huella.',
      );
      return false;
    }

    await repo.setPreference(prefBiometricEnabled, 'true');
    state = state.copyWith(
      isAuthenticating: false,
      biometricAvailable: true,
      biometricEnabled: true,
      isLocked: false,
      statusMessage: 'Huella dactilar activada.',
    );
    return true;
  }

  void lockNow() {
    if (!state.biometricEnabled) return;
    _pausedAt = null;
    state = state.copyWith(isLocked: true, clearStatusMessage: true);
  }
}

final appLockProvider = NotifierProvider<AppLockNotifier, AppLockState>(
  AppLockNotifier.new,
);
