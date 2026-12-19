import 'dart:async';
import 'dart:convert';

import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_melden.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/settings/settings_side_panel.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin_design/moonfin_design.dart' show ThemeRegistry;
import 'package:server_core/server_core.dart' show DeviceInfo, MediaServerClient;
import 'package:server_jellyfin/server_jellyfin.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const geraet = DeviceInfo(
    id: 'tv', name: 'Sofa', appName: 'aimflix for Android TV', appVersion: '1.4.0',
  );
  const titel = {'id': 'folge', 'name': 'Serie – S01E02 – Test', 'typ': 'Episode'};
  const agent = 'Android 14; Beispiel TV';
  late Map<String, dynamic> prefs;
  late List<RequestOptions> anfragen;
  late FocusNode hintergrund;
  late JellyfinMediaServerClient client;
  late bool lesefehler;
  late bool schreibfehler;
  Completer<void>? warten;

  setUp(() {
    setzeAimflixMeldenAgentFuerTest(() async => agent);
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
    SharedPreferences.setMockInitialValues({});
    hintergrund = FocusNode();
    anfragen = [];
    prefs = {};
    lesefehler = schreibfehler = false;
    warten = null;
    // Echter Jellyfin-Codec, aber alle Anfragen enden vor dem HTTP-Adapter.
    client = JellyfinMediaServerClient(
      baseUrl: 'https://kino.test',
      deviceInfo: geraet,
      interceptors: [
        InterceptorsWrapper(onRequest: (optionen, handler) async {
          anfragen.add(optionen);
          final post = optionen.method == 'POST';
          if (post) await warten?.future;
          if (post ? schreibfehler : lesefehler) {
            handler.reject(DioException(requestOptions: optionen));
            return;
          }
          if (post) {
            final json = optionen.data as Map<String, dynamic>;
            prefs = Map<String, dynamic>.from(json['CustomPrefs'] as Map);
          }
          handler.resolve(Response<dynamic>(
            requestOptions: optionen,
            statusCode: post ? 204 : 200,
            data: post ? null : <String, dynamic>{
              'Id': 'vom-server', 'SortBy': 'Name', 'SortOrder': 'Descending',
              'ViewType': 'liste', 'CustomPrefs': Map<String, dynamic>.unmodifiable(prefs),
            },
          ));
        }),
      ],
    )..userId = 'ich';
    final nutzer = UserRepository()..setCurrentUser(PrivateUser(
      id: 'ich', name: 'Testprofil', serverId: 'server',
      accessToken: 'testwert', lastUsed: DateTime.utc(2026),
    ));
    GetIt.instance
      ..registerSingleton<MediaServerClient>(client)
      ..registerSingleton<UserRepository>(nutzer, dispose: (repo) => repo.dispose());
  });

  tearDown(() async {
    setzeAimflixMeldenAgentFuerTest(null);
    hintergrund.dispose();
    client.dispose();
    await GetIt.instance.reset();
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    ThemeRegistry.removeStoreTheme('aimflix');
  });

  Future<void> zeigen(WidgetTester tester, {bool detail = false}) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/details?token=beispiel',
      routes: [
        GoRoute(path: '/details', builder: (context, state) => Scaffold(
          body: TextButton(
            focusNode: hintergrund,
            autofocus: true,
            onPressed: () => zeigeAimflixMeldenDialog(context, titel: detail ? titel : null),
            child: const Text('Öffnen'),
          ),
        )),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
  }

  Future<void> taste(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  FocusNode knopf(WidgetTester tester, String label) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, label)).focusNode!;

  Future<void> zuSenden(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await taste(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(knopf(tester, 'Senden').hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
  }

  for (final aktiv in [false, true]) {
    testWidgets('Über öffnet das Formular nur im aimflix-Theme (aktiv: $aktiv)', (tester) async {
      PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
      addTearDown(() => PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic));
      if (!aktiv) ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
      final store = PreferenceStore();
      await store.init();
      GetIt.instance
        ..registerSingleton<DeviceInfo>(geraet)
        ..registerSingleton<UserPreferences>(UserPreferences(store));
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 960);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('de'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: aboutSettingsScreenForTesting(),
      ));
      await tester.pumpAndSettle();
      final eintrag = find.text('Problem melden');
      expect(eintrag, aktiv ? findsOneWidget : findsNothing);
      if (aktiv) {
        await tester.tap(eintrag);
        await tester.pumpAndSettle();
        expect(find.text('Deine Meldungen'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets('geänderter Titel geht wie im Web ohne Id und Typ raus', (tester) async {
    await zeigen(tester, detail: true);
    await taste(tester, LogicalKeyboardKey.select);
    tester.widgetList<CustomTVTextField>(find.byType(CustomTVTextField)).first
        .controller.text = 'Anderer Film';
    await zuSenden(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    final wert = jsonDecode(prefs.values.single as String) as Map<String, dynamic>;
    expect(wert['titel'], {'id': '', 'name': 'Anderer Film', 'typ': ''});
  });

  testWidgets('Fokus, Fernbedienung, frisch zusammenführen, senden und Liste neu laden', (tester) async {
    prefs = {'fremd': 'unverändert', 'meldung.geloescht': null};
    await zeigen(tester, detail: true);
    expect(find.text('Problem melden'), findsOneWidget);
    expect(find.text('Noch keine Meldungen.'), findsOneWidget);
    final erster = knopf(tester, 'Abspielen startet nicht / bricht ab');
    expect(erster.hasPrimaryFocus, isTrue);
    hintergrund.requestFocus();
    await tester.pumpAndSettle();
    expect(erster.hasPrimaryFocus, isTrue);
    await taste(tester, LogicalKeyboardKey.arrowRight);
    expect(knopf(tester, 'Bild oder Ton').hasPrimaryFocus, isTrue);
    hintergrund.requestFocus();
    await tester.pumpAndSettle();
    expect(knopf(tester, 'Bild oder Ton').hasPrimaryFocus, isTrue);
    await taste(tester, LogicalKeyboardKey.select);
    final felder = tester.widgetList<CustomTVTextField>(find.byType(CustomTVTextField)).toList();
    expect(felder.first.controller.text, 'Serie – S01E02 – Test');
    felder.last.controller.text = 'Ton fehlt token=beispiel';
    await zuSenden(tester);

    // Ein Web-Update zwischen Öffnen und Senden darf nicht verloren gehen.
    prefs['meldung.web'] = jsonEncode({
      'kategorie': 'fehlt', 'zeit': DateTime.now().toUtc().toIso8601String(),
      'status': 'erledigt', 'antwort': 'Schon behoben',
    });
    prefs['meldung.alt'] = '{"status":"erledigt","zeit":"2001-01-01T00:00:00Z"}';
    warten = Completer<void>();
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Sende …'),
    ).onPressed, isNull);
    expect(anfragen.map((a) => a.method), ['GET', 'GET', 'POST']);
    warten!.complete();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(anfragen.map((a) => a.method), ['GET', 'GET', 'POST', 'GET']);
    for (final a in anfragen) {
      expect(a.path, '/DisplayPreferences/aimflix-melden');
      expect(a.queryParameters, {'client': 'aimflix'});
    }
    final post = anfragen[2].data as Map<String, dynamic>;
    expect(post['Id'], 'vom-server');
    expect(post['SortBy'], 'Name');
    expect(post['SortOrder'], 'Descending');
    expect(post['ViewType'], 'liste');
    expect(prefs['fremd'], 'unverändert');
    expect(prefs, containsPair('meldung.alt', null));
    expect(prefs['meldung.web'], contains('Schon behoben'));
    final key = prefs.keys.singleWhere((k) => RegExp(r'^meldung\.\d+-[a-z0-9]{4}$').hasMatch(k));
    final wert = jsonDecode(prefs[key] as String) as Map<String, dynamic>;
    expect(wert['kategorie'], 'bildton');
    expect(wert['titel'], titel);
    expect(wert['text'], 'Ton fehlt token=<entfernt>');
    expect(wert['seite'], '/details');
    expect(wert['geraet'], {'id': 'tv', 'name': 'Sofa', 'app': 'aimflix for Android TV 1.4.0'});
    expect(wert['version'], '1.4.0');
    expect(wert['design'], 'app');
    expect(wert['klasse'], 'android-tv');
    expect(wert['agent'], agent);
    expect(wert['konto'], {'id': 'ich', 'name': 'Testprofil'});
    expect(wert['fenster'], {'breite': 960, 'hoehe': 540});
    expect(wert['fehler'], isEmpty);
    expect(wert['status'], 'offen');
    expect(felder.last.controller.text, isEmpty);
    expect(find.text('Danke, xdaimboz schaut es sich an.'), findsOneWidget);
    expect(find.text('Antwort: Schon behoben'), findsOneWidget);
    expect(find.text('erledigt'), findsOneWidget);
    expect(find.text('offen'), findsOneWidget);
    expect(find.textContaining('Bild oder Ton · Serie – S01E02 – Test'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Problem melden'), findsNothing);
    expect(hintergrund.hasPrimaryFocus, isTrue);
  });

  testWidgets('hängende Systemauskunft kostet nur beim ersten Versand zwei Sekunden', (tester) async {
    final auskunft = Completer<String?>();
    var abrufe = 0;
    setzeAimflixMeldenAgentFuerTest(() {
      abrufe++;
      return auskunft.future;
    });
    await zeigen(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await zuSenden(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(abrufe, 1);
    await tester.pump(const Duration(milliseconds: 1999));
    expect(find.text('Sende …'), findsOneWidget);
    expect(anfragen.map((a) => a.method), ['GET']);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(anfragen.map((a) => a.method), ['GET', 'GET', 'POST', 'GET']);
    final wert = jsonDecode(prefs.values.single as String) as Map<String, dynamic>;
    expect(wert['agent'], geraet.name);
    expect(find.text('Danke, xdaimboz schaut es sich an.'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    await taste(tester, LogicalKeyboardKey.select);
    await zuSenden(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle(); // Nachladen der Liste abwarten, sonst bleibt ein Timer offen
    expect(abrufe, 1);
    expect(anfragen.where((a) => a.method == 'POST'), hasLength(2));
    expect(find.text('Danke, xdaimboz schaut es sich an.'), findsOneWidget);
  });

  testWidgets('OK öffnet erst am Feld die Tastatur, Eingabe ist begrenzt', (tester) async {
    await zeigen(tester);
    for (var i = 0; i < 3; i++) {
      await taste(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(tester.testTextInput.isVisible, isFalse);
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('x' * 201);
    await tester.pump();
    final felder = tester.widgetList<CustomTVTextField>(find.byType(CustomTVTextField)).toList();
    expect(felder.first.controller.text, hasLength(200));
    felder.last.controller.text = 'x' * 501;
    expect(felder.last.controller.text, hasLength(500));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('fehlende Kategorie und gesperrtes Konto schreiben nichts', (tester) async {
    await zeigen(tester);
    await zuSenden(tester);
    await taste(tester, LogicalKeyboardKey.select);
    expect(find.text('Bitte wähle zuerst aus, was los ist.'), findsOneWidget);
    expect(anfragen, hasLength(1));
    for (var i = 0; i < 20; i++) {
      prefs['meldung.$i'] = '{"status":"offen"}';
    }
    knopf(tester, 'Untertitel').requestFocus();
    await tasteNachFokus(tester);
    knopf(tester, 'Senden').requestFocus();
    await tasteNachFokus(tester);
    expect(find.text('Du hast schon viele offene Meldungen – xdaimboz meldet sich.'), findsOneWidget);
    expect(anfragen.map((a) => a.method), ['GET', 'GET']);
  });

  testWidgets('die zwanzigste offene Meldung verdrängt nur die erledigte', (tester) async {
    prefs = {
      for (var i = 0; i < 19; i++) 'meldung.$i': '{"status":"offen"}',
      'meldung.fertig': jsonEncode({
        'status': 'erledigt', 'erledigtAm': DateTime.now().toUtc().toIso8601String(),
      }),
    };
    await zeigen(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await zuSenden(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(prefs, containsPair('meldung.fertig', null));
    expect(prefs.values.whereType<String>(), hasLength(20));
    for (var i = 0; i < 19; i++) {
      expect(prefs['meldung.$i'], '{"status":"offen"}');
    }
    final neu = prefs.entries.singleWhere((e) => e.key.contains('-'));
    final meldung = jsonDecode(neu.value as String) as Map<String, dynamic>;
    expect(meldung['titel'], isNull);
    expect(meldung['text'], '');
    expect(meldung['status'], 'offen');
  });

  testWidgets('nach Abmeldung wird ein offenes Formular nicht mehr versendet', (tester) async {
    await zeigen(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await zuSenden(tester);
    GetIt.instance<UserRepository>().setCurrentUser(null);
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Konnte nicht gesendet werden – bitte später noch einmal.'), findsOneWidget);
    expect(anfragen.map((a) => a.method), ['GET']);
    expect(prefs, isEmpty);
  });

  testWidgets('Lesefehler verhindert Überschreiben, Schreibfehler behält Eingabe', (tester) async {
    lesefehler = true;
    await zeigen(tester);
    expect(find.text('Meldungen konnten nicht geladen werden.'), findsOneWidget);
    await taste(tester, LogicalKeyboardKey.select);
    final text = tester.widget<CustomTVTextField>(find.byType(CustomTVTextField).last).controller;
    text.text = 'Bitte prüfen';
    await zuSenden(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Konnte nicht gesendet werden – bitte später noch einmal.'), findsOneWidget);
    expect(anfragen.map((a) => a.method), ['GET', 'GET']);
    lesefehler = false;
    schreibfehler = true;
    knopf(tester, 'Senden').requestFocus();
    await tasteNachFokus(tester);
    expect(anfragen.last.method, 'POST');
    expect(text.text, 'Bitte prüfen');
    expect(find.text('Konnte nicht gesendet werden – bitte später noch einmal.'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  testWidgets('Gerätegrenze bleibt nach Schließen bestehen und stoppt vor dem Schreiben', (tester) async {
    final lokal = await SharedPreferences.getInstance();
    final ms = DateTime.now().millisecondsSinceEpoch;
    await lokal.setStringList('aimflix_melden_zeitstempel', List.filled(4, '$ms'));
    await zeigen(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await zuSenden(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(lokal.getStringList('aimflix_melden_zeitstempel'), hasLength(5));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    await taste(tester, LogicalKeyboardKey.select);
    await zuSenden(tester);
    await taste(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Bitte warte etwas, bevor du noch etwas meldest.'), findsOneWidget);
    expect(anfragen.where((a) => a.method == 'POST'), hasLength(1));
  });

  testWidgets('höchstens zehn eigene in Ortszeit, neueste zuerst, bis zum Ende scrollbar', (tester) async {
    for (var i = 1; i <= 12; i++) {
      prefs['meldung.$i'] = jsonEncode({
        'zeit': DateTime(2026, 12, i, 7, 5).toUtc().toIso8601String(),
        'kategorie': 'anzeige', 'text': 'Eintrag $i',
        'konto': {'id': i == 12 ? 'fremd' : 'ich'},
      });
    }
    await zeigen(tester);
    expect(find.text('Eintrag 12'), findsNothing);
    expect(find.text('Eintrag 1'), findsNothing);
    expect(find.text('offen'), findsNWidgets(10));
    expect(find.text('11.12.2026 07:05 · Anzeige oder Bedienung'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Eintrag 11')).dy,
        lessThan(tester.getTopLeft(find.text('Eintrag 2')).dy));
    await zuSenden(tester);
    for (var i = 0; i < 12; i++) {
      await taste(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(tester.getBottomLeft(find.text('Eintrag 2')).dy, lessThan(540));
    for (var i = 0; i < 12 && !knopf(tester, 'Senden').hasPrimaryFocus; i++) {
      await taste(tester, LogicalKeyboardKey.arrowUp);
    }
    expect(knopf(tester, 'Senden').hasPrimaryFocus, isTrue);
    await taste(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Problem melden'), findsNothing);
  });
}

Future<void> tasteNachFokus(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pumpAndSettle();
}
