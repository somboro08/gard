# Déployer l'API Garde

L'API est un conteneur Node + une base PostgreSQL. Les tables se créent/mettent à jour toutes seules
au démarrage (migrations). Deux voies : **VPS avec Docker** (le plus simple à maîtriser) ou un
**hébergeur géré** (Render, Railway, Fly.io… qui fournit déjà HTTPS et PostgreSQL).

## Variables d'environnement

| Variable | Obligatoire | Rôle |
|---|---|---|
| `DATABASE_URL` | oui | `postgres://utilisateur:mot_de_passe@hôte:5432/base` |
| `JWT_SECRET` | oui en production | 32 caractères minimum : `openssl rand -base64 48`. **Le changer déconnecte tout le monde.** |
| `NODE_ENV` | oui | `production` |
| `PORT` | non | 3000 par défaut |
| `ACCESS_TTL_SECONDS` / `REFRESH_TTL_DAYS` | non | 900 s / 30 jours |
| `FIREBASE_SERVICE_ACCOUNT` | non | Notifications à distance : JSON du compte de service Firebase (ou ce JSON encodé en base64). Absent = notifications à distance désactivées. |
| `DISPLAY_TIMEZONE` | non | Fuseau des heures écrites dans les notifications (défaut `Africa/Porto-Novo`). |
| `DATABASE_SSL` | non | `true` pour une base hébergée jointe par son URL **externe** (chiffrée). |

## Voie 1 — VPS (Docker + HTTPS automatique)

1. Louez un petit VPS Linux (1 Go de RAM suffit pour commencer) et installez Docker.
2. Pointez un nom de domaine (ex. `api.votredomaine.com`) vers l'IP du VPS (enregistrement DNS **A**).
3. Sur le VPS :
   ```bash
   git clone https://github.com/somboro08/gard && cd gard/server
   export DOMAIN=api.votredomaine.com
   export JWT_SECRET=$(openssl rand -base64 48)
   export POSTGRES_PASSWORD=$(openssl rand -hex 24)
   docker compose -f docker-compose.prod.yml up -d --build
   ```
   **Notez `JWT_SECRET` et `POSTGRES_PASSWORD` dans un gestionnaire de mots de passe** (ou mettez-les
   dans un fichier `.env` à côté du compose, jamais dans Git), sinon le prochain redémarrage échouera.
4. Vérifiez : `curl https://api.votredomaine.com/health` doit répondre `{"status":"ok",…}`.
5. Pare-feu : n'ouvrez que 22 (SSH), 80 et 443.

Mise à jour : `git pull && docker compose -f docker-compose.prod.yml up -d --build`.

## Voie 2 — Render (recommandé pour démarrer)

Le fichier `render.yaml` à la racine décrit tout (service API + base PostgreSQL).

1. Render › **New › Blueprint** › choisissez le dépôt `somboro08/gard` › **Apply**.
   Render crée la base `garde-db`, le service `garde-api`, relie `DATABASE_URL` et **génère `JWT_SECRET`**.
2. Attendez le déploiement, puis ouvrez `https://garde-api-XXXX.onrender.com/health` : `{"status":"ok",…}`.
3. Notez cette adresse : c'est la valeur de **`API_URL`** pour l'application (section suivante).
4. (Notifications à distance) Renseignez `FIREBASE_SERVICE_ACCOUNT` dans Render › Environment (section Firebase).

**Offres gratuites — ce qu'il faut savoir**
- Le service gratuit **s'endort après ~15 min sans requête** et met ~30–60 s à se réveiller : la première
  synchronisation du matin sera lente (l'appli reste utilisable hors-ligne). Pendant son sommeil, les
  **rappels de retard envoyés aux clients ne partent pas** (les rappels des agents sont locaux et fonctionnent
  toujours). Solutions : un moniteur gratuit (UptimeRobot, cron-job.org) qui appelle `/health` toutes les
  5 min, ou l'offre payante la moins chère de Render (service toujours actif).
- La base PostgreSQL **gratuite de Render est supprimée après 30 jours** si elle n'est pas passée en offre
  payante : **ne l'utilisez que pour tester**, et passez en payant avant d'enregistrer de vrais véhicules.
- Autres hébergeurs (Railway, Fly.io…) : même principe, un service « Docker » sur le dossier `server/`.

## Notifications à distance (Firebase) — facultatif

Les **rappels locaux** (fin de garde proche, délai dépassé) et les confirmations (dépôt, remise) fonctionnent
sans rien configurer. Firebase ajoute les notifications **entre téléphones** : un agent est prévenu des dépôts et
remises des autres agents, le propriétaire des remises à risque, le client de la remise, de l'échéance proche et
du dépassement de délai de son véhicule.

1. [console.firebase.google.com](https://console.firebase.google.com) › créer un projet › **Ajouter une appli Android**,
   nom de package `bj.mrl.garde` (pas besoin de télécharger `google-services.json`).
2. **Paramètres du projet › Général › Vos applications** : relevez `Clé API`, `ID de l'application`,
   `ID du projet`, `ID de l'expéditeur`.
3. **Paramètres du projet › Comptes de service › Générer une nouvelle clé privée** : collez tout le contenu du
   fichier JSON dans la variable Render `FIREBASE_SERVICE_ACCOUNT` (ne le mettez jamais dans Git).
4. Ajoutez les 4 valeurs de l'étape 2 comme variables GitHub (section suivante).

## Brancher l'application (aucune modification de code)

L'adresse du serveur et la configuration Firebase sont des **variables d'environnement fixées à la compilation**.
Dans GitHub : **Settings › Secrets and variables › Actions › Variables › New repository variable** :

| Variable | Valeur |
|---|---|
| `API_URL` | `https://garde-api-XXXX.onrender.com` (l'adresse de votre API) |
| `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID` | valeurs de Firebase (facultatif) |

Puis **Actions › « CI — Builder l'APK » › Run workflow** : l'APK de l'artefact `garde-apk` pointe sur votre API.
**Changer de serveur plus tard = modifier `API_URL` et relancer le workflow**, sans toucher au code.

En local : copiez `env.example.json` en `env.json`, remplissez-le, puis
`flutter run --dart-define-from-file=env.json` (ou `flutter build apk --release --dart-define-from-file=env.json`).
Sans `API_URL`, l'application fonctionne entièrement en local (sans compte).

**Signature de l'APK (conseillé dès que vous distribuez l'appli)** : sans clé, chaque build est signé avec une clé de
test différente, et Android refuse alors d'installer une mise à jour par-dessus la précédente. Créez une clé une fois
(`keytool -genkeypair -v -keystore garde.jks -alias garde -keyalg RSA -keysize 2048 -validity 10000`), puis ajoutez les
**secrets** GitHub `ANDROID_KEYSTORE_BASE64` (`base64 -w0 garde.jks`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`. **Sauvegardez `garde.jks`** : le perdre empêche toute mise à jour.

## Test de bout en bout (à faire avant d'utiliser l'app)

```bash
cd server
node scripts/smoke.mjs https://api.votredomaine.com
```
Il crée des comptes jetables et un centre de test, puis vérifie : comptes, ajout d'un agent, dépôt
fait hors-ligne (code et heures conservés), paiement rejoué sans doublon, remise, flux de
synchronisation, rotation des jetons, abonnement aux notifications, journal d'activité réservé au
propriétaire et réinitialisation de clé. Toutes les lignes `✓` = le serveur est prêt. (Ces données de test
restent en base ; elles n'affectent pas les vrais centres.)

## Sauvegardes et surveillance

- Sauvegarde quotidienne (à mettre en `cron`) :
  `docker compose -f docker-compose.prod.yml exec -T db pg_dump -U garde garde | gzip > garde-$(date +%F).sql.gz`
  puis copiez le fichier **hors du serveur**. Testez une restauration au moins une fois.
- Surveillance gratuite de `/health` (UptimeRobot, Better Stack…) avec alerte SMS/e-mail.
- Journaux : `docker compose -f docker-compose.prod.yml logs -f api`.

## Sécurité — rappels

- Ne jamais exposer le port 3000 directement : le serveur fait confiance à l'en-tête du proxy pour
  l'adresse IP (limitation de débit), donc il doit rester derrière Caddy/l'hébergeur.
- HTTPS obligatoire : les jetons de connexion circulent dans les requêtes.
- Pas de fournisseur SMS branché : pas de récupération de mot de passe par SMS pour l'instant
  (à ajouter avec la remise sécurisée).
