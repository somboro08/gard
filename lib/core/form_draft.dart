import 'dart:async';
import 'dart:convert';

/// Brouillon d'un formulaire, enregistré automatiquement (après une courte pause de saisie)
/// dans les réglages locaux : si Android ferme l'appli, ou si l'utilisateur la quitte par
/// erreur, ce qui était saisi est retrouvé au retour. Périmé au bout de [maxAge].
class FormDraft {
  FormDraft({
    required this.key,
    required this.read,
    required this.write,
    this.maxAge = const Duration(hours: 24),
    this.delay = const Duration(milliseconds: 500),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final String key;
  final Future<String?> Function(String key) read;
  final Future<void> Function(String key, String value) write;
  final Duration maxAge;
  final Duration delay;
  final DateTime Function() _clock;

  Timer? _timer;
  Map<String, String>? _pending;
  bool _pendingEmpty = false;
  bool _closed = false;

  String get _key => 'draft:$key';

  /// Le brouillon enregistré, ou null s'il n'y en a pas (ou s'il est trop ancien).
  Future<Map<String, String>?> load() async {
    try {
      final raw = await read(_key);
      if (raw == null || raw.isEmpty) return null;
      final j = jsonDecode(raw);
      if (j is! Map || j['at'] is! int || j['v'] is! Map) return null;
      final age = _clock().difference(DateTime.fromMillisecondsSinceEpoch(j['at'] as int));
      if (age > maxAge || age.isNegative && age.inHours < -1) return null;
      return {for (final e in (j['v'] as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return null;
    }
  }

  /// À appeler à chaque modification. [empty] : plus rien de saisi → le brouillon est effacé.
  void save(Map<String, String> values, {required bool empty}) {
    if (_closed) return;
    _pending = values;
    _pendingEmpty = empty;
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(flush()));
  }

  /// Écrit tout de suite la dernière saisie en attente.
  Future<void> flush() async {
    _timer?.cancel();
    final v = _pending;
    final empty = _pendingEmpty;
    _pending = null;
    if (v == null) return;
    try {
      await write(
        _key,
        empty ? '' : jsonEncode({'at': _clock().millisecondsSinceEpoch, 'v': v}),
      );
    } catch (_) {}
  }

  /// Le formulaire a été validé : le brouillon n'a plus lieu d'être.
  Future<void> clear() async {
    _timer?.cancel();
    _pending = null;
    try {
      await write(_key, '');
    } catch (_) {}
  }

  /// Fermeture de l'écran : la saisie en attente est écrite, rien n'est perdu.
  void dispose() {
    if (_closed) return;
    unawaited(flush());
    _closed = true;
  }
}
