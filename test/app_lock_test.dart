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
  group('AppLockNotifier · bloqueo por huella dactilar inteligente', () {
    test(
      'migra y desactiva el bloqueo anterior que pedía huella en cada entrada',
      () async {
        final repo = _FakePrefsRepository()
          ..prefs[AppLockNotifier.legacyPrefBiometricEnabled] = 'true';
        final bridge = _FakeBiometricBridge(available: true, authResult: true);
        final container = ProviderContainer(
          overrides: [
            expenseRepositoryProvider.overrideWithValue(repo),
            biometricAuthBridgeProvider.overrideWithValue(bridge),
          ],
        );
        addTearDown(container.dispose);

        await container.read(appLockProvider.notifier).initialize();
        expect(
          repo.prefs[AppLockNotifier.legacyPrefBiometricEnabled],
          equals('false'),
        );
        expect(container.read(appLockProvider).biometricEnabled, isFalse);
        expect(container.read(appLockProvider).isLocked, isFalse);
      },
    );

    test('requiere confirmación de huella al activar y usa intervalo de 15 min por defecto', () async {
      final repo = _FakePrefsRepository();
      final bridge = _FakeBiometricBridge(available: true, authResult: true);
      final container = ProviderContainer(
        overrides: [
          expenseRepositoryProvider.overrideWithValue(repo),
          biometricAuthBridgeProvider.overrideWithValue(bridge),
        ],
      );
      addTearDown(container.dispose);

      final t0 = DateTime(2026, 12, 31, 16, 0);
      await container.read(appLockProvider.notifier).initialize(now: t0);
      expect(container.read(appLockProvider).biometricEnabled, isFalse);
      expect(container.read(appLockProvider).isLocked, isFalse);

      final enabled = await container
          .read(appLockProvider.notifier)
          .setBiometricEnabled(true, now: t0);
      expect(enabled, isTrue);
      expect(bridge.authCalls, 1);
      expect(repo.prefs[AppLockNotifier.prefBiometricEnabled], equals('true'));
      expect(
        container.read(appLockProvider).timeout,
        equals(AppLockTimeout.minutes15),
      );
    });

    test(
      'no bloquea en frío dentro de los 15 minutos y sí bloquea después',
      () async {
        final t0 = DateTime(2026, 12, 31, 16, 0);
        final repo = _FakePrefsRepository()
          ..prefs[AppLockNotifier.prefBiometricEnabled] = 'true'
          ..prefs[AppLockNotifier.prefLastUnlockedMs] = t0
              .millisecondsSinceEpoch
              .toString();
        final bridge = _FakeBiometricBridge(available: true, authResult: true);
        final container = ProviderContainer(
          overrides: [
            expenseRepositoryProvider.overrideWithValue(repo),
            biometricAuthBridgeProvider.overrideWithValue(bridge),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(appLockProvider.notifier)
            .initialize(now: t0.add(const Duration(minutes: 10)));
        expect(container.read(appLockProvider).isLocked, isFalse);

        await container
            .read(appLockProvider.notifier)
            .initialize(now: t0.add(const Duration(minutes: 16)));
        expect(container.read(appLockProvider).isLocked, isTrue);

        final ok = await container
            .read(appLockProvider.notifier)
            .unlock(now: t0.add(const Duration(minutes: 16)));
        expect(ok, isTrue);
        expect(container.read(appLockProvider).isLocked, isFalse);
      },
    );

    test('no bloquea tras pausas cortas y respeta suppressNextLock', () async {
      final t0 = DateTime(2026, 12, 31, 16, 0);
      final repo = _FakePrefsRepository()
        ..prefs[AppLockNotifier.prefBiometricEnabled] = 'true'
        ..prefs[AppLockNotifier.prefLastUnlockedMs] = t0.millisecondsSinceEpoch
            .toString();
      final bridge = _FakeBiometricBridge(available: true, authResult: true);
      final container = ProviderContainer(
        overrides: [
          expenseRepositoryProvider.overrideWithValue(repo),
          biometricAuthBridgeProvider.overrideWithValue(bridge),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(appLockProvider.notifier);
      await notifier.initialize(now: t0);
      expect(container.read(appLockProvider).isLocked, isFalse);

      // Pausa de 5 segundos no debe pedir huella
      notifier.onAppPaused(now: t0);
      notifier.onAppResumed(now: t0.add(const Duration(seconds: 5)));
      expect(container.read(appLockProvider).isLocked, isFalse);

      // Pausa de 16 minutos sí bloquea
      notifier.onAppPaused(now: t0);
      notifier.onAppResumed(now: t0.add(const Duration(minutes: 16)));
      expect(container.read(appLockProvider).isLocked, isTrue);

      await notifier.unlock(now: t0.add(const Duration(minutes: 16)));
      notifier.suppressNextLock();
      notifier.onAppPaused(now: t0.add(const Duration(minutes: 16)));
      notifier.onAppResumed(now: t0.add(const Duration(hours: 2)));
      expect(container.read(appLockProvider).isLocked, isFalse);
    });

    test(
      'unlockAndDisable verifica la huella una vez y desactiva el bloqueo',
      () async {
        final t0 = DateTime(2026, 12, 31, 16, 0);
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
        await notifier.initialize(now: t0);
        expect(container.read(appLockProvider).isLocked, isTrue);

        final ok = await notifier.unlockAndDisable();
        expect(ok, isTrue);
        expect(bridge.authCalls, 1);
        expect(container.read(appLockProvider).biometricEnabled, isFalse);
        expect(container.read(appLockProvider).isLocked, isFalse);
        expect(
          repo.prefs[AppLockNotifier.prefBiometricEnabled],
          equals('false'),
        );
      },
    );
  });
}
