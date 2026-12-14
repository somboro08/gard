import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'core/icons.dart';
import 'data/models.dart';
import 'state/app_controller.dart';
import 'security/pickup_crypto.dart';
import 'ui/pages/account_page.dart';
import 'ui/pages/audit_page.dart';
import 'ui/pages/client_page.dart';
import 'ui/pages/exchange_page.dart';
import 'ui/pages/team_page.dart';
import 'ui/pages/welcome_page.dart';
import 'ui/pages/center_form_page.dart';
import 'ui/pages/find_page.dart';
import 'ui/pages/register_page.dart';
import 'ui/pages/revenue_page.dart';
import 'ui/pages/scan_plate_page.dart';
import 'ui/pages/scan_qr_page.dart';
import 'ui/pages/shell_page.dart';
import 'ui/pages/support_page.dart';
import 'ui/pages/ticket_page.dart';
import 'ui/pages/vehicle_page.dart';
import 'ui/widgets/bars.dart';
import 'ui/widgets/empty_state.dart';
import 'ui/widgets/exit_guard.dart';
import 'ui/widgets/fluid.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Routes :
///  /welcome               premier lancement : créer un compte / se connecter / continuer sans compte
///  /onboarding            créer le 1er centre
///  /find   | /register    les 2 onglets du bas
///  /revenue               revenus par jour / semaine
///  /account               compte et synchronisation
///  /support               aide, contact du support, rapport technique
///  /center/:id/audit      journal d'activité (propriétaire)
///  /center/new            nouveau centre            (glisse depuis la droite)
///  /center/:id/edit       modifier un centre
///  /vehicle/:id           fiche + vérification     (?t=1 : ticket déjà validé)
///  /vehicle/:id/edit      modifier un véhicule
///  /ticket/:id            ticket QR du client      (monte depuis le bas)
///  /scan/qr | /scan/plate scanners plein écran     (montent depuis le bas)
GoRouter buildRouter(AppController controller) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/find',
    refreshListenable: controller,
    redirect: (context, state) {
      final location = state.matchedLocation;
      if (controller.centers.isEmpty) {
        // Sans centre : accueil, ou écran Compte (se connecter pour retrouver ses centres).
        const open = {'/welcome', '/onboarding', '/account', '/client', '/scan/request', '/scan/response'};
        if (open.contains(location)) return null;
        return controller.shouldShowWelcome ? '/welcome' : '/onboarding';
      }
      if (location == '/onboarding' || location == '/welcome') return '/find';
      return null;
    },
    routes: [
      GoRoute(
        path: '/welcome',
        pageBuilder: (context, state) => fadePage(state, const ExitGuard(child: WelcomePage())),
      ),
      GoRoute(
        path: '/onboarding',
        pageBuilder: (context, state) => fadePage(state, const ExitGuard(child: CenterFormPage(onboarding: true))),
      ),
      StatefulShellRoute(
        builder: (context, state, shell) => shell,
        navigatorContainerBuilder: (context, shell, children) =>
            ShellPage(shell: shell, children: children),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/find',
                pageBuilder: (context, state) => const NoTransitionPage(child: FindPage()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/register',
                pageBuilder: (context, state) => const NoTransitionPage(child: RegisterPage()),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/account',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => slidePage(state, AccountPage(startRegister: state.uri.queryParameters['mode'] == 'register')),
      ),
      GoRoute(
        path: '/support',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => slidePage(state, const SupportPage()),
      ),
      GoRoute(
        path: '/client',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => slidePage(state, const ClientPage()),
      ),
      GoRoute(
        path: '/exchange',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) {
          final ex = state.extra;
          return slidePage(state, ex is AgentExchange ? ExchangePage(exchange: ex) : const _NotFoundPage());
        },
      ),
      GoRoute(
        path: '/center/:id/team',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            slidePage(state, TeamPage(centerId: state.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/center/:id/audit',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            slidePage(state, AuditPage(centerId: state.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/revenue',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => slidePage(state, const RevenuePage()),
      ),
      GoRoute(
        path: '/center/new',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => slidePage(state, const CenterFormPage()),
      ),
      GoRoute(
        path: '/center/:id/edit',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) {
          final center = AppScope.read(context).centerById(state.pathParameters['id']!);
          return slidePage(
            state,
            center == null ? const _NotFoundPage() : CenterFormPage(editing: center),
          );
        },
      ),
      GoRoute(
        path: '/vehicle/:id',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => slidePage(
          state,
          VehiclePage(
            id: state.pathParameters['id']!,
            ticketVerified: state.uri.queryParameters['t'] == '1',
          ),
        ),
        routes: [
          GoRoute(
            path: 'edit',
            parentNavigatorKey: rootNavigatorKey,
            pageBuilder: (context, state) {
              final vehicle = state.extra;
              return slidePage(
                state,
                vehicle is Vehicle ? RegisterPage(editing: vehicle) : const _NotFoundPage(),
              );
            },
          ),
        ],
      ),
      GoRoute(
        path: '/ticket/:id',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) =>
            risePage(state, TicketPage(id: state.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/scan/qr',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => risePage(state, const ScanQrPage()),
      ),
      // Remise sécurisée : le client scanne la demande de l'agent, l'agent scanne la réponse.
      GoRoute(
        path: '/scan/request',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => risePage(
          state,
          ScanQrPage(
            accept: (raw) => PickupRequest.parse(raw) != null,
            hint: 'Scannez le QR affiché par l\'agent',
            unknownHint: 'Ce QR n\'est pas une demande Garde.',
            allowManual: false,
          ),
        ),
      ),
      GoRoute(
        path: '/scan/response',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => risePage(
          state,
          ScanQrPage(
            accept: (raw) => PickupCodec.decode(raw) != null,
            hint: 'Scannez la réponse sur le téléphone du client',
            unknownHint: 'Ce QR n\'est pas une réponse Garde.',
            allowManual: false,
          ),
        ),
      ),
      GoRoute(
        path: '/scan/plate',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => risePage(state, const ScanPlatePage()),
      ),
    ],
  );
}

class _NotFoundPage extends StatelessWidget {
  const _NotFoundPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: simpleBar(context, 'Introuvable'),
      body: const EmptyState(icon: AppIcons.warning, title: 'Page introuvable'),
    );
  }
}
