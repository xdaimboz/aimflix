import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_config.dart';
import 'package:moonfin/aimflix/aimflix_installer.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/aimflix/aimflix_update.dart';
import 'package:moonfin/aimflix/aimflix_update_dialog.dart';
import 'package:moonfin/data/services/app_update_service.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/widgets/overlay_sheet.dart';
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
  final Completer<AimflixInstallErgebnis> ergebnis = Completer<AimflixInstallErgebnis>();

  @override
  void abbrechen() => ergebnis.complete(AimflixInstallErgebnis.abgebrochen);
  @override
  Future<AimflixInstallErgebnis> aktualisieren(
    DesktopUpdateInfo info, {void Function(double)? fortschritt, VoidCallback? installationBeginnt}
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
            {'name': name, 'browser_download_url': url ?? _info.downloadUri.toString(), 'digest': 'sha256:${'ab' * 32}'},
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
      expect(angebot?.digest, 'sha256:${'ab' * 32}');
      expect(angebot?.releaseNotesUrl, aimflixRepoUrl('/releases/latest'));
      expect(await dienst.checkForUpdateIfDue(), isNull);
      expect(store.getInt('app_update_last_check_ms'), greaterThan(0));
      expect(store.getString('app_update_last_notified_version'), isNull);
      await dienst.angebotVertagt(angebot!.version);
      await store.setInt('app_update_last_check_ms', 0);
      expect(await pruefen(), isNull);
    });
    test('gleiche Version', () async => expect(await pruefen(version: 'v1.0.0'), isNull));
    test('andere APK', () async => expect(await pruefen(name: 'foo.apk'), isNull));
    test('fremder Host', () async => expect(await pruefen(url: 'https://evil.example/aimflix.apk'), isNull));
    test('HTTP 403', () async => expect(await pruefen(status: 403), isNull));
    test('Socketfehler sperrt die nächste Prüfung nicht', () async {
      expect(await pruefen(offline: true), isNull);
      expect(store.getInt('app_update_last_check_ms'), isNull);
      expect((await pruefen())?.version, 'v1.1.0');
    });
  });

  test('aimflix ersetzt das Moonfin-Banner in der App', () {
    final code = File('lib/app.dart').readAsStringSync();
    expect(code, matches(RegExp(
      r'if \(kAimflix\)[\s\S]*?AimflixUpdateWaechter\([\s\S]*?else[\s\S]*?AppUpdateBanner\(',
    )));
  });

  testWidgets('Wächter wartet auf die sichtbare Startseite und Später schließt', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    GetIt.instance.registerSingleton<AppUpdateService>(AppUpdateService(store, UserPreferences(store)));
    addTearDown(() => GetIt.instance.reset());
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
    unawaited(OverlaySheetController.show<void>(tester.element(find.text('/player/test')),
        builder: (_) => const Text('Offenes Panel')));
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Offenes Panel'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.getString('app_update_last_notified_version'), isNull);
    OverlaySheetController.closeTopSheet();
    await tester.pumpAndSettle();
    expect(find.text('aimflix 1.1.0 ist da'), findsOneWidget);
    expect(store.getString('app_update_last_notified_version'), isNull);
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
    expect(store.getString('app_update_last_notified_version'), _info.version);
  });

  Future<void> dialogOeffnen(WidgetTester tester, _Installer installer) async {
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => TextButton(
        onPressed: () => zeigeAimflixUpdateDialog(context, _info, installer: installer),
        child: const Text('Öffnen'),
      ),
    )));
    await tester.tap(find.text('Öffnen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('Spät fokussierte Startseite nimmt dem offenen Dialog den Fokus nicht', (tester) async {
    final dahinter = FocusNode();
    addTearDown(dahinter.dispose);
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => Column(children: [
        Focus(focusNode: dahinter, child: const SizedBox(width: 10, height: 10)),
        TextButton(
          onPressed: () => zeigeAimflixUpdateDialog(context, _info, installer: _Installer()),
          child: const Text('Öffnen'),
        ),
      ]),
    )));
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    // Reihen oder Banner der Startseite kommen erst nach dem Dialog an.
    dahinter.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(dahinter.hasFocus, isFalse);
    expect(Focus.of(tester.element(find.text('Jetzt aktualisieren'))).hasFocus, isTrue);
  });

  testWidgets('Auch nach einem Fehlversuch holt der Dialog den Fokus zurück', (tester) async {
    final dahinter = FocusNode();
    addTearDown(dahinter.dispose);
    final installer = _Installer();
    await tester.pumpWidget(MaterialApp(home: Builder(
      builder: (context) => Column(children: [
        Focus(focusNode: dahinter, child: const SizedBox(width: 10, height: 10)),
        TextButton(
          onPressed: () => zeigeAimflixUpdateDialog(context, _info, installer: installer),
          child: const Text('Öffnen'),
        ),
      ]),
    )));
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jetzt aktualisieren'));
    await tester.pumpAndSettle();
    installer.ergebnis.complete(AimflixInstallErgebnis.berechtigungFehlt);
    await tester.pumpAndSettle();
    dahinter.requestFocus();
    await tester.pumpAndSettle();
    expect(dahinter.hasFocus, isFalse);
    expect(Focus.of(tester.element(find.text('Jetzt aktualisieren'))).hasFocus, isTrue);
  });

  testWidgets('Nach einem Fehlversuch bleibt die Version offen und wird wieder angeboten', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    GetIt.instance.registerSingleton<AppUpdateService>(AppUpdateService(store, UserPreferences(store)));
    addTearDown(() => GetIt.instance.reset());
    final installer = _Installer();
    await dialogOeffnen(tester, installer);
    await tester.tap(find.text('Jetzt aktualisieren'));
    await tester.pumpAndSettle();
    installer.ergebnis.complete(AimflixInstallErgebnis.downloadFehler);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Später'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.getString('app_update_last_notified_version'), isNull);
  });

  testWidgets('Später behält den Fokus nach der Öffnungsverzögerung', (tester) async {
    await dialogOeffnen(tester, _Installer());
    final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
    expect(dialog.backgroundColor, aimflixThemeSpec.colors.background);
    final knopf = tester.widget<FilledButton>(
      find.ancestor(of: find.text('Jetzt aktualisieren'), matching: find.byType(FilledButton)),
    );
    expect(knopf.style!.side!.resolve({WidgetState.focused}), aimflixThemeSpec.borders.focusBorder);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(Focus.of(tester.element(find.text('Später'))).hasFocus, isTrue);
    await tester.pump(const Duration(milliseconds: 250));
    expect(Focus.of(tester.element(find.text('Später'))).hasFocus, isTrue);
  });

  testWidgets('Fernbedienung bricht den Download ab und schließt den Dialog', (tester) async {
    await dialogOeffnen(tester, _Installer());
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Lade Update …'), findsOneWidget);
    expect(Focus.of(tester.element(find.text('Abbrechen'))).hasFocus, isTrue);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.5);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final (ergebnis, text) in [
    (AimflixInstallErgebnis.berechtigungFehlt, 'Unbekannte Apps installieren'),
    (AimflixInstallErgebnis.downloadFehler, 'Download fehlgeschlagen'),
    (AimflixInstallErgebnis.installationFehler, 'Android hat das Update nicht installiert.'),
    (AimflixInstallErgebnis.abgebrochen, 'Update abgebrochen.'),
    (AimflixInstallErgebnis.unklar, 'Keine Rückmeldung von Android. Startet das Update nicht, bitte noch einmal versuchen.'),
  ]) {
    testWidgets('Nach $ergebnis hat Jetzt aktualisieren den Fokus', (tester) async {
      final installer = _Installer();
      await dialogOeffnen(tester, installer);
      await tester.tap(find.text('Jetzt aktualisieren'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      installer.ergebnis.complete(ergebnis);
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
      expect(Focus.of(tester.element(find.text('Jetzt aktualisieren'))).hasFocus, isTrue);
    });
  }

  testWidgets('Wächter ohne Update-Dienst braucht keinen Router', (tester) async {
    await tester.pumpWidget(const AimflixUpdateWaechter());
    expect(tester.takeException(), isNull);
  });
}
