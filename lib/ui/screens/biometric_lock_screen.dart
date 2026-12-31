import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../logic/app_lock_controller.dart';

/// Pantalla minimalista de desbloqueo por huella dactilar / PIN del teléfono.
class BiometricLockScreen extends ConsumerStatefulWidget {
  const BiometricLockScreen({super.key});

  @override
  ConsumerState<BiometricLockScreen> createState() =>
      _BiometricLockScreenState();
}

class _BiometricLockScreenState extends ConsumerState<BiometricLockScreen> {
  bool _promptedOnce = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _promptedOnce) return;
      _promptedOnce = true;
      ref.read(appLockProvider.notifier).unlock();
    });
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 2),
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.fingerprint_rounded,
                    size: 44,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'MicrofGastos',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                lock.statusMessage ?? 'Usa tu huella dactilar para entrar',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: scheme.onSurfaceVariant),
              ),
              const Spacer(flex: 3),
              FilledButton.icon(
                onPressed: lock.isAuthenticating
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        ref.read(appLockProvider.notifier).unlock();
                      },
                icon: const Icon(Icons.fingerprint_rounded, size: 22),
                label: Text(
                  lock.isAuthenticating
                      ? 'Verificando...'
                      : 'Desbloquear con huella',
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: lock.isAuthenticating
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        ref.read(appLockProvider.notifier).unlockAndDisable();
                      },
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurfaceVariant,
                ),
                child: const Text('Desactivar huella para no pedirla más'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
