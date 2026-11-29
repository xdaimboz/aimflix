import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_config.dart';
import 'package:moonfin/aimflix/aimflix_installer.dart';
import 'package:moonfin/aimflix/aimflix_update.dart';
import 'package:moonfin/aimflix/aimflix_update_dialog.dart';
import 'package:moonfin/data/services/app_update_service.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/util/app_distribution.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'aimflix_installer_test.dart' show UpdateTestAntwort, UpdateTestClient;

final _info = DesktopUpdateInfo(
  version: 'v1.1.0',
  downloadUri: Uri.parse(aimflixRepoUrl('/releases/download/v1.1.0/aimflix.apk')),
  releaseNotesUrl: aimflixRepoUrl('/releases/latest'),
);

class _Installer extends Fake implements AimflixInstaller {
  final ergebnis = Completer<AimflixInstallErgebnis>();
  @override
  Future<AimflixInstallErgebnis> aktualisieren(
    DesktopUpdateInfo info, {void Function(double)? fortschritt}
  ) {
    fortschritt?.call(0.5);
    return ergebnis.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Hostfreigabe und Begrenzung auf den Pfad und Port der Test-Basis', () {
    const basis = 'http://127.0.0.1:8123/release';
    for (final url in [
      'https://github.com/asset',
      'https://objects.githubusercontent.com/asset',
      'https://release-assets.githubusercontent.com/asset',
      '$basis/aimflix.apk',
    ]) {
      expect(aimflixDownloadErlaubt(Uri.parse(url), testBasis: basis), isTrue, reason: url);
    }
    for (final url in [
      'http://github.com/asset',
      'https://github.com.evil.example/asset',
      'https://fakegithubusercontent.com/asset',
      '${basis}2/asset',
      '$basis/../private/asset',
      '$basis/%2F..%2Fprivate/asset',
      'http://127.0.0.1:8124/release/asset',
      'https://127.0.0.1:8123/release/asset',
    ]) {
      expect(aimflixDownloadErlaubt(Uri.parse(url), testBasis: basis), isFalse, reason: url);
    }
    expect(aimflixDownloadErlaubt(Uri.parse('$basis/aimflix.apk'), testBasis: ''), isFalse);
    expect(aimflixLatestReleaseUri(testBasis: basis), Uri.parse('$basis/latest.json'));
    expect(aimflixLatestReleaseUri(testBasis: ''), Uri.https('api.github.com', '/repos/$kAimflixRepo/releases/latest'));
  });

  group('GitHub-Release über AppUpdateService', () {
    late AppUpdateService dienst;
    late PreferenceStore store;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = PreferenceStore();
      await store.init();
      dienst = AppUpdateService(store, UserPreferences(store));
      PackageInfo.setMockInitialValues(
        appName: 'aimflix', packageName: 'de.xdaimboz.aimflix', version: '1.0.0',
        buildNumber: '10000', buildSignature: '',
      );
    });

    Future<DesktopUpdateInfo?> pruefen({
      String version = 'v1.1.0', String name = 'aimflix.apk',
      String? url, int status = 200, bool offline = false,
    }) async {
      final client = UpdateTestClient((_) {
        if (offline) throw const SocketException('offline');
        return UpdateTestAntwort(utf8.encode(jsonEncode({
          'tag_name': version,
          'assets': [
            {'name': 'foo.apk', 'browser_download_url': aimflixRepoUrl('/foo.apk')},
            {'name': name, 'browser_download_url': url ?? _info.downloadUri.toString()},
          ],
        })), statusCode: status);
      });
      final update = await HttpOverrides.runZoned(
        () async {
          if (AppDistribution.supportsInAppUpdates) return dienst.checkForUpdateIfDue();
          final result = await dienst.checkLatestRelease(suppressIfAlreadyNotified: true);
          return result.update;
        },
        createHttpClient: (_) => client,
      );
      expect(client.aufrufe, [aimflixLatestReleaseUri()]);
      return update;
    }

    test('nur die eigene APK wird angeboten, dieselbe Version nur einmal', () async {
      final angebot = await pruefen();
      expect(angebot?.version, 'v1.1.0');
      expect(angebot?.downloadUri, _info.downloadUri);
      expect(angebot?.releaseNotesUrl, aimflixRepoUrl('/releases/latest'));
      expect(await dienst.checkForUpdateIfDue(), isNull);
      await store.setInt('app_update_last_check_ms', 0);
      expect(await pruefen(), isNull);
    });
    test('gleiche Version', () async => expect(await pruefen(version: 'v1.0.0'), isNull));
    test('andere APK', () async => expect(await pruefen(name: 'foo.apk'), isNull));
    test('fremder Host', () async => expect(await pruefen(url: 'https://evil.example/aimflix.apk'), isNull));
    test('HTTP 403', () async => expect(await pruefen(status: 403), isNull));
    test('Socketfehler', () async => expect(await pruefen(offline: true), isNull));
  });

  test('aimflix ersetzt das Moonfin-Banner in der App', () {
    final code = File('lib/app.dart').readAsStringSync();
    expect(code, matches(RegExp(
      r'if \(aimflixThemeAktiv\)[\s\S]*?AimflixUpdateWaechter\([\s\S]*?else[\s\S]*?AppUpdateBanner\(',
    )));
  });

  testWidgets('Wächter wartet auf die sichtbare Startseite und Später schließt', (tester) async {
    final angebot = Completer<DesktopUpdateInfo?>();
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        for (final path in ['/home', '/player/test'])
          GoRoute(path: path, builder: (_, _) => Scaffold(body: Text(path))),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      builder: (_, child) => Stack(children: [
        child!,
        AimflixUpdateWaechter(router: router, checkForUpdate: () => angebot.future),
      ]),
    ));
    await tester.pumpAndSettle();
    unawaited(router.push<void>('/player/test'));
    await tester.pumpAndSettle();
    angebot.complete(_info);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('aimflix 1.1.0 ist da'), findsOneWidget);
    expect(Focus.of(tester.element(find.text('Jetzt aktualisieren'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(Focus.of(tester.element(find.text('Später'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(Focus.of(tester.element(find.text('Jetzt aktualisieren'))).hasFocus, isTrue);
    await tester.tap(find.text('Später'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Dialog zeigt Fortschritt und lässt die Berechtigung erneut prüfen', (tester) async {
    final installer = _Installer();
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => TextButton(
        onPressed: () => zeigeAimflixUpdateDialog(context, _info, installer: installer),
        child: const Text('Öffnen'),
      ),
    )));
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jetzt aktualisieren'));
    await tester.pump();
    expect(find.text('Lade Update …'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.5);
    installer.ergebnis.complete(AimflixInstallErgebnis.berechtigungFehlt);
    await tester.pumpAndSettle();
    expect(find.text('Bitte erlaube aimflix in den Einstellungen ‚Unbekannte Apps installieren‘ und drücke dann erneut auf Jetzt aktualisieren.'), findsOneWidget);
    expect(find.text('Jetzt aktualisieren'), findsOneWidget);
    expect(find.text('Später'), findsOneWidget);
  });
}
