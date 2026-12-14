import 'package:flutter/material.dart';

import '../../core/app_exit.dart';
import 'feedback.dart';

/// Protège la sortie accidentelle de l'appli depuis un écran racine :
/// 1er « Retour » → message ; 2e « Retour » dans les 2 s → l'appli passe en arrière-plan
/// (elle n'est pas fermée : au retour, tout est comme avant).
/// [onBack] permet de traiter d'abord un cas particulier (ex. revenir au 1er onglet) ;
/// il rend true s'il a géré l'appui.
class ExitGuard extends StatefulWidget {
  const ExitGuard({super.key, required this.child, this.onBack});

  final Widget child;
  final bool Function()? onBack;

  @override
  State<ExitGuard> createState() => _ExitGuardState();
}

class _ExitGuardState extends State<ExitGuard> {
  DateTime? _lastBack;

  void _onPop(bool didPop, Object? result) {
    if (didPop) return;
    if ((widget.onBack?.call() ?? false) || BackHandlers.handle()) {
      _lastBack = null;
      return;
    }
    final now = DateTime.now();
    final last = _lastBack;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      _lastBack = null;
      AppExit.moveToBackground();
      return;
    }
    _lastBack = now;
    showToast(context, 'Appuyez encore sur Retour pour quitter.');
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(canPop: false, onPopInvokedWithResult: _onPop, child: widget.child);
  }
}

/// Gestionnaires de « Retour » propres à un écran de l'onglet principal (ex. fermer la recherche).
/// Consultés par [ExitGuard] avant de proposer de quitter ; le dernier enregistré passe en premier.
abstract final class BackHandlers {
  static final List<bool Function()> _handlers = [];

  static void add(bool Function() h) => _handlers.add(h);

  static void remove(bool Function() h) => _handlers.remove(h);

  static bool handle() {
    for (final h in _handlers.reversed.toList()) {
      if (h()) return true;
    }
    return false;
  }
}

/// Enregistre [handler] tant que l'écran est affiché (rend true s'il a géré l'appui sur Retour).
class BackScope extends StatefulWidget {
  const BackScope({super.key, required this.handler, required this.child});

  final bool Function() handler;
  final Widget child;

  @override
  State<BackScope> createState() => _BackScopeState();
}

class _BackScopeState extends State<BackScope> {
  bool _call() => widget.handler();

  @override
  void initState() {
    super.initState();
    BackHandlers.add(_call);
  }

  @override
  void dispose() {
    BackHandlers.remove(_call);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
