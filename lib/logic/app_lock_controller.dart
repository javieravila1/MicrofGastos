import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'biometric_auth_bridge.dart';
import 'providers.dart';

enum AppLockTimeout {
  minutes15('15m', 'Cada 15 min', Duration(minutes: 15)),
  hour1('1h', 'Cada 1 hora', Duration(hours: 1)),
  hours24('24h', '1 vez al día', Duration(hours: 24)),
  always('always', 'Siempre', Duration(seconds: 15));

  const AppLockTimeout(this.storageKey, this.label, this.duration);

  final String storageKey;
  final String label;
  final Duration duration;

  static AppLockTimeout fromStorageKey(String? raw) {
    for (final item in values) {
      if (item.storageKey == raw) return item;
    }
    return AppLockTimeout.minutes15;
  }
}

class AppLockState {
  const AppLockState({
    this.initialized = false,
    this.biometricAvailable = false,
    this.biometricEnabled = false,
    this.timeout = AppLockTimeout.minutes15,
    this.isLocked = false,
    this.isAuthenticating = false,
    this.statusMessage,
  });

  final bool initialized;
  final bool biometricAvailable;
  final bool biometricEnabled;
  final AppLockTimeout timeout;
  final bool isLocked;
  final bool isAuthenticating;
  final String? statusMessage;

  AppLockState copyWith({
    bool? initialized,
    bool? biometricAvailable,
    bool? biometricEnabled,
    AppLockTimeout? timeout,
    bool? isLocked,
    bool? isAuthenticating,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return AppLockState(
      initialized: initialized ?? this.initialized,
      biometricAvailable: biometricAvailable ?? this.biometricAvailable,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      timeout: timeout ?? this.timeout,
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
  static const String legacyPrefBiometricEnabled = 'app_lock_biometric_enabled';
  static const String prefBiometricEnabled = 'app_lock_biometric_v2_enabled';
  static const String prefLockTimeout = 'app_lock_timeout';
  static const String prefLastUnlockedMs = 'app_lock_last_unlocked_ms';

  DateTime? _pausedAt;
  bool _suppressNextLock = false;

  @override
  AppLockState build() {
    Future.microtask(initialize);
    return const AppLockState();
  }

  Future<void> initialize({DateTime? now}) async {
    final repo = ref.read(expenseRepositoryProvider);
    final bridge = ref.read(biometricAuthBridgeProvider);

    // Migración única: desactivar el bloqueo agresivo anterior que pedía huella en cada entrada.
    final legacyRaw = await repo.getPreference(legacyPrefBiometricEnabled);
    if (legacyRaw == 'true') {
      await repo.setPreference(legacyPrefBiometricEnabled, 'false');
    }

    final raw = await repo.getPreference(prefBiometricEnabled);
    final timeoutRaw = await repo.getPreference(prefLockTimeout);
    final lastMsRaw = await repo.getPreference(prefLastUnlockedMs);

    final timeout = AppLockTimeout.fromStorageKey(timeoutRaw);
    final available = await bridge.canAuthenticate();
    final enabled = raw == 'true' && available;

    final currentNow = now ?? DateTime.now();
    bool shouldLockOnLaunch = false;
    if (enabled) {
      if (timeout == AppLockTimeout.always) {
        shouldLockOnLaunch = true;
      } else {
        final lastMs = lastMsRaw != null ? int.tryParse(lastMsRaw) : null;
        if (lastMs == null) {
          shouldLockOnLaunch = true;
        } else {
          final elapsed = currentNow.difference(
            DateTime.fromMillisecondsSinceEpoch(lastMs),
          );
          shouldLockOnLaunch = elapsed >= timeout.duration;
        }
      }
    }

    state = AppLockState(
      initialized: true,
      biometricAvailable: available,
      biometricEnabled: enabled,
      timeout: timeout,
      isLocked: shouldLockOnLaunch,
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
    if (elapsed >= state.timeout.duration) {
      state = state.copyWith(isLocked: true, clearStatusMessage: true);
    }
  }

  Future<bool> unlock({DateTime? now}) async {
    if (!state.isLocked) return true;
    if (state.isAuthenticating) return false;

    state = state.copyWith(isAuthenticating: true, clearStatusMessage: true);
    final bridge = ref.read(biometricAuthBridgeProvider);
    final ok = await bridge.authenticate(
      title: 'Desbloquear MicrofGastos',
      subtitle: 'Usa tu huella dactilar o PIN para entrar',
    );
    _pausedAt = null;

    if (ok) {
      await ref
          .read(expenseRepositoryProvider)
          .setPreference(
            prefLastUnlockedMs,
            (now ?? DateTime.now()).millisecondsSinceEpoch.toString(),
          );
    }

    state = state.copyWith(
      isAuthenticating: false,
      isLocked: !ok,
      statusMessage: ok ? null : 'Toca el botón para intentar de nuevo.',
    );
    return ok;
  }

  Future<bool> unlockAndDisable() async {
    if (state.isAuthenticating) return false;
    state = state.copyWith(isAuthenticating: true, clearStatusMessage: true);
    final bridge = ref.read(biometricAuthBridgeProvider);
    final ok = await bridge.authenticate(
      title: 'Desactivar huella',
      subtitle: 'Confirma tu huella una última vez para quitar el bloqueo',
    );
    _pausedAt = null;

    if (!ok) {
      state = state.copyWith(
        isAuthenticating: false,
        statusMessage: 'Confirma tu huella para poder desactivarla.',
      );
      return false;
    }

    await ref
        .read(expenseRepositoryProvider)
        .setPreference(prefBiometricEnabled, 'false');
    state = state.copyWith(
      isAuthenticating: false,
      biometricEnabled: false,
      isLocked: false,
      statusMessage: 'Desbloqueo con huella desactivado.',
    );
    return true;
  }

  Future<void> setLockTimeout(AppLockTimeout timeout) async {
    await ref
        .read(expenseRepositoryProvider)
        .setPreference(prefLockTimeout, timeout.storageKey);
    state = state.copyWith(timeout: timeout);
  }

  Future<bool> setBiometricEnabled(bool enabled, {DateTime? now}) async {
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
    await repo.setPreference(
      prefLastUnlockedMs,
      (now ?? DateTime.now()).millisecondsSinceEpoch.toString(),
    );
    state = state.copyWith(
      isAuthenticating: false,
      biometricAvailable: true,
      biometricEnabled: true,
      isLocked: false,
      statusMessage:
          'Huella dactilar activada (${state.timeout.label.toLowerCase()}).',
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
