import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../logic/app_lock_controller.dart';
import '../../logic/google_backup_controller.dart';
import 'biometric_lock_screen.dart';
import 'home_screen.dart';
import 'welcome_login_screen.dart';

/// Puerta de entrada de la app:
/// 1. Espera la lectura rápida de sesión de Google y estado de huella.
/// 2. Muestra el login con Google en la primera apertura (o al cerrar sesión).
/// 3. Superpone el bloqueo con huella dactilar siempre que esté activado.
class AppEntryGate extends ConsumerStatefulWidget {
  const AppEntryGate({super.key});

  @override
  ConsumerState<AppEntryGate> createState() => _AppEntryGateState();
}

class _AppEntryGateState extends ConsumerState<AppEntryGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final notifier = ref.read(appLockProvider.notifier);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      notifier.onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      notifier.onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final googleBackup = ref.watch(googleBackupProvider);
    final appLock = ref.watch(appLockProvider);
    final scheme = Theme.of(context).colorScheme;

    if (!googleBackup.initialized || !appLock.initialized) {
      return Scaffold(
        body: Center(
          child: Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Icon(Icons.mic_rounded, size: 28, color: scheme.onPrimary),
          ),
        ),
      );
    }

    final showLogin =
        !googleBackup.isConnected && !googleBackup.loginGateDismissed;

    return Stack(
      children: [
        if (showLogin) const WelcomeLoginScreen() else const HomeScreen(),
        if (appLock.isLocked)
          const Positioned.fill(child: BiometricLockScreen()),
      ],
    );
  }
}
