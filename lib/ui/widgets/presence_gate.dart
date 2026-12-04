import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../security/pin_store.dart';
import '../../state/app_controller.dart';
import 'feedback.dart';

/// Exige la présence du propriétaire du téléphone avant une action sensible
/// (sécuriser un véhicule, prouver qu'on en est le propriétaire, oublier une clé) :
/// empreinte / visage / verrouillage d'écran s'ils existent, sinon un code à 4–6 chiffres.
/// Un agent qui tient le téléphone d'un client ne peut donc pas valider à sa place.
Future<bool> requirePresence(BuildContext context, {required String reason}) async {
  final p = AppScope.read(context).presence;
  if (p == null) return true; // tests uniquement : le coffre client n'est pas branché
  if (await p.lock.isAvailable()) {
    final ok = await p.lock.authenticate(reason);
    if (!ok && context.mounted) showToast(context, 'Vérification annulée.', error: true);
    return ok;
  }
  if (!context.mounted) return false;
  return showPinDialog(context, pin: p.pin, reason: reason);
}

/// Saisie du code (création au premier usage, puis vérification).
Future<bool> showPinDialog(BuildContext context, {required PinStore pin, required String reason}) async {
  final exists = await pin.isSet();
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PinDialog(pin: pin, reason: reason, create: !exists),
  );
  return ok ?? false;
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.pin, required this.reason, required this.create});

  final PinStore pin;
  final String reason;
  final bool create;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _code = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _code.text.trim();
    if (!PinStore.isValidFormat(code)) {
      setState(() => _error = 'Le code comporte ${PinStore.minLength} à ${PinStore.maxLength} chiffres.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    if (widget.create) {
      if (code != _confirm.text.trim()) {
        setState(() {
          _busy = false;
          _error = 'Les deux codes ne sont pas identiques.';
        });
        return;
      }
      await widget.pin.set(code);
      if (mounted) Navigator.pop(context, true);
      return;
    }
    final r = await widget.pin.verify(code);
    if (!mounted) return;
    switch (r.outcome) {
      case PinOutcome.ok:
        Navigator.pop(context, true);
      case PinOutcome.wrong:
        _code.clear();
        setState(() {
          _busy = false;
          _error = 'Code incorrect. ${r.attemptsLeft} essai${r.attemptsLeft > 1 ? 's' : ''} restant${r.attemptsLeft > 1 ? 's' : ''}.';
        });
      case PinOutcome.locked:
        final mins = r.lockedUntil == null ? 5 : (r.lockedUntil!.difference(DateTime.now()).inSeconds / 60).ceil().clamp(1, 60);
        _code.clear();
        setState(() {
          _busy = false;
          _error = 'Trop d\'erreurs. Réessayez dans $mins min.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AlertDialog(
      backgroundColor: p.sheet,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Text(widget.create ? 'Créez un code' : 'Saisissez votre code', style: context.tt.titleLarge),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.create
                ? 'Ce téléphone n\'a ni empreinte ni verrouillage d\'écran. Ce code protège vos véhicules : '
                    'sans lui, personne ne peut agir à votre place.'
                : widget.reason,
            style: context.tt.bodyMedium?.copyWith(height: 1.35),
          ),
          const SizedBox(height: 14),
          _codeField(_code, widget.create ? 'Code (4 à 6 chiffres)' : 'Code', autofocus: true),
          if (widget.create) ...[
            const SizedBox(height: 10),
            _codeField(_confirm, 'Confirmez le code'),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: context.tt.bodySmall?.copyWith(color: p.danger)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text('Annuler', style: TextStyle(color: p.textSoft, fontSize: 17, fontWeight: FontWeight.w600)),
        ),
        TextButton(
          onPressed: _busy ? null : _submit,
          child: Text('Valider', style: TextStyle(color: p.goldText, fontSize: 17, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }

  Widget _codeField(TextEditingController c, String label, {bool autofocus = false}) {
    return TextField(
      controller: c,
      autofocus: autofocus,
      obscureText: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(PinStore.maxLength)],
      decoration: InputDecoration(labelText: label, counterText: ''),
      onSubmitted: (_) => _submit(),
    );
  }
}
