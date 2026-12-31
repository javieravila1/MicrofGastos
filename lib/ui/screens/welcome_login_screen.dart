import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../logic/google_backup_controller.dart';

/// Pantalla inicial minimalista para iniciar sesión con Google y restaurar
/// automáticamente cualquier respaldo previo si la app fue reinstalada.
class WelcomeLoginScreen extends ConsumerWidget {
  const WelcomeLoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backup = ref.watch(googleBackupProvider);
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
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Icon(
                    Icons.mic_rounded,
                    size: 34,
                    color: scheme.onPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'MicrofGastos',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.9,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Inicia sesión con tu cuenta de Google para respaldar todos tus movimientos y recuperarlos automáticamente si cambias o reinstalas.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Column(
                  children: [
                    _FeatureRow(
                      icon: Icons.cloud_done_outlined,
                      text: 'Respaldo automático en tu Google Drive privado',
                    ),
                    SizedBox(height: 12),
                    _FeatureRow(
                      icon: Icons.restore_rounded,
                      text: 'Tus datos vuelven solos al iniciar sesión',
                    ),
                    SizedBox(height: 12),
                    _FeatureRow(
                      icon: Icons.fingerprint_rounded,
                      text: 'Protección opcional con huella dactilar',
                    ),
                  ],
                ),
              ),
              const Spacer(flex: 3),
              if (backup.statusMessage != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    backup.statusMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              FilledButton.icon(
                onPressed: backup.isBusy
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        ref
                            .read(googleBackupProvider.notifier)
                            .connectGoogleAccount();
                      },
                icon: backup.isBusy
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.login_rounded, size: 20),
                label: Text(
                  backup.isBusy
                      ? 'Conectando y restaurando...'
                      : 'Continuar con Google',
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: backup.isBusy
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        ref
                            .read(googleBackupProvider.notifier)
                            .dismissLoginGate();
                      },
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurfaceVariant,
                ),
                child: const Text('Entrar sin cuenta por ahora'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 19, color: scheme.onSurface),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}
