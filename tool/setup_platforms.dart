// Configure les dossiers android/ et ios/ générés par `flutter create`
// (permissions caméra / notifications / empreinte, liens WhatsApp/appel, versions minimales,
// récepteurs de rappels, activité compatible empreinte, signature de la version publiée).
//
// Usage, depuis la racine du projet :
//   flutter create --platforms=android,ios --project-name garde --org bj.mrl .
//   dart run tool/setup_platforms.dart
//
// Le script est idempotent : on peut le relancer sans risque.
import 'dart:io';

void main() {
  _patchAndroidManifest();
  _patchAndroidGradle();
  _patchMainActivity();
  _installAndroidResources();
  _patchIosPlist();
  _patchIosPodfile();
  stdout.writeln('\nTerminé. Lancez maintenant : flutter pub get && flutter run');
}

/// Icône de l'appli + splash natif (remplace le logo Flutter par défaut).
/// Sources : tool/android_res (régénérables avec tool/gen_icons.py).
void _installAndroidResources() {
  final src = Directory('tool/android_res');
  const destRoot = 'android/app/src/main/res';
  if (!src.existsSync()) {
    stdout.writeln('• ignoré (introuvable) : tool/android_res');
    return;
  }
  if (!Directory(destRoot).existsSync()) {
    stdout.writeln('• ignoré (introuvable) : $destRoot');
    return;
  }
  var n = 0;
  for (final e in src.listSync(recursive: true)) {
    if (e is! File) continue;
    final rel = e.path.substring(src.path.length + 1);
    final out = File('$destRoot/$rel');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(e.readAsBytesSync());
    n++;
  }
  // Le modèle Flutter peut aussi fournir mipmap-*/ic_launcher.webp : il masquerait nos PNG.
  for (final f in Directory(destRoot).listSync(recursive: true)) {
    if (f is File && RegExp(r'ic_launcher(_round)?\.webp$').hasMatch(f.path)) f.deleteSync();
  }
  stdout.writeln('✓ icône et splash installés ($n fichiers) dans $destRoot');
}

String? _read(String path) {
  final f = File(path);
  if (!f.existsSync()) {
    stdout.writeln('• ignoré (introuvable) : $path');
    return null;
  }
  return f.readAsStringSync();
}

void _write(String path, String content) {
  File(path).writeAsStringSync(content);
  stdout.writeln('✓ mis à jour : $path');
}

void _patchAndroidManifest() {
  const path = 'android/app/src/main/AndroidManifest.xml';
  var s = _read(path);
  if (s == null) return;
  final before = s;

  if (!s.contains('android.permission.CAMERA')) {
    const perms = '''    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-feature android:name="android.hardware.camera" android:required="false"/>
    <uses-feature android:name="android.hardware.camera.autofocus" android:required="false"/>
''';
    s = s.replaceFirst(RegExp(r'[ \t]*<application'), '$perms    <application');
  }

  if (!s.contains('android:scheme="https"')) {
    const intents = '''        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.DIAL"/>
            <data android:scheme="tel"/>
        </intent>
''';
    if (s.contains('<queries>')) {
      s = s.replaceFirst('<queries>', '<queries>\n$intents');
    } else {
      s = s.replaceFirst('</manifest>', '    <queries>\n$intents    </queries>\n</manifest>');
    }
  }

  // Réseau : sans INTERNET, la version publiée ne peut joindre aucun serveur (seul le mode
  // débogage l'ajoute tout seul).
  if (!s.contains('android.permission.INTERNET')) {
    const net = '''    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
''';
    s = s.replaceFirst(RegExp(r'[ \t]*<application'), '$net    <application');
  }

  // Notifications (rappels programmés), empreinte du client.
  if (!s.contains('POST_NOTIFICATIONS')) {
    const perms = '''    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <uses-permission android:name="android.permission.USE_BIOMETRIC"/>
''';
    s = s.replaceFirst(RegExp(r'[ \t]*<application'), '$perms    <application');
  }
  if (!s.contains('ScheduledNotificationReceiver')) {
    const receivers = '''        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
        <meta-data android:name="com.google.firebase.messaging.default_notification_icon" android:resource="@drawable/ic_stat_garde"/>
        <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="garde_events"/>
''';
    s = s.replaceFirst('</application>', '$receivers    </application>');
  }

  s = s.replaceAll('android:label="garde"', 'android:label="Garde"');

  if (s != before) {
    _write(path, s);
  } else {
    stdout.writeln('• déjà configuré : $path');
  }
}

void _patchAndroidGradle() {
  for (final path in const ['android/app/build.gradle.kts', 'android/app/build.gradle']) {
    final s = _read(path);
    if (s == null) continue;
    final kts = path.endsWith('.kts');
    var out = s
        .replaceAll('minSdk = flutter.minSdkVersion', 'minSdk = 24')
        .replaceAll('minSdkVersion flutter.minSdkVersion', 'minSdkVersion 24');

    // Les notifications locales utilisent des API Java récentes : désucrage requis.
    if (!out.contains('coreLibraryDesugaring')) {
      out = out.replaceFirst(
        RegExp(r'compileOptions\s*\{'),
        kts
            ? 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true'
            : 'compileOptions {\n        coreLibraryDesugaringEnabled true',
      );
      out += kts
          ? '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")\n}\n'
          : "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.5'\n}\n";
    }

    // Signature de la version publiée : clé fournie par l'environnement (secrets du CI),
    // sinon clé de débogage (APK installable pour tester, mais non publiable sur un store).
    if (kts && !out.contains('ANDROID_KEYSTORE_PATH') && out.contains('buildTypes')) {
      const signing = '''signingConfigs {
        create("release") {
            val ks = System.getenv("ANDROID_KEYSTORE_PATH")
            if (ks != null) {
                storeFile = file(ks)
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("ANDROID_KEY_ALIAS")
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
            }
        }
    }
    buildTypes''';
      out = out.replaceFirst(RegExp(r'buildTypes'), signing);
      out = out.replaceAll(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = if (System.getenv("ANDROID_KEYSTORE_PATH") != null) signingConfigs.getByName("release") else signingConfigs.getByName("debug")',
      );
    }

    // Version publiée : pas de réduction de code (R8). Elle casse la lecture de texte (ML Kit) faute de
    // règles pour ses variantes de langues, et le gain de taille ne vaut pas ce risque.
    if (!out.contains('isMinifyEnabled') && !out.contains('minifyEnabled')) {
      out = out.replaceFirst(
        RegExp(r'release\s*\{'),
        kts
            ? 'release {\n            isMinifyEnabled = false\n            isShrinkResources = false'
            : 'release {\n            minifyEnabled false\n            shrinkResources false',
      );
    }

    if (out != s) {
      _write(path, out);
    } else {
      stdout.writeln('• déjà configuré (ou format inconnu) : $path');
    }
  }

  // L'analyse « lint » du plugin caméra plante (bug de l'outil, sans rapport avec Garde) et
  // fait échouer toute la compilation de la version publiée : on la désactive pour les plugins.
  for (final path in const ['android/build.gradle.kts', 'android/build.gradle']) {
    final s = _read(path);
    if (s == null || s.contains('lintVital')) continue;
    _write(
      path,
      s +
          (path.endsWith('.kts')
              ? '\nsubprojects {\n    tasks.configureEach {\n        if (name.startsWith("lintVital")) enabled = false\n    }\n}\n'
              : "\nsubprojects {\n    tasks.configureEach { t -> if (t.name.startsWith('lintVital')) t.enabled = false }\n}\n"),
    );
  }
}

/// MainActivity : FragmentActivity (exigé par l'empreinte, local_auth) + canal « garde/app »
/// pour mettre l'appli en arrière-plan au lieu de la fermer (Retour depuis l'écran principal).
void _patchMainActivity() {
  final root = Directory('android/app/src/main');
  if (!root.existsSync()) return;
  for (final f in root.listSync(recursive: true)) {
    if (f is! File || !RegExp(r'MainActivity\.(kt|java)$').hasMatch(f.path)) continue;
    final s = f.readAsStringSync();
    if (s.contains('garde/app')) {
      stdout.writeln('• déjà configuré : ${f.path}');
      continue;
    }
    if (f.path.endsWith('.java')) {
      // Modèle Java : seule la classe de base change (l'appli quittera alors normalement).
      if (!s.contains('FlutterFragmentActivity')) _write(f.path, s.replaceAll('FlutterActivity', 'FlutterFragmentActivity'));
      continue;
    }
    final pkg = RegExp(r'^\s*package\s+([\w.]+)', multiLine: true).firstMatch(s)?.group(1);
    if (pkg == null) {
      stdout.writeln('! format inattendu : ${f.path}');
      continue;
    }
    _write(f.path, '''package $pkg

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // « Retour » sur l'écran principal : on garde l'appli en mémoire (elle revient telle quelle).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "garde/app").setMethodCallHandler { call, result ->
            if (call.method == "moveToBackground") {
                result.success(moveTaskToBack(true))
            } else {
                result.notImplemented()
            }
        }
    }
}
''');
  }
}

void _patchIosPlist() {
  const path = 'ios/Runner/Info.plist';
  final s = _read(path);
  if (s == null) return;
  if (s.contains('NSCameraUsageDescription')) {
    stdout.writeln('• déjà configuré : $path');
    return;
  }
  const entry = '''	<key>NSCameraUsageDescription</key>
	<string>La caméra sert à scanner les plaques et les QR codes des tickets.</string>
''';
  final i = s.lastIndexOf('</dict>');
  if (i < 0) {
    stdout.writeln('! format inattendu : $path (ajoutez NSCameraUsageDescription à la main)');
    return;
  }
  _write(path, s.replaceRange(i, i, entry));
}

void _patchIosPodfile() {
  const path = 'ios/Podfile';
  final s = _read(path);
  if (s == null) return;
  final re = RegExp(r"^\s*#?\s*platform :ios, '[\d.]+'", multiLine: true);
  if (!re.hasMatch(s)) {
    stdout.writeln("! ligne « platform :ios » introuvable : $path (mettez '15.5' à la main)");
    return;
  }
  final out = s.replaceFirst(re, "platform :ios, '15.5'");
  if (out != s) {
    _write(path, out);
  } else {
    stdout.writeln('• déjà configuré : $path');
  }
}
