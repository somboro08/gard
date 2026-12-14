# Signer l'application (APK)

Une application Android n'est mise à jour par-dessus l'ancienne version que si les deux APK sont **signés avec la même clé**.
Sans clé à vous, le CI signe avec une clé de test qui change : chaque nouvelle version devrait alors être
désinstallée puis réinstallée (et les données locales sans compte seraient perdues). À faire **une seule fois, avant la diffusion**.

## 1. Créer la clé (sur votre ordinateur, une seule fois)

Java est nécessaire (`keytool` est inclus avec le JDK) :

```bash
keytool -genkeypair -v -keystore garde.jks -alias garde \
  -keyalg RSA -keysize 2048 -validity 10000
```

Choisissez un mot de passe solide (identique pour le magasin et la clé, plus simple) et notez-le.

> ⚠ **Sauvegardez `garde.jks` et le mot de passe** (gestionnaire de mots de passe + copie sur clé USB).
> Si vous les perdez, vous ne pourrez plus jamais publier de mise à jour de l'application existante.
> **Ne les mettez jamais dans Git.**

## 2. Donner la clé au CI (secrets GitHub)

Dépôt GitHub › *Settings* › *Secrets and variables* › *Actions* › *New repository secret* :

| Secret | Valeur |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | résultat de `base64 -w0 garde.jks` (sous macOS : `base64 -i garde.jks`) |
| `ANDROID_KEYSTORE_PASSWORD` | le mot de passe du magasin |
| `ANDROID_KEY_ALIAS` | `garde` |
| `ANDROID_KEY_PASSWORD` | le mot de passe de la clé |

Relancez le workflow « Builder l'APK » : l'APK produit est alors signé avec votre clé.

## 3. Vérifier

Téléchargez l'APK du workflow, puis (outils Android SDK) :

```bash
apksigner verify --print-certs garde-release.apk
```

Le certificat affiché ne doit **pas** être « Android Debug ».

## 4. Mises à jour ensuite

1. Augmentez la version dans `pubspec.yaml` (`version: 1.0.1+2`) **et** dans `lib/core/app_info.dart`.
2. Poussez : le CI produit l'APK signé.
3. Diffusez l'APK, puis dans la console `/admin` › *Réglages* : renseignez « Dernière version » et le lien de téléchargement
   (une invitation s'affiche dans l'appli). Pour **forcer** la mise à jour, renseignez « Version minimale ».
