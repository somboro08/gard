import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/app_controller.dart';
import '../../sync/sync_service.dart';
import 'action_tile.dart';
import 'feedback.dart';

String _centerSubtitle(ParkingCenter c) {
  final guard = 'Garde ${Fmt.hours(c.guardHours)}';
  return c.location.isEmpty ? guard : '$guard · ${c.location}';
}

/// Titre d'écran façon WhatsApp : nom du centre en gros + chevron (ouvre le sélecteur).
class CenterTitle extends StatelessWidget {
  const CenterTitle({super.key});

  @override
  Widget build(BuildContext context) {
    final center = AppScope.of(context).current;
    if (center == null) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showCenterSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      center.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.headlineSmall,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(AppIcons.chevronDown, size: 22),
                ],
              ),
              Text(_centerSubtitle(center), style: context.tt.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rappel du centre courant (formulaire d'enregistrement).
class CenterChip extends StatelessWidget {
  const CenterChip({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final center = AppScope.of(context).current;
    if (center == null) return const SizedBox.shrink();
    return Material(
      color: p.field,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => showCenterSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: p.goldTint, shape: BoxShape.circle),
                child: Icon(AppIcons.building, color: p.goldText, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      center.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.tt.titleSmall,
                    ),
                    Text(_centerSubtitle(center), style: context.tt.bodySmall),
                  ],
                ),
              ),
              const Icon(AppIcons.chevronDown, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}

/// Feuille : choisir / modifier / ajouter un centre de garde.
Future<void> showCenterSheet(BuildContext context) {
  final router = GoRouter.of(context);
  return showAppSheet<void>(
    context: context,
    builder: (ctx) => _CenterSheet(router: router),
  );
}

class _CenterSheet extends StatelessWidget {
  const _CenterSheet({required this.router});

  final GoRouter router;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = AppScope.of(context);
    final currentId = c.current?.id;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SheetTitle('Mes centres de garde'),
        for (final center in c.centers)
          ActionTile(
            icon: AppIcons.building,
            title: center.name,
            subtitle: _centerSubtitle(center),
            selected: center.id == currentId,
            onTap: () async {
              await c.selectCenter(center.id);
              if (context.mounted) Navigator.pop(context);
            },
            trailing: IconButton(
              tooltip: 'Modifier',
              icon: Icon(AppIcons.edit, color: p.textSoft),
              onPressed: () {
                Navigator.pop(context);
                router.push('/center/${center.id}/edit');
              },
            ),
          ),
        const SizedBox(height: 4),
        ActionTile(
          icon: AppIcons.add,
          title: 'Ajouter un centre',
          subtitle: 'Un autre parking ou lieu de garde',
          onTap: () {
            Navigator.pop(context);
            router.push('/center/new');
          },
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

String _accountSubtitle(AppController c) {
  final s = c.session;
  if (s == null || !s.signedIn) return 'Facultatif · sauvegarde et partage entre appareils';
  if (s.expired) return 'Session expirée · reconnectez-vous';
  return switch (c.sync?.status.phase) {
    SyncPhase.syncing => 'Synchronisation en cours…',
    SyncPhase.offline => 'Hors-ligne',
    SyncPhase.error => 'Synchronisation impossible',
    _ => s.user?.name ?? 'Connecté',
  };
}

/// Feuille de réglages : thème clair / sombre / auto.
Future<void> showSettingsSheet(BuildContext context) {
  return showAppSheet<void>(context: context, builder: (ctx) => const _SettingsSheet());
}

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = AppScope.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetTitle('Réglages'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text('Apparence', style: context.tt.bodySmall),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor: p.goldTint,
                  selectedForegroundColor: p.text,
                  foregroundColor: p.textSoft,
                  side: BorderSide(color: p.divider, width: 1.5),
                  minimumSize: const Size.fromHeight(52),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Clair')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Sombre')),
                ],
                selected: {c.themeMode},
                onSelectionChanged: (s) => c.setThemeMode(s.first),
              ),
            ),
          ),
          const SizedBox(height: 14),
          ActionTile(
            icon: AppIcons.account,
            title: 'Mon compte',
            subtitle: _accountSubtitle(c),
            onTap: () {
              Navigator.pop(context);
              context.push('/account');
            },
          ),
          const SizedBox(height: 4),
          ActionTile(
            icon: AppIcons.bell,
            title: 'Notifications',
            subtitle: c.notificationsEnabled
                ? 'Confirmations et rappels de fin de garde'
                : 'Désactivées sur ce téléphone',
            onTap: () => c.setNotificationsEnabled(!c.notificationsEnabled),
            trailing: Switch(
              value: c.notificationsEnabled,
              onChanged: (v) => c.setNotificationsEnabled(v),
            ),
          ),
          const SizedBox(height: 4),
          ActionTile(
            icon: AppIcons.shield,
            title: 'Espace client',
            subtitle: 'Faire de ce téléphone la clé de mon véhicule',
            onTap: () {
              Navigator.pop(context);
              context.push('/client');
            },
          ),
          if (c.current != null && c.roleOf(c.current!.id) != null) ...[
            const SizedBox(height: 4),
            ActionTile(
              icon: AppIcons.user,
              title: 'Équipe du centre',
              subtitle: c.roleOf(c.current!.id) == 'owner'
                  ? 'Ajouter ou retirer des agents'
                  : 'Voir les membres du centre',
              onTap: () {
                final id = c.current!.id;
                Navigator.pop(context);
                context.push('/center/$id/team');
              },
            ),
          ],
          if (c.current != null && c.roleOf(c.current!.id) == 'owner') ...[
            const SizedBox(height: 4),
            ActionTile(
              icon: AppIcons.note,
              title: 'Journal d\'activité',
              subtitle: 'Remises, paiements, suppressions, clés',
              onTap: () {
                final id = c.current!.id;
                Navigator.pop(context);
                context.push('/center/$id/audit');
              },
            ),
          ],
          const SizedBox(height: 4),
          ActionTile(
            icon: AppIcons.info,
            title: 'Aide et support',
            subtitle: 'Questions fréquentes, nous contacter',
            onTap: () {
              Navigator.pop(context);
              context.push('/support');
            },
          ),
          const SizedBox(height: 10),
          const _VersionFooter(),
        ],
      ),
    );
  }
}

/// Pied de la feuille de réglages. Sept appuis rapides sur la version ouvrent les réglages
/// avancés (réservés au dépannage) ; l'utilisateur ordinaire n'a jamais à les voir.
class _VersionFooter extends StatefulWidget {
  const _VersionFooter();

  @override
  State<_VersionFooter> createState() => _VersionFooterState();
}

class _VersionFooterState extends State<_VersionFooter> {
  int _taps = 0;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _tap() async {
    final now = DateTime.now();
    _taps = now.difference(_last) > const Duration(seconds: 2) ? 1 : _taps + 1;
    _last = now;
    if (_taps < 7) return;
    _taps = 0;
    final c = AppScope.read(context);
    await c.setDevMode(!c.devMode);
    if (mounted) {
      showToast(context, c.devMode ? 'Réglages avancés activés.' : 'Réglages avancés masqués.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text(
          'Garde · version 1.0\nVos données sont enregistrées sur ce téléphone et envoyées à votre '
          'compte dès qu\'Internet est disponible.',
          style: context.tt.bodySmall?.copyWith(height: 1.4),
        ),
      ),
    );
  }
}
