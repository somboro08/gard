import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/error_reporter.dart';
import '../../core/format.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import '../../net/api_exception.dart';
import '../../state/app_controller.dart';
import '../../sync/audit_service.dart';
import '../widgets/bars.dart';
import '../widgets/buttons.dart';
import '../widgets/empty_state.dart';
import '../widgets/pills.dart';

/// Journal d'activité du centre (propriétaire) : qui a remis, encaissé, supprimé, sécurisé…
/// Les remises d'un véhicule sécurisé SANS la clé du téléphone du client sont mises en avant.
class AuditPage extends StatefulWidget {
  const AuditPage({super.key, required this.centerId});

  final String centerId;

  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  AuditFilter _filter = AuditFilter.all;
  final List<AuditEntry> _entries = [];
  int? _next;
  int _risky = 0;
  bool _loading = true;
  bool _more = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool more = false}) async {
    final svc = AppScope.read(context).audit;
    if (svc == null) {
      setState(() {
        _loading = false;
        _error = 'Le journal n\'est pas disponible sur cet appareil.';
      });
      return;
    }
    setState(() {
      if (more) {
        _more = true;
      } else {
        _loading = true;
        _entries.clear();
        _next = null;
      }
      _error = null;
    });
    try {
      final page = await svc.load(widget.centerId, filter: _filter, before: more ? _next : null);
      if (!mounted) return;
      setState(() {
        _entries.addAll(page.entries);
        _next = page.nextBefore;
        _risky = page.riskyLast30Days;
        _loading = false;
        _more = false;
      });
    } catch (e, st) {
      if (e is! ApiException) ErrorReporter.report(e, st, where: 'journal');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _more = false;
        _error = e is ApiException ? e.message : 'Une erreur est survenue. Réessayez.';
      });
    }
  }

  void _pick(AuditFilter f) {
    if (f == _filter) return;
    _filter = f;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: simpleBar(context, 'Journal d\'activité'),
      body: Column(
        children: [
          if (_risky > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _pick(AuditFilter.risky),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: p.warn.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(18)),
                  child: Row(
                    children: [
                      Icon(AppIcons.warning, color: p.warn),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '$_risky remise${_risky > 1 ? 's' : ''} sans la clé du client ces 30 derniers jours. Touchez pour voir.',
                          style: context.tt.bodyMedium?.copyWith(height: 1.3),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: AuditFilter.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final f = AuditFilter.values[i];
                return ChoicePill(label: f.label, selected: f == _filter, onTap: () => _pick(f));
              },
            ),
          ),
          const SizedBox(height: 6),
          Expanded(child: _content(context)),
        ],
      ),
    );
  }

  Widget _content(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return EmptyState(
        icon: AppIcons.cloudOff,
        title: 'Journal indisponible',
        message: _error,
        actionLabel: 'Réessayer',
        onAction: _load,
      );
    }
    if (_entries.isEmpty) {
      return const EmptyState(
        icon: AppIcons.note,
        title: 'Rien à signaler',
        message: 'Aucune activité dans cette catégorie.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      children: [
        for (final e in _entries) _EntryTile(entry: e),
        if (_next != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: GhostButton(
              label: _more ? 'Chargement…' : 'Voir plus',
              icon: AppIcons.chevronDown,
              onPressed: _more ? null : () => _load(more: true),
            ),
          ),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry});

  final AuditEntry entry;

  String get _who => entry.userName == null || entry.userName!.isEmpty ? 'Un agent' : entry.userName!;
  String get _plate => entry.plate.isEmpty ? 'un véhicule sans plaque' : entry.plate;

  String _text() {
    final d = entry.details;
    switch (entry.action) {
      case 'vehicle.collect':
        final unpaid = (d['unpaid'] as num?)?.toInt() ?? 0;
        final how = entry.isRisky
            ? 'SANS la clé du téléphone du client'
            : d['pickupMethod'] == 'key'
                ? 'avec la clé du téléphone du client'
                : 'après contrôle manuel';
        final extra = unpaid > 0 ? ' · impayé ${Fmt.money(unpaid)}' : '';
        return '$_who a remis $_plate $how$extra';
      case 'vehicle.enroll':
        return '$_who a sécurisé $_plate avec le téléphone du client';
      case 'vehicle.keyreset':
        final reason = d['reason'];
        return '$_who a réinitialisé la clé de $_plate${reason is String && reason.isNotEmpty ? ' · motif : $reason' : ''}';
      case 'vehicle.delete':
        return '$_who a supprimé $_plate';
      case 'payment.add':
        final amount = (d['amount'] as num?)?.toInt() ?? 0;
        return '$_who a encaissé ${Fmt.money(amount)} pour $_plate';
      case 'vehicle.price':
        final price = (d['price'] as num?)?.toInt() ?? 0;
        return '$_who a changé le prix de $_plate : ${Fmt.money(price)}';
      default:
        return '$_who · ${entry.action}';
    }
  }

  IconData get _icon => switch (entry.action) {
        'vehicle.collect' => entry.isRisky ? AppIcons.warning : AppIcons.check,
        'vehicle.enroll' || 'vehicle.keyreset' => AppIcons.shield,
        'vehicle.delete' => AppIcons.trash,
        'payment.add' || 'vehicle.price' => AppIcons.wallet,
        _ => AppIcons.note,
      };

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final risky = entry.isRisky || entry.action == 'vehicle.keyreset' || entry.action == 'vehicle.delete';
    final color = entry.isRisky ? p.danger : (risky ? p.warn : p.goldText);
    final id = entry.vehicleId;
    final tappable = id != null && entry.action != 'vehicle.delete';
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: tappable ? () => context.push('/vehicle/$id') : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
              child: Icon(_icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_text(), style: context.tt.bodyMedium?.copyWith(height: 1.3)),
                  const SizedBox(height: 2),
                  Text(Fmt.full(entry.at), style: context.tt.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
