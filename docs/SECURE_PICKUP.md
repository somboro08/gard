# Remise sécurisée du véhicule

**Statut : implémentée (v1).** Un véhicule « sécurisé » ne peut être remis avec preuve que si le
téléphone du client signe un défi choisi par l'agent. Tout fonctionne **hors-ligne** (QR dans les
deux sens) et le serveur **revérifie la même preuve** à la synchronisation.

## Principe

1. **Enrôlement (au dépôt).** L'agent ouvre le ticket › « Sécuriser avec le téléphone du client » et
   montre un QR. Le client, dans l'app (Espace client › Scanner un QR du centre), scanne et valide.
   Son téléphone crée une paire de clés **Ed25519 propre à ce véhicule** (clé secrète dans le
   Keystore/Keychain, jamais envoyée) et affiche un QR de réponse : clé publique + signature de
   `GARDE-ENROLL-1|<vehicleId>|<nonce>`. L'agent scanne, vérifie, et enregistre la clé publique.
2. **Remise (à la sortie).** L'agent ouvre la fiche › « Téléphone du client › Vérifier » : QR de défi
   avec un nonce frais (valable 3 min). Le client scanne et valide ; son téléphone répond avec la
   signature de `GARDE-PICKUP-1|<vehicleId>|<nonce>`. L'agent vérifie avec la clé publique enrôlée.
   Le ticket n'est alors plus nécessaire (client sans ticket, mais avec son téléphone : OK).
3. **Serveur.** La remise part avec `pickupMethod: "key"` et la preuve (`nonce`, `sig`). Le serveur
   la revérifie contre la clé enrôlée (422 `invalid_proof` sinon) : un agent ne peut pas écrire
   « vérifié par clé » sans preuve valable. Journal d'audit : méthode de remise.

## Repli (client sans son téléphone)
L'agent peut confirmer quand même (avertissement explicite) : la remise est enregistrée en
**« contrôle manuel »**, visible sur la fiche (« Remis SANS la clé du client ») et dans l'audit.
Pas de SMS pour l'instant (aucun fournisseur branché).

## Menaces couvertes
- Ticket volé, photographié ou partagé par WhatsApp : inutile sans le téléphone enrôlé.
- Rejeu d'une réponse enregistrée : le nonce est frais à chaque défi et lié au véhicule.
- Preuve d'enrôlement réutilisée comme preuve de remise : messages préfixés différemment.
- Agent qui prétend avoir vérifié : le serveur revérifie la signature.
- Un téléphone par véhicule : aucune corrélation entre deux centres ou deux dépôts.

## Durcissement (v2)

| Limite de la v1 | Réponse |
|---|---|
| Téléphone déverrouillé = suffisant | Chaque action du client (sécuriser, prouver, oublier) exige **l'empreinte / le visage / le verrouillage d'écran** (`local_auth`). Un téléphone sans aucun verrouillage utilise un **code à 4–6 chiffres** propre à l'appli (condensé PBKDF2 salé dans le coffre ; 5 erreurs = blocage de 5 min). |
| Clé jamais remplaçable | Le **propriétaire du centre** peut **réinitialiser la clé** d'un véhicule (fiche › ⋮ › « Réinitialiser la clé du client ») : motif obligatoire, journalisé, l'ancien téléphone est prévenu puis détaché ; le véhicule peut être sécurisé à nouveau. Nécessite Internet. |
| Agent qui enrôle **sa propre clé** (collusion) | Trois garde-fous : (1) le téléphone du client **compare la clé enregistrée par le centre à la sienne** (Espace client : « Vérifié auprès du centre » / alerte rouge) ; (2) le client reçoit une **notification** à la remise et en cas de remise sans sa clé ; (3) le propriétaire voit **qui a enrôlé quoi** dans le journal. |
| Pas d'écran d'audit | **Journal d'activité** (Réglages › propriétaire) : remises, encaissements, suppressions, clés ; filtre « Remises sans clé » + compteur sur 30 jours ; le serveur marque `secured` à chaque remise. |

### Notifications liées à la sécurité
- Remise d'un véhicule sécurisé **sans** la clé du client : alerte au propriétaire et au téléphone du client.
- Clé réinitialisée : alerte au téléphone du client (ancien appareil).
- L'abonnement du téléphone du client aux alertes de **son** véhicule n'exige aucun compte : il est
  prouvé par une signature avec la clé enrôlée (`GARDE-PUSH-1|<vehicleId>|<jeton>`).

## Limites restantes (assumées)
- Un client qui **n'a jamais enrôlé** son téléphone (agent complice qui a enrôlé sa propre clé sans lui)
  ne peut pas le détecter lui-même : seuls le journal du propriétaire et la réinitialisation le couvrent.
  L'enrôlement doit toujours se faire devant le client.
- Téléphone du client perdu **et** propriétaire injoignable : remise manuelle, tracée et signalée.
- Les alertes à distance exigent que Firebase soit configuré ; sans lui, les contrôles restent actifs
  mais sans notification.
- Le verrouillage d'écran protège contre un tiers, pas contre un client contraint de l'utiliser.

## Fichiers
`lib/security/pickup_crypto.dart` (protocole, tests dans `test/pickup_crypto_test.dart`, vecteur
partagé avec Node), `server/src/pickup.ts`, `server/migrations/002_pickup_keys.sql`,
`lib/ui/pages/{exchange,client,audit}_page.dart`, `lib/security/{pin_store,local_auth_lock}.dart`,
`server/src/routes/{public,audit}.ts`, `server/migrations/003_push_and_audit.sql`.
