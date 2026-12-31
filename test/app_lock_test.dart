import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:microfgastos/data/expense_repository.dart';
import 'package:microfgastos/logic/app_lock_controller.dart';
import 'package:microfgastos/logic/biometric_auth_bridge.dart';
import 'package:microfgastos/logic/providers.dart';

class _FakeBiometricBridge extends BiometricAuthBridge {
  _FakeBiometricBridge({this.available = true, this.authResult = true});

  bool available;
  bool authResult;
  int authCalls = 0;

  @override
  Future<bool> canAuthenticate() async => available;

  @override
  Future<bool> authenticate({
    required String title,
    required String subtitle,
  }) async {
    authCalls++;
    return authResult;
  }
}

class _FakePrefsRepository implements ExpenseRepository {
  final Map<String, String> prefs = {};

  @override
  Future<String?> getPreference(String key) async => prefs[key];

  @override
  Future<void> setPreference(String key, String value) async {
    prefs[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('AppLockNotifier · bloqueo por huella dactilar', () {
    test(
      'requiere confirmación de huella al activar y persiste preferencia',
      () async {
        final repo = _FakePrefsRepository();
        final bridge = _FakeBiometricBridge(available: true, authResult: true);
        final container = ProviderContainer(
          overrides: [
            expenseRepositoryProvider.overrideWithValue(repo),
            biometricAuthBridgeProvider.overrideWithValue(bridge),
          ],
        );
        addTearDown(container.dispose);

        await container.read(appLockProvider.notifier).initialize();
        expect(container.read(appLockProvider).biometricEnabled, isFalse);
        expect(container.read(appLockProvider).isLocked, isFalse);

        final enabled = await container
            .read(appLockProvider.notifier)
            .setBiometricEnabled(true);
        expect(enabled, isTrue);
        expect(bridge.authCalls, 1);
        expect(
          repo.prefs[AppLockNotifier.prefBiometricEnabled],
          equals('true'),
        );
        expect(container.read(appLockProvider).biometricEnabled, isTrue);
      },
    );

    test('no activa si el usuario cancela la huella', () async {
      final repo = _FakePrefsRepository();
      final bridge = _FakeBiometricBridge(available: true, authResult: false);
      final container = ProviderContainer(
        overrides: [
          expenseRepositoryProvider.overrideWithValue(repo),
          biometricAuthBridgeProvider.overrideWithValue(bridge),
        ],
      );
      addTearDown(container.dispose);

      await container.read(appLockProvider.notifier).initialize();
      final enabled = await container
          .read(appLockProvider.notifier)
          .setBiometricEnabled(true);
      expect(enabled, isFalse);
      expect(container.read(appLockProvider).biometricEnabled, isFalse);
      expect(repo.prefs[AppLockNotifier.prefBiometricEnabled], isNull);
    });

    test(
      'arranca bloqueada cuando ya estaba activa y desbloquea al validar',
      () async {
        final repo = _FakePrefsRepository()
          ..prefs[AppLockNotifier.prefBiometricEnabled] = 'true';
        final bridge = _FakeBiometricBridge(available: true, authResult: true);
        final container = ProviderContainer(
          overrides: [
            expenseRepositoryProvider.overrideWithValue(repo),
            biometricAuthBridgeProvider.overrideWithValue(bridge),
          ],
        );
        addTearDown(container.dispose);

        await container.read(appLockProvider.notifier).initialize();
        expect(container.read(appLockProvider).isLocked, isTrue);

        final ok = await container.read(appLockProvider.notifier).unlock();
        expect(ok, isTrue);
        expect(container.read(appLockProvider).isLocked, isFalse);
      },
    );

    test(
      'bloquea al volver de segundo plano y respeta suppressNextLock',
      () async {
        final repo = _FakePrefsRepository()
          ..prefs[AppLockNotifier.prefBiometricEnabled] = 'true';
        final bridge = _FakeBiometricBridge(available: true, authResult: true);
        final container = ProviderContainer(
          overrides: [
            expenseRepositoryProvider.overrideWithValue(repo),
            biometricAuthBridgeProvider.overrideWithValue(bridge),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(appLockProvider.notifier);
        await notifier.initialize();
        await notifier.unlock();
        expect(container.read(appLockProvider).isLocked, isFalse);

        final t0 = DateTime(2026, 12, 31, 15, 0, 0);
        // Pausa breve (< 2s) no debe bloquear
        notifier.onAppPaused(now: t0);
        notifier.onAppResumed(now: t0.add(const Duration(seconds: 1)));
        expect(container.read(appLockProvider).isLocked, isFalse);

        // Pausa >= 2s sí debe bloquear
        notifier.onAppPaused(now: t0);
        notifier.onAppResumed(now: t0.add(const Duration(seconds: 5)));
        expect(container.read(appLockProvider).isLocked, isTrue);

        await notifier.unlock();
        // Con suppressNextLock (ej. selector de cuenta Google) no bloquea al regresar
        notifier.suppressNextLock();
        notifier.onAppPaused(now: t0);
        notifier.onAppResumed(now: t0.add(const Duration(seconds: 30)));
        expect(container.read(appLockProvider).isLocked, isFalse);
      },
    );
  });
}
