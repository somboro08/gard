import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../state/app_controller.dart';
import '../widgets/buttons.dart';

/// Premier écran : créer un compte, se connecter, ou continuer sans compte.
/// Avec un compte, les données sont sauvegardées et partagées entre les téléphones et les agents.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(color: p.goldTint, shape: BoxShape.circle),
                      child: Icon(AppIcons.shield, size: 48, color: p.goldText),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Bienvenue sur Garde', textAlign: TextAlign.center, style: context.tt.headlineMedium),
                  const SizedBox(height: 10),
                  Text(
                    'Gérez vos véhicules en garde, même sans Internet. Avec un compte, vos données sont '
                    'sauvegardées et partagées avec vos agents.',
                    textAlign: TextAlign.center,
                    style: context.tt.bodyMedium?.copyWith(color: p.textSoft, height: 1.4),
                  ),
                  const SizedBox(height: 32),
                  PrimaryButton(
                    label: 'Créer un compte',
                    icon: AppIcons.account,
                    onPressed: () => context.push('/account?mode=register'),
                  ),
                  const SizedBox(height: 12),
                  GhostButton(
                    label: 'J\'ai déjà un compte',
                    icon: AppIcons.lock,
                    onPressed: () => context.push('/account'),
                  ),
                  const SizedBox(height: 24),
                  Center(
                    child: TextButton(
                      onPressed: () async {
                        final c = AppScope.read(context);
                        await c.setWelcomeSkipped(true);
                        if (context.mounted) context.go('/onboarding');
                      },
                      child: Text(
                        'Continuer sans compte',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.goldText),
                      ),
                    ),
                  ),
                  Center(
                    child: TextButton(
                      onPressed: () => context.push('/client'),
                      child: Text(
                        'Je suis client · Espace client',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.textSoft),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
