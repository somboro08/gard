import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_info.dart';
import '../../core/error_reporter.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../state/app_controller.dart';
import '../widgets/action_tile.dart';
import '../widgets/bars.dart';
import '../widgets/buttons.dart';
import '../widgets/feedback.dart';

const List<(String, String)> _faq = [
  (
    'Puis-je travailler sans Internet ?',
    'Oui. Tout ce que vous enregistrez reste sur le téléphone et est envoyé automatiquement dès que la connexion revient. Un compte est nécessaire pour partager le centre avec d\'autres agents.',
  ),
  (
    'Je ne peux pas me connecter',
    'Vérifiez le numéro et le mot de passe. Après plusieurs essais ratés, attendez quelques minutes. Si le message dit que le compte est suspendu, ou si vous avez oublié le mot de passe, contactez le support : un mot de passe temporaire peut vous être donné.',
  ),
  (
    'J\'ai changé de téléphone',
    'Installez Garde, puis connectez-vous avec le même compte : vos centres et véhicules sont récupérés. Les données enregistrées sans compte restent sur l\'ancien téléphone.',
  ),
  (
    'Le service met du temps à répondre',
    'Après une longue période sans utilisation, le serveur peut mettre jusqu\'à une minute à se réveiller. Ce que vous saisissez n\'est pas perdu : tout est envoyé ensuite.',
  ),
  (
    'Comment remettre un véhicule ?',
    'Onglet « Retrouver » : scannez le QR du ticket ou saisissez le code, vérifiez la plaque, puis validez la remise et le paiement.',
  ),
];

/// Aide : questions fréquentes, contact du support (numéro défini depuis la console d'administration),
/// informations utiles et envoi d'un rapport technique.
class SupportPage extends StatefulWidget {
  const SupportPage({super.key});

  @override
  State<SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<SupportPage> {
  bool _sending = false;

  String _info(AppController c) {
    final lines = ErrorReporter.recent;
    return [
      'Garde $appVersion',
      if (c.session?.signedIn ?? false) 'Compte connecté' else 'Sans compte',
      if (c.current != null) 'Centre : ${c.current!.name}',
      if (lines.isNotEmpty) 'Événements récents :\n${lines.reversed.take(10).join('\n')}',
    ].join('\n');
  }

  Future<void> _open(Uri uri) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) showToast(context, 'Impossible d\'ouvrir ce lien.', error: true);
    } catch (_) {
      if (mounted) showToast(context, 'Impossible d\'ouvrir ce lien.', error: true);
    }
  }

  Future<void> _sendReport(AppController c) async {
    setState(() => _sending = true);
    final ok = await c.errorUploader?.sendReport(_info(c)) ?? false;
    if (!mounted) return;
    setState(() => _sending = false);
    showToast(
      context,
      ok ? 'Rapport envoyé. Merci !' : 'Envoi impossible pour le moment (pas de connexion ?).',
      error: !ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = AppScope.of(context);
    final cfg = c.remote?.config;
    final digits = (cfg?.supportPhone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final email = cfg?.supportEmail ?? '';

    return Scaffold(
      backgroundColor: p.bg,
      appBar: simpleBar(context, 'Aide et support'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('Nous contacter', style: context.tt.titleMedium),
          const SizedBox(height: 8),
          if (digits.isEmpty && email.isEmpty)
            Text(
              'Contactez votre responsable ou la personne qui vous a fourni l\'application.',
              style: context.tt.bodyMedium,
            ),
          if (digits.isNotEmpty) ...[
            ActionTile(
              icon: AppIcons.phone,
              title: 'Écrire sur WhatsApp',
              subtitle: 'Réponse en général dans la journée',
              onTap: () => _open(Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent('Bonjour, j\'utilise Garde (version $appVersion) et j\'ai besoin d\'aide.')}')),
            ),
            const SizedBox(height: 4),
            ActionTile(
              icon: AppIcons.phone,
              title: 'Appeler',
              subtitle: cfg!.supportPhone,
              onTap: () => _open(Uri(scheme: 'tel', path: cfg.supportPhone)),
            ),
          ],
          if (email.isNotEmpty) ...[
            const SizedBox(height: 4),
            ActionTile(
              icon: AppIcons.send,
              title: 'Écrire un e-mail',
              subtitle: email,
              onTap: () => _open(Uri(scheme: 'mailto', path: email, queryParameters: {'subject': 'Aide Garde $appVersion'})),
            ),
          ],
          const SizedBox(height: 24),
          Text('Questions fréquentes', style: context.tt.titleMedium),
          const SizedBox(height: 4),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: Column(
              children: [
                for (final (q, a) in _faq)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    iconColor: p.textSoft,
                    collapsedIconColor: p.textSoft,
                    title: Text(q, style: context.tt.titleSmall),
                    children: [Text(a, style: context.tt.bodyMedium?.copyWith(height: 1.4))],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('Un problème avec l\'appli ?', style: context.tt.titleMedium),
          const SizedBox(height: 6),
          Text(
            'Envoyez un rapport technique : il contient seulement la version de l\'appli et les derniers incidents, sans vos clients ni vos véhicules.',
            style: context.tt.bodySmall?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 12),
          PrimaryButton(
            label: 'Envoyer un rapport',
            icon: AppIcons.send,
            loading: _sending,
            onPressed: () => _sendReport(c),
          ),
          const SizedBox(height: 10),
          GhostButton(
            label: 'Copier les informations',
            icon: AppIcons.copy,
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _info(c)));
              if (context.mounted) showToast(context, 'Informations copiées.');
            },
          ),
          const SizedBox(height: 18),
          Center(child: Text('Garde $appVersion', style: context.tt.bodySmall)),
        ],
      ),
    );
  }
}
