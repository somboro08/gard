import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../remote/remote_config.dart';
import '../../remote/remote_config_service.dart';
import '../../state/app_controller.dart';
import 'buttons.dart';

/// Ouvre un lien https dans le navigateur (jamais d'autre schéma).
Future<void> openRemoteLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return;
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

class _Look {
  const _Look(this.icon, this.fg, this.bg);
  final IconData icon;
  final Color fg;
  final Color bg;
}

_Look _look(AppPalette p, AnnouncementLevel l) => switch (l) {
      AnnouncementLevel.info => _Look(Icons.info_outline_rounded, p.goldText, p.goldTint),
      AnnouncementLevel.success => _Look(Icons.check_circle_outline_rounded, p.success, p.successTint),
      AnnouncementLevel.warning => _Look(Icons.warning_amber_rounded, p.warn, p.warnTint),
      AnnouncementLevel.critical => _Look(Icons.error_outline_rounded, p.danger, p.dangerTint),
    };

bool _signedIn(AppController c) => c.session?.signedIn ?? false;

/// Couche posée sur toute l'application : mur de mise à jour obligatoire, annonces en
/// fenêtre (modal) ou en panneau du bas. Les cartes et la maintenance sont dans [RemoteBanners].
class RemoteOverlay extends StatelessWidget {
  const RemoteOverlay({super.key, required this.controller, required this.child});

  final AppController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final remote = controller.remote;
    if (remote == null) return child;
    return ListenableBuilder(
      listenable: Listenable.merge([remote, if (controller.session != null) controller.session!]),
      builder: (context, _) {
        final signedIn = _signedIn(controller);
        Widget? layer;
        if (remote.updateRequired) {
          layer = _UpdateWall(key: const ValueKey('wall'), config: remote.config);
        } else {
          final modals = remote.visible(AnnouncementStyle.modal, signedIn: signedIn);
          final sheets = remote.visible(AnnouncementStyle.sheet, signedIn: signedIn);
          if (modals.isNotEmpty) {
            layer = _Scrim(
              key: ValueKey('m${modals.first.key}'),
              announcement: modals.first,
              remote: remote,
              sheet: false,
            );
          } else if (sheets.isNotEmpty) {
            layer = _Scrim(
              key: ValueKey('s${sheets.first.key}'),
              announcement: sheets.first,
              remote: remote,
              sheet: true,
            );
          }
        }
        return Stack(
          children: [
            child,
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: layer ?? const SizedBox.shrink(key: ValueKey('none')),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _UpdateWall extends StatelessWidget {
  const _UpdateWall({super.key, required this.config});

  final RemoteConfig config;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final canOpen = Uri.tryParse(config.updateUrl)?.scheme == 'https';
    return Material(
      color: p.bg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.system_update_rounded, size: 64, color: p.goldText),
              const SizedBox(height: 20),
              Text(
                'Mise à jour nécessaire',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.text),
              ),
              const SizedBox(height: 12),
              Text(
                canOpen
                    ? 'Cette version de Garde n\'est plus prise en charge. Installez la nouvelle version pour continuer. Vos données sont conservées.'
                    : 'Cette version de Garde n\'est plus prise en charge. Contactez votre responsable pour obtenir la nouvelle version.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, height: 1.4, color: p.textSoft),
              ),
              const SizedBox(height: 28),
              if (canOpen) PrimaryButton(label: 'Mettre à jour', onPressed: () => openRemoteLink(config.updateUrl)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fond assombri + fenêtre centrale (modal) ou panneau collé en bas (sheet).
class _Scrim extends StatelessWidget {
  const _Scrim({super.key, required this.announcement, required this.remote, required this.sheet});

  final Announcement announcement;
  final RemoteConfigService remote;
  final bool sheet;

  @override
  Widget build(BuildContext context) {
    final a = announcement;
    final p = context.pal;
    final look = _look(p, a.level);

    Future<void> close() => remote.dismiss(a);
    final panel = Container(
      constraints: const BoxConstraints(maxWidth: 480),
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
      decoration: BoxDecoration(
        color: p.sheet,
        borderRadius: sheet
            ? const BorderRadius.vertical(top: Radius.circular(28))
            : BorderRadius.circular(28),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: look.bg, shape: BoxShape.circle),
                  child: Icon(look.icon, color: look.fg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    a.title,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.text),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Text(a.body, style: TextStyle(fontSize: 16, height: 1.4, color: p.textSoft)),
              ),
            ),
            const SizedBox(height: 20),
            if (a.hasAction)
              PrimaryButton(
                label: a.actionLabel,
                onPressed: () {
                  openRemoteLink(a.actionUrl);
                  if (a.dismissible) close();
                },
              ),
            if (a.dismissible) ...[
              if (a.hasAction) const SizedBox(height: 10),
              a.hasAction
                  ? GhostButton(label: 'Fermer', onPressed: close)
                  : PrimaryButton(label: 'Compris', onPressed: close),
            ],
          ],
        ),
      ),
    );

    return Material(
      color: Colors.black54,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: a.dismissible ? close : null,
        child: Align(
          alignment: sheet ? Alignment.bottomCenter : Alignment.center,
          child: GestureDetector(
            onTap: () {},
            child: Padding(
              padding: sheet ? EdgeInsets.zero : const EdgeInsets.all(20),
              child: panel,
            ),
          ),
        ),
      ),
    );
  }
}

/// Bandeaux au-dessus de la barre de navigation : maintenance, nouvelle version, annonces « carte ».
class RemoteBanners extends StatelessWidget {
  const RemoteBanners({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.read(context);
    final remote = controller.remote;
    if (remote == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([remote, if (controller.session != null) controller.session!]),
      builder: (context, _) {
        final p = context.pal;
        final cards = remote.visible(AnnouncementStyle.card, signedIn: _signedIn(controller));
        final items = <Widget>[
          if (remote.maintenance)
            _Notice(
              key: const ValueKey('maintenance'),
              look: _look(p, AnnouncementLevel.warning),
              title: 'Maintenance en cours',
              body: remote.config.maintenanceMessage.isEmpty
                  ? 'La synchronisation est suspendue. Vous pouvez continuer à travailler : tout sera envoyé ensuite.'
                  : '${remote.config.maintenanceMessage}\nVous pouvez continuer à travailler : tout sera envoyé ensuite.',
            ),
          if (remote.updateHintVisible)
            _Notice(
              key: ValueKey(remote.updateKey),
              look: _look(p, AnnouncementLevel.info),
              title: 'Nouvelle version disponible',
              body: 'La version ${remote.config.latestVersion} de Garde est prête.',
              actionLabel: Uri.tryParse(remote.config.updateUrl)?.scheme == 'https' ? 'Mettre à jour' : null,
              onAction: () => openRemoteLink(remote.config.updateUrl),
              onClose: () => remote.dismissKey(remote.updateKey),
            ),
          for (final a in cards.take(2))
            _Notice(
              key: ValueKey(a.key),
              look: _look(p, a.level),
              title: a.title,
              body: a.body,
              actionLabel: a.hasAction ? a.actionLabel : null,
              onAction: () => openRemoteLink(a.actionUrl),
              onClose: a.dismissible ? () => remote.dismiss(a) : null,
            ),
        ];
        return AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: items.isEmpty
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Column(mainAxisSize: MainAxisSize.min, children: items),
                ),
        );
      },
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.look,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
    this.onClose,
  });

  final _Look look;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(color: look.bg, borderRadius: BorderRadius.circular(18)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(look.icon, color: look.fg, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.text)),
                const SizedBox(height: 2),
                Text(body, style: TextStyle(fontSize: 14, height: 1.35, color: p.text)),
                if (actionLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: GestureDetector(
                      onTap: onAction,
                      child: Text(
                        actionLabel!,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: look.fg),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              tooltip: 'Fermer',
              icon: Icon(Icons.close_rounded, size: 20, color: p.textSoft),
            ),
        ],
      ),
    );
  }
}
