import 'dart:async';

import 'package:flutter/material.dart';

import '../core/error_reporter.dart';
import '../core/format.dart';
import '../core/plates.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/sync_store.dart';
import '../net/api_config.dart';
import '../notifications/notification_service.dart';
import '../notifications/push_service.dart';
import '../notifications/reminders.dart';
import '../security/pickup_crypto.dart';
import '../security/pin_store.dart';
import '../remote/error_uploader.dart';
import '../remote/remote_config_service.dart';
import '../sync/audit_service.dart';
import '../sync/client_service.dart';
import '../sync/session.dart';
import '../sync/sync_service.dart';
import '../sync/team_service.dart';
import 'query_cache.dart';

/// État global : centres, centre courant, thème. Toute modification de données
/// incrémente [revision] pour que les écrans rechargent leurs listes.
class AppController extends ChangeNotifier {
  AppController(this._repo, {QueryCache? cache}) : cache = cache ?? QueryCache();

  final ParkingRepository _repo;

  /// Cache des listes affichées (invalidé à chaque modification locale ou synchro).
  final QueryCache cache;

  /// Branchés par main.dart (absents en mode « tout local » / dans les tests).
  SyncService? sync;
  SyncStore? syncStore;
  SessionController? session;
  TeamService? team;

  /// Clés des tickets sécurisés quand ce téléphone est celui du client.
  ClientVault? vault;
  ApiConfig? apiConfig;

  /// Vérification de présence du propriétaire du téléphone (empreinte, verrouillage ou code).
  UserPresence? presence;

  /// Opérations du téléphone d'un client (contrôle de la clé, abonnement aux alertes).
  ClientService? client;

  /// Journal d'activité et contrôle des clés (propriétaire).
  AuditService? audit;

  /// Notifications : locales (confirmations, rappels) et à distance (autres téléphones).
  NotificationService? notifications;
  PushService? push;

  /// Annonces, maintenance et mise à jour obligatoire publiées par le serveur.
  RemoteConfigService? remote;

  /// Envoi des erreurs inattendues au serveur (diagnostic à distance).
  ErrorUploader? errorUploader;

  /// Rôle de l'utilisateur dans chaque centre synchronisé (« owner » / « agent »).
  Map<String, String> _roles = const {};

  List<ParkingCenter> _centers = const [];
  String? _currentId;
  ThemeMode _themeMode = ThemeMode.system;
  int _revision = 0;
  bool _notify = true;
  bool _devMode = false;
  bool _welcomeSkipped = false;
  bool _remindersBusy = false;
  bool _remindersDirty = false;

  /// Notifications de cet appareil (confirmations et rappels) activées ?
  bool get notificationsEnabled => _notify;

  /// Faut-il proposer « Créer un compte / Se connecter » à l'ouverture ? Seulement si la connexion
  /// à un compte existe dans cette version, que personne n'est connecté et qu'on n'a pas choisi
  /// de continuer sans compte.
  bool get shouldShowWelcome =>
      (apiConfig?.url ?? '').isNotEmpty && !(session?.signedIn ?? false) && !_welcomeSkipped;

  Future<void> setWelcomeSkipped(bool v) async {
    _welcomeSkipped = v;
    await _repo.setSetting('welcome_skipped', v ? '1' : '0');
    notifyListeners();
  }

  /// Réglages avancés (adresse du serveur, journal technique), masqués par défaut.
  bool get devMode => _devMode;

  List<ParkingCenter> get centers => _centers;
  ThemeMode get themeMode => _themeMode;
  int get revision => _revision;

  ParkingCenter? get current {
    for (final c in _centers) {
      if (c.id == _currentId) return c;
    }
    return _centers.isEmpty ? null : _centers.first;
  }

  ParkingCenter? centerById(String id) {
    for (final c in _centers) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Un agent (non propriétaire) ne peut pas supprimer de véhicule ni modifier un centre synchronisé.
  /// En mode local ou sans information de rôle : tout est permis.
  bool canManage(String centerId) {
    final r = _roles[centerId];
    return r == null || r == 'owner';
  }

  /// Rôle dans ce centre (« owner » / « agent »), null si le centre n'est pas synchronisé.
  String? roleOf(String centerId) => _roles[centerId];

  Future<void> _loadRoles() async {
    final store = syncStore;
    if (store == null) return;
    final map = <String, String>{};
    for (final c in _centers) {
      final r = await store.syncValue('role:${c.id}');
      if (r != null) map[c.id] = r;
    }
    _roles = map;
  }

  Future<String?> getSetting(String key) => _repo.getSetting(key);

  Future<void> saveSetting(String key, String value) => _repo.setSetting(key, value);

  Future<void> init() async {
    await _repo.init();
    _centers = await _repo.centers();
    _currentId = await _repo.getSetting('current_center');
    final theme = await _repo.getSetting('theme_mode');
    _themeMode = switch (theme) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    _notify = (await _repo.getSetting('notifications')) != '0';
    _devMode = (await _repo.getSetting('dev_mode')) == '1';
    _welcomeSkipped = (await _repo.getSetting('welcome_skipped')) == '1';
  }

  Future<void> setNotificationsEnabled(bool on) async {
    _notify = on;
    await _repo.setSetting('notifications', on ? '1' : '0');
    if (on) await notifications?.requestPermission();
    unawaited(refreshReminders());
    notifyListeners();
  }

  Future<void> setDevMode(bool on) async {
    _devMode = on;
    await _repo.setSetting('dev_mode', on ? '1' : '0');
    notifyListeners();
  }

  /// Programme (ou retire) les rappels « fin de garde proche » / « délai dépassé » de tous
  /// les véhicules en garde. Appelé après chaque changement ; les appels rapprochés sont regroupés.
  Future<void> refreshReminders() async {
    final n = notifications;
    if (n == null) return;
    if (_remindersBusy) {
      _remindersDirty = true;
      return;
    }
    _remindersBusy = true;
    try {
      do {
        _remindersDirty = false;
        if (!_notify) {
          await n.reconcile(const []);
          continue;
        }
        final all = <Vehicle>[];
        for (final c in _centers) {
          all.addAll(await _repo.activeVehicles(c.id));
        }
        await n.reconcile(planReminders(
          all,
          DateTime.now(),
          centerNames: {for (final c in _centers) c.id: c.name},
        ));
      } while (_remindersDirty);
    } catch (e, st) {
      ErrorReporter.report(e, st, where: 'rappels');
    } finally {
      _remindersBusy = false;
    }
  }

  /// Confirmation affichée sur ce téléphone (les autres membres sont prévenus par le serveur).
  void _announce(String title, String body, {String? vehicleId}) {
    if (!_notify) return;
    unawaited(notifications?.show(title: title, body: body, vehicleId: vehicleId) ?? Future<void>.value());
  }

  /// Après l'initialisation de la synchro : rôles par centre.
  Future<void> loadRoles() async {
    await _loadRoles();
    notifyListeners();
  }

  /// Invalide les listes touchées par une modification, puis demande une synchro.
  void _touch(String? centerId, {Iterable<String> vehicleIds = const []}) {
    final tags = <String>{
      if (centerId != null) ...[Tags.vehicles(centerId), Tags.payments(centerId)],
      for (final id in vehicleIds) Tags.vehicle(id),
    };
    cache.invalidate(tags);
    sync?.requestSync();
    unawaited(refreshReminders());
  }

  /// La synchro a modifié la base locale : on recharge les centres et on invalide ce qui a changé.
  Future<void> onSyncChange(SyncChange change) async {
    if (change.centers || change.centerIds.isNotEmpty) {
      _centers = await _repo.centers();
      if (_currentId != null && !_centers.any((c) => c.id == _currentId)) {
        _currentId = _centers.isEmpty ? null : _centers.first.id;
      }
      await _loadRoles();
    }
    final tags = <String>{
      for (final c in {...change.centerIds, ..._centers.map((c) => c.id)}) ...[
        Tags.vehicles(c),
        Tags.payments(c),
      ],
      for (final v in change.vehicleIds) Tags.vehicle(v),
    };
    cache.invalidate(tags);
    _bump();
    unawaited(refreshReminders());
  }

  /// Données locales effacées (déconnexion, changement de compte) : on repart de zéro.
  Future<void> onLocalDataReset() async {
    cache.clear();
    _centers = await _repo.centers();
    _currentId = null;
    _roles = const {};
    _bump();
    unawaited(refreshReminders());
  }

  void _bump() {
    _revision++;
    notifyListeners();
  }

  // ───────────── Réglages ─────────────

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await _repo.setSetting('theme_mode', switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    });
    notifyListeners();
  }

  // ───────────── Centres ─────────────

  Future<ParkingCenter> saveCenter({
    String? id,
    required String name,
    required String location,
    required int guardHours,
    Tariff tariff = const Tariff(),
  }) async {
    final c = await _repo.saveCenter(
      id: id,
      name: name.trim(),
      location: location.trim(),
      guardHours: guardHours,
      tariff: tariff,
    );
    _centers = await _repo.centers();
    if (id == null) {
      _currentId = c.id;
      await _repo.setSetting('current_center', c.id);
    }
    _touch(c.id);
    _bump();
    return c;
  }

  Future<void> removeCenter(String id) async {
    await _repo.deleteCenter(id);
    _touch(id);
    _centers = await _repo.centers();
    if (_currentId == id) {
      _currentId = _centers.isEmpty ? null : _centers.first.id;
      if (_currentId != null) await _repo.setSetting('current_center', _currentId!);
    }
    _bump();
  }

  Future<void> selectCenter(String id) async {
    if (_currentId == id) return;
    _currentId = id;
    await _repo.setSetting('current_center', id);
    _bump();
  }

  // ───────────── Véhicules ─────────────

  Future<Vehicle> registerVehicle({
    required String plate,
    required VehicleType type,
    required String ownerName,
    required String ownerPhone,
    required String note,
  }) async {
    final center = current;
    if (center == null) throw StateError('Aucun centre sélectionné.');
    final v = await _repo.addVehicle(
      centerId: center.id,
      plate: plate,
      type: type,
      ownerName: ownerName,
      ownerPhone: ownerPhone,
      note: note,
      guardHours: center.guardHours,
      price: center.tariff.forType(type),
    );
    _touch(center.id, vehicleIds: [v.id]);
    _bump();
    _announce(
      'Véhicule enregistré',
      '${vehicleLabel(v)} · ${center.name}. Délai de garde : ${Fmt.dateTime(v.dueAt)}.',
      vehicleId: v.id,
    );
    return v;
  }

  Future<void> updateVehicle(Vehicle v) async {
    var next = v;
    final center = centerById(v.centerId);
    // Tant que rien n'a été encaissé, le prix suit le type de véhicule corrigé.
    if (center != null && v.paidAmount == 0 && !v.isCollected) {
      next = v.copyWith(price: center.tariff.forType(v.type));
    }
    await _repo.updateVehicle(next);
    _touch(v.centerId, vehicleIds: [v.id]);
    _bump();
  }

  /// Encaisse [amount] (par défaut : tout le reste à payer) en espèces.
  Future<void> recordPayment(Vehicle v, {int? amount}) async {
    final due = amount ?? v.balance;
    if (due <= 0) return;
    await _repo.addPayment(
      vehicleId: v.id,
      centerId: v.centerId,
      amount: due,
      method: PaymentMethod.cash,
    );
    _touch(v.centerId, vehicleIds: [v.id]);
    _bump();
  }

  /// Paiements encaissés pendant la semaine commençant à [weekStart] (lundi).
  Future<List<Payment>> paymentsOfWeek(DateTime weekStart) {
    final center = current;
    if (center == null) return Future.value(const <Payment>[]);
    return _repo.paymentsBetween(center.id, weekStart, Fmt.addDays(weekStart, 7));
  }

  /// Montant restant à encaisser sur les véhicules encore en garde.
  Future<int> pendingAmount() {
    final center = current;
    if (center == null) return Future.value(0);
    return _repo.pendingAmount(center.id);
  }

  Future<void> collect(
    Vehicle v,
    PickupCheck check, {
    required bool ticketVerified,
    PickupMethod method = PickupMethod.manual,
    PickupProof? proof,
  }) async {
    await _repo.markCollected(
      v.id,
      at: DateTime.now(),
      check: check,
      ticketVerified: ticketVerified,
      method: method,
      proof: proof,
    );
    _touch(v.centerId, vehicleIds: [v.id]);
    _bump();
    final risky = v.isSecured && method == PickupMethod.manual;
    _announce(
      risky ? 'Remise sans la clé du client' : 'Véhicule remis',
      risky
          ? '${vehicleLabel(v)} a été remis sans la clé du téléphone du client. Le propriétaire du centre en est informé.'
          : '${vehicleLabel(v)} a été remis à son propriétaire.',
      vehicleId: v.id,
    );
  }

  /// Réinitialise la clé du téléphone d'un client (propriétaire du centre, avec Internet).
  /// Lève [ApiException] avec un message lisible en cas d'échec.
  Future<void> resetOwnerKey(Vehicle v, {required String reason}) async {
    final a = audit;
    if (a == null) throw StateError('Indisponible sur cet appareil.');
    await a.resetKey(v.id, reason: reason);
    await sync?.syncNow();
    cache.invalidate({Tags.vehicle(v.id), Tags.vehicles(v.centerId)});
    _bump();
  }

  /// Enregistre la clé du téléphone du client (preuve d'enrôlement déjà vérifiée par l'appelant).
  Future<void> enrollOwnerKey(
    Vehicle v, {
    required String key,
    required String nonce,
    required String sig,
  }) async {
    await _repo.setOwnerKey(v.id, key: key, nonce: nonce, sig: sig);
    _touch(v.centerId, vehicleIds: [v.id]);
    _bump();
  }

  Future<void> deleteVehicle(String id) async {
    final centerId = (await _repo.vehicleById(id))?.centerId;
    await _repo.deleteVehicle(id);
    _touch(centerId, vehicleIds: [id]);
    _bump();
  }

  Future<Vehicle?> vehicleById(String id) => _repo.vehicleById(id);

  Future<Vehicle?> vehicleByCode(String code) => _repo.vehicleByCode(code);

  /// Tous les véhicules déposés pendant la semaine commençant à [weekStart] (lundi).
  Future<List<Vehicle>> vehiclesOfWeek(DateTime weekStart) {
    final center = current;
    if (center == null) return Future.value(const <Vehicle>[]);
    return _repo.vehiclesBetween(center.id, weekStart, Fmt.addDays(weekStart, 7));
  }

  Future<List<Vehicle>> search(String query) {
    final center = current;
    if (center == null) return Future.value(const <Vehicle>[]);
    return _repo.search(center.id, query);
  }

  /// Plaque déjà en garde (comparaison stricte) — pour avertir d'un doublon.
  Future<List<Vehicle>> activeByPlateExact(String plate) {
    final center = current;
    if (center == null) return Future.value(const <Vehicle>[]);
    return _repo.activeByPlateKey(center.id, Plates.key(plate));
  }

  /// Retrouve les véhicules en garde dont la plaque ressemble à [plate] (tolère l'OCR).
  Future<List<Vehicle>> findActiveByPlate(String plate) async {
    final center = current;
    if (center == null) return const <Vehicle>[];
    final all = await _repo.activeVehicles(center.id);
    final hits = <(Vehicle, PlateMatch)>[];
    for (final v in all) {
      if (!v.hasPlate) continue;
      final m = Plates.compare(v.plate, plate);
      if (m != PlateMatch.different) hits.add((v, m));
    }
    hits.sort((a, b) => a.$2.index.compareTo(b.$2.index));
    return hits.map((e) => e.$1).toList();
  }
}

/// Accès à l'[AppController] depuis n'importe quel widget.
class AppScope extends InheritedNotifier<AppController> {
  const AppScope({super.key, required AppController controller, required super.child})
      : super(notifier: controller);

  /// Lecture + abonnement (le widget se reconstruit quand l'état change).
  static AppController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope introuvable dans l\'arbre.');
    return scope!.notifier!;
  }

  /// Lecture seule, sans abonnement (pour les callbacks).
  static AppController read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope introuvable dans l\'arbre.');
    return scope!.notifier!;
  }
}
