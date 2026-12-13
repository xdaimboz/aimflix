import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin/aimflix/aimflix_neu.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/aimflix/aimflix_update_dialog.dart';
import 'package:moonfin/data/services/app_update_service.dart';
import 'package:moonfin_design/moonfin_design.dart' show ThemeRegistry;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const punkte = ['Der erste Punkt.', 'Der zweite Punkt.'];
  const neu = {'1.2.0': punkte};
  const merker = 'aimflix_neu_gesehen';
  final installiert = DateTime(2026, 12, 1);
  PackageInfo info({DateTime? install, DateTime? update, String version = '1.2.0'}) =>
      PackageInfo(appName: 'aimflix', packageName: 'aimflix', version: version,
        buildNumber: '1', installTime: install, updateTime: update);
  Future<List<String>?> faellig(PackageInfo i) async =>
      aimflixNeuFaellig(prefs: await SharedPreferences.getInstance(), info: i, neu: neu);
  Future<String?> gesehen() async => (await SharedPreferences.getInstance()).getString(merker);

  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Neuinstallation zeigt nichts und merkt sich die Version', () async {
    expect(await faellig(info(install: installiert, update: installiert.add(const Duration(seconds: 60)))), isNull);
    expect(await gesehen(), '1.2.0');
  });
  test('Update von 1.1 ohne Merker zeigt die Punkte', () async {
    expect(await faellig(info(install: installiert, update: DateTime(2026, 12, 9))), punkte);
    expect(await gesehen(), isNull);
  });
  test('nach aimflixNeuGesehen zeigt der nächste Start nichts mehr', () async {
    await aimflixNeuGesehen(await SharedPreferences.getInstance(), '1.2.0');
    expect(await faellig(info()), isNull);
  });
  test('Version ohne Eintrag in neu.json zeigt nichts', () async {
    expect(await faellig(info(version: '1.2.1')), isNull);
    expect(await gesehen(), '1.2.1');
  });
  test('fehlende installTime oder updateTime gilt als Update', () async {
    for (final i in [info(install: installiert), info(update: installiert), info()]) {
      expect(await faellig(i), punkte);
    }
  });

  for (final zurueck in [false, true]) {
    final name = zurueck ? 'Zurück schließt und merkt' : "Fenster zeigt Titel und Punkte, Los geht's schließt und merkt";
    testWidgets(name, (tester) async {
      final prefs = await SharedPreferences.getInstance();
      ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
      ThemeRegistry.setActiveById('aimflix');
      addTearDown(() {
        ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
        ThemeRegistry.removeStoreTheme('aimflix');
      });
      final hintergrund = FocusNode();
      addTearDown(hintergrund.dispose);
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
        body: TextButton(focusNode: hintergrund,
          onPressed: () => zeigeAimflixNeuDialog(context, prefs, '1.2.0', punkte),
          child: const Text('Öffnen')),
      ))));
      await tester.tap(find.text('Öffnen'));
      await tester.pumpAndSettle();
      expect(find.text('Neu in aimflix 1.2'), findsOneWidget);
      for (final punkt in punkte) {
        expect(find.textContaining(punkt), findsOneWidget);
      }
      final los = tester.widget<FilledButton>(find.widgetWithText(FilledButton, "Los geht's")).focusNode!;
      expect(los.hasPrimaryFocus, isTrue);
      hintergrund.requestFocus();
      await tester.pumpAndSettle();
      expect(los.hasPrimaryFocus, isTrue);
      expect(prefs.getString(merker), isNull);
      if (zurueck) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
      }
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(prefs.getString(merker), '1.2.0');
    });
  }

  group('Wächter auf der Startseite', () {
    late Map<String, List<String>> versionshinweise;
    setUpAll(() async {
      versionshinweise = await aimflixNeuLaden();
      expect(versionshinweise['1.2.0'], isNotEmpty);
      expect(versionshinweise['1.2.2'], hasLength(4)); // 1.1 springt direkt auf 1.2.2
      expect(versionshinweise['1.3.0'], hasLength(7));
    });
    for (final angebot in [false, true]) {
      testWidgets(angebot ? 'Update-Dialog hat Vorrang' : 'Neuigkeiten warten im Player auf Home', (tester) async {
        ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
        ThemeRegistry.setActiveById('aimflix');
        addTearDown(() {
          ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
          ThemeRegistry.removeStoreTheme('aimflix');
        });
        PackageInfo.setMockInitialValues(appName: 'aimflix', packageName: 'aimflix',
          version: '1.2.0', buildNumber: '1', buildSignature: '');
        final router = GoRouter(initialLocation: '/player', routes: [
          for (final pfad in ['/player', '/home'])
            GoRoute(path: pfad, builder: (_, _) => Scaffold(body: Text(pfad))),
        ]);
        addTearDown(router.dispose);
        var abrufe = 0;
        await tester.pumpWidget(MaterialApp.router(routerConfig: router,
          builder: (_, child) => Stack(children: [
            child!,
            AimflixUpdateWaechter(
              router: router,
              checkForUpdate: () async => angebot
                  ? DesktopUpdateInfo(version: '1.3.0', downloadUri: Uri.parse('/apk'), releaseNotesUrl: '')
                  : null,
              ladeNeu: () async {
                abrufe++;
                return versionshinweise;
              },
            ),
          ]),
        ));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(abrufe, angebot ? 0 : 1);
        expect(await gesehen(), isNull);
        router.go('/home');
        await tester.pumpAndSettle();
        expect(find.text(angebot ? 'aimflix 1.3.0 ist da' : 'Neu in aimflix 1.2'), findsOneWidget);
        await tester.tap(find.text(angebot ? 'Später' : "Los geht's"));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(await gesehen(), angebot ? isNull : '1.2.0');
      });
    }
  });
}
