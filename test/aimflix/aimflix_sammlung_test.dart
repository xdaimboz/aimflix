import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart' show Mock, any, when;
import 'package:moonfin/aimflix/aimflix_reihen.dart';
import 'package:moonfin/aimflix/aimflix_sammlung_bild.dart';
import 'package:moonfin/aimflix/aimflix_sammlung_seite.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/services/background_service.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/viewmodels/item_detail_view_model.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/widgets/navigation_layout.dart';
import 'package:moonfin/ui/widgets/offline_aware_image.dart';
import 'package:moonfin/ui/widgets/top_toolbar.dart';
import 'package:moonfin_design/moonfin_design.dart' show ThemeRegistry;
import 'package:server_core/server_core.dart' show ImageApi, ItemsApi, MediaServerClient;

AggregatedItem _item(String id, String type, Map<String, dynamic> fields) =>
    AggregatedItem(id: id, serverId: 'server', rawData: {
      'Name': id, 'Type': type, ...fields,
    });

class _Bilder extends Fake implements ImageApi {
  int? backdropBreite;
  @override
  String getLogoImageUrl(String itemId, {int? maxWidth, String? tag}) =>
      File('assets/images/logo_and_text.png').absolute.path;

  @override
  String getBackdropImageUrl(String itemId, {int? maxWidth, int? index, String? tag}) {
    backdropBreite = maxWidth;
    return File(itemId == 'eins' || itemId == 'Marke'
          ? 'assets/images/splash.png'
          : 'assets/images/logo_and_text.png').absolute.path;
  }
}

class _Modell extends Fake implements ItemDetailViewModel {
  _Modell(this.item, this.collectionItems, {this.actionsSettled = true});
  @override
  final bool actionsSettled;
  @override
  final AggregatedItem item;
  @override
  List<AggregatedItem> collectionItems;
  @override
  final _Bilder imageApi = _Bilder();
  int nachgeladen = 0;
  @override
  Future<void> loadMoreCollectionItems() async { nachgeladen++; }
}

class _ClientFactory extends Mock implements MediaServerClientFactory {}
class _Client extends Mock implements MediaServerClient {}
class _Items extends Mock implements ItemsApi {}

_Items _registriereApi() {
  final factory = _ClientFactory();
  final client = _Client();
  final api = _Items();
  when(() => factory.clientForServerOrActive('server')).thenReturn(client);
  when(() => client.itemsApi).thenReturn(api);
  GetIt.instance.registerSingleton<MediaServerClientFactory>(factory);
  addTearDown(() => GetIt.instance.unregister<MediaServerClientFactory>());
  return api;
}

class _Hintergrund extends Fake implements BackgroundService {
  @override
  List<String> backdropUrlsFor(AggregatedItem item) => item.backdropImageTags;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await AimflixReihenKonfig.ausSpeicher();
  });
  setUp(() {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
  });
  tearDown(() {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    ThemeRegistry.removeStoreTheme('aimflix');
  });

  Future<void> zeigen(WidgetTester tester, _Modell modell, {bool wartet = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => Scaffold(
        body: AimflixSammlungSeite(viewModel: modell),
      )),
      GoRoute(path: Destinations.itemDetail, builder: (_, state) =>
          Scaffold(body: Text(state.uri.path))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    ));
    if (wartet) {
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }
  }

  testWidgets('Die leere Sammlung gibt den Fokus an die Leiste', (tester) async {
    var aufrufe = 0;
    NavigationLayout.focusNavbarNotifier.value = () { aufrufe++; };
    addTearDown(() => NavigationLayout.focusNavbarNotifier.value = null);
    await zeigen(tester, _Modell(_item('Sammlung', 'BoxSet', {}), []));
    expect(find.text('Diese Sammlung ist leer.'), findsOneWidget);
    expect(aufrufe, 1);
  });

  testWidgets('Ein Plakat ohne Bild zeigt den Titel in der Bildfläche', (tester) async {
    await zeigen(tester, _Modell(_item('Sammlung', 'BoxSet', {}), [_item('Aufbruch', 'Movie', {})]));
    final plakat = find.descendant(of: find.byKey(const ValueKey('Aufbruch')),
        matching: find.byType(AspectRatio));
    expect(find.descendant(of: plakat, matching: find.text('Aufbruch')), findsOneWidget);
  });

  testWidgets('Beim Hochscrollen bleibt der Fokusrahmen unterhalb der Ausblendzone', (tester) async {
    final filme = [for (var i = 0; i < 32; i++) _item('$i', 'Movie', {'ProductionYear': 2000 + i})];
    await zeigen(tester, _Modell(_item('Sammlung', 'BoxSet', {}), filme));
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
    }
    final karte = find.byKey(const ValueKey('0'));
    final bild = find.descendant(of: karte, matching: find.byType(AspectRatio));
    expect(Focus.of(tester.element(bild)).hasPrimaryFocus, isTrue);
    expect(tester.getRect(karte).top,
        greaterThanOrEqualTo(TopToolbar.baseHeightFor(tester.element(karte)) + 48));
    expect(find.descendant(
      of: karte,
      matching: find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration == aimflixFokusrahmen),
    ), findsOneWidget);
  });

  testWidgets('Vor der ersten Sammlungsantwort bleiben Anzahl, Leerhinweis und Leistenfokus aus', (tester) async {
    var aufrufe = 0;
    NavigationLayout.focusNavbarNotifier.value = () { aufrufe++; };
    addTearDown(() => NavigationLayout.focusNavbarNotifier.value = null);
    await zeigen(tester, _Modell(_item('Sammlung', 'BoxSet', {}), [], actionsSettled: false),
        wartet: true);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('0 Filme'), findsNothing);
    expect(find.text('Diese Sammlung ist leer.'), findsNothing);
    expect(aufrufe, 0);
  });

  testWidgets('Marvel zeigt Logo, Filmzahl und Plakate in Handlungsreihenfolge', (tester) async {
    final box = _item('Marvel Cinematic Universe', 'BoxSet', {
      'ImageTags': {'Logo': 'logo'}, 'Overview': 'Eine Sammlung',
      'People': [{'Name': 'Regisseur', 'Type': 'Director'}],
    });
    final frueh = _item('Iron Man', 'Movie', {
      'ProductionYear': 2008, 'ProviderIds': {'Tmdb': '1726'},
    });
    final spaet = _item('Captain America', 'Movie', {
      'ProductionYear': 2011, 'ProviderIds': {'Tmdb': '1771'},
    });
    final modell = _Modell(box, [frueh, spaet]);
    await zeigen(tester, modell);
    expect(find.byWidgetPredicate((w) => w is OfflineAwareImage &&
        w.imageUrl == modell.imageApi.getLogoImageUrl(box.id)), findsOneWidget);
    expect(find.text(box.name), findsNothing);
    expect(find.text('2 Filme'), findsOneWidget);
    expect(find.text('Eine Sammlung'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(ValueKey(spaet.id))).dx,
        lessThan(tester.getTopLeft(find.byKey(ValueKey(frueh.id))).dx));
    expect(Focus.of(tester.element(find.text(spaet.name).first)).hasPrimaryFocus, isTrue);
    for (final label in ['Abspielen', 'Besetzung', 'Regisseur']) {
      expect(find.text(label), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Der Kopf erscheint vor der Sortierung, Anzahl und Raster danach', (tester) async {
    final antwort = Completer<Map<String, dynamic>>();
    final api = _registriereApi();
    when(() => api.getItems(
      ids: any<List<String>?>(named: 'ids'), fields: 'ProviderIds', enableUserData: false,
    )).thenAnswer((_) => antwort.future);

    final box = _item('Marvel Cinematic Universe', 'BoxSet', {});
    await zeigen(tester, _Modell(box, [_item('Film', 'Movie', {})]), wartet: true);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(box.name), findsOneWidget);
    expect(find.text('0 Filme'), findsNothing);
    expect(find.text('1 Film'), findsNothing);
    expect(find.byType(SliverGrid), findsNothing);

    antwort.complete({'Items': [{'Id': 'Film', 'ProviderIds': {'Tmdb': '1726'}}]});
    await tester.pumpAndSettle();
    expect(find.text('1 Film'), findsOneWidget);
    expect(find.byKey(const ValueKey('Film')), findsOneWidget);
  });

  testWidgets('120 fehlende IDs werden blockweise für die Timeline zusammengeführt', (tester) async {
    final api = _registriereApi();
    final bloecke = <List<String>>[];
    when(() => api.getItems(
      ids: any<List<String>?>(named: 'ids'), fields: 'ProviderIds', enableUserData: false,
    )).thenAnswer((aufruf) async {
      final ids = aufruf.namedArguments[#ids] as List<String>;
      bloecke.add(ids);
      return {'Items': [
        for (final id in ids)
          {'Id': id, 'ProviderIds': {'Tmdb': {'119': '1771', '60': '1726'}[id] ?? '0'}},
      ]};
    });
    final filme = [for (var i = 0; i < 120; i++) _item('$i', 'Movie', {})];
    await zeigen(tester, _Modell(_item('Marvel Cinematic Universe', 'BoxSet', {}), filme));
    expect(bloecke.map((b) => b.length), [50, 50, 20]);
    expect(bloecke.expand((b) => b), filme.map((f) => f.id));
    expect(find.text('120 Filme'), findsOneWidget);
    double links(String id) => tester.getTopLeft(find.byKey(ValueKey(id))).dx;
    expect(links('119'), lessThan(links('60')));
    expect(links('60'), lessThan(links('0')));
  });

  testWidgets('Bei 120 fehlenden IDs stoppt der erste Fehler die weiteren Blöcke', (tester) async {
    final api = _registriereApi();
    final abrufe = <List<String>>[];
    when(() => api.getItems(
      ids: any<List<String>?>(named: 'ids'), fields: 'ProviderIds', enableUserData: false,
    )).thenAnswer((aufruf) async {
      abrufe.add(aufruf.namedArguments[#ids] as List<String>);
      throw const SocketException('offline');
    });
    final filme = [for (var i = 0; i < 120; i++) _item('$i', 'Movie', {})];
    final ersterBlock = [for (var i = 0; i < 50; i++) '$i'];
    final modell = _Modell(_item('Marvel Cinematic Universe', 'BoxSet', {}), filme);
    await zeigen(tester, modell);
    expect(abrufe, [ersterBlock]);
    modell.collectionItems = [...filme, _item('neu', 'Movie', {})];
    tester.element(find.byType(AimflixSammlungSeite)).markNeedsBuild();
    await tester.pumpAndSettle();
    expect(find.text('121 Filme'), findsOneWidget);
    expect(abrufe, [ersterBlock, ['neu']]);
    await tester.pumpWidget(const SizedBox.shrink());
    await zeigen(tester, modell);
    expect(abrufe, [ersterBlock, ['neu'], ersterBlock]);
  });

  test('Sammlungsbild begrenzt die Suche und versucht einen Netzfehler erneut', () async {
    final api = _registriereApi();
    final limits = <int?>[];
    when(() => api.getItems(parentId: 'Box', limit: any(named: 'limit'), fields: '',
      enableImageTypes: 'Backdrop', imageTypeLimit: 1,
      enableTotalRecordCount: false, enableUserData: false,
    )).thenAnswer((aufruf) async {
      limits.add(aufruf.namedArguments[#limit] as int?);
      if (limits.length == 1) throw const SocketException('offline');
      return {'Items': [
        {'Id': 'ohne'},
        {'Id': 'Film', 'BackdropImageTags': ['bild']},
      ]};
    });
    final bild = AimflixSammlungBild();
    final angezeigt = <String?>[];
    for (var i = 0; i < 3; i++) {
      await bild.zeige(_item('Box', 'BoxSet', {}), hintergrund: _Hintergrund(),
          aktuell: () => true, vorschau: angezeigt.add);
    }
    expect(angezeigt, [null, 'bild', 'bild']);
    expect(limits, [8, 8]);
  });

  testWidgets('Erscheinungsjahr, verzögerter Bildwechsel und OK auf dem fokussierten Film', (tester) async {
    final box = _item('Meine Sammlung', 'BoxSet', {});
    final eins = _item('eins', 'Movie', {'ProductionYear': 2000, 'BackdropImageTags': ['a']});
    final zwei = _item('zwei', 'Movie', {'ProductionYear': 2001, 'BackdropImageTags': ['b']});
    final modell = _Modell(box, [zwei, eins]);
    await zeigen(tester, modell);
    Finder bild(String id) => find.byWidgetPredicate((w) => w is OfflineAwareImage &&
        w.imageUrl == modell.imageApi.getBackdropImageUrl(id));
    expect(find.text(box.name), findsOneWidget);
    expect(bild('eins'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('eins'))).dx,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('zwei'))).dx));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(bild('zwei'), findsNothing);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpAndSettle();
    expect(bild('eins'), findsNothing);
    expect(bild('zwei'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('/item/zwei'), findsOneWidget);
  });

  testWidgets('Serien und weitere Titel bekommen eigene Abschnitte', (tester) async {
    final modell = _Modell(_item('Mix', 'BoxSet', {}), [
      _item('Film', 'Movie', {}), _item('Staffelwerk', 'Series', {}), _item('Bonus', 'Video', {}),
    ]);
    await zeigen(tester, modell);
    expect(find.text('1 Film · 1 Serie'), findsOneWidget);
    expect(find.text('Filme'), findsOneWidget);
    final bild = find.descendant(of: find.byType(AimflixSammlungSeite),
        matching: find.byType(AnimatedSwitcher));
    final bildPosition = tester.getRect(bild);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Bonus').first)).hasPrimaryFocus, isTrue);
    final karte = find.byKey(const ValueKey('Bonus'));
    final rahmen = tester.getRect(karte);
    expect(rahmen.top, greaterThanOrEqualTo(TopToolbar.baseHeightFor(tester.element(karte))));
    expect(rahmen.bottom, lessThanOrEqualTo(1080.001));
    expect(tester.getRect(bild), bildPosition);
    expect(modell.nachgeladen, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sammlungsbild bleibt beim Startfokus sichtbar und Hoch erreicht die Leiste', (tester) async {
    final box = _item('Marke', 'BoxSet', {'BackdropImageTags': ['box']});
    final film = _item('Film', 'Movie', {'BackdropImageTags': ['film']});
    final modell = _Modell(box, [film]);
    var hoch = 0;
    NavigationLayout.focusNavbarNotifier.value = () { hoch++; };
    addTearDown(() => NavigationLayout.focusNavbarNotifier.value = null);
    await zeigen(tester, modell);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byWidgetPredicate((w) => w is OfflineAwareImage &&
        w.imageUrl == modell.imageApi.getBackdropImageUrl(box.id)), findsOneWidget);
    final bild = find.descendant(
      of: find.byType(AimflixSammlungSeite),
      matching: find.byWidgetPredicate((w) => w is Stack &&
          w.children.any((kind) => kind is AnimatedSwitcher)),
    );
    // Das Bild läuft bis ganz oben unter die durchsichtige Leiste, ohne eigenen Verlauf oben.
    expect(tester.getTopLeft(bild).dy, 0);
    expect(tester.widget<Stack>(bild).children.whereType<DecoratedBox>()
        .map((w) => (w.decoration as BoxDecoration).gradient)
        .whereType<LinearGradient>().where((g) => g.begin == Alignment.topCenter), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(hoch, 1);
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.5;
    await tester.pumpAndSettle();
    expect(modell.imageApi.backdropBreite, 1680);
  });

  test('Auswahl überspringt Titel ohne Bild und speichert auch leere Ergebnisse', () async {
    final box = _item('leer', 'BoxSet', {});
    final ohne = _item('ohne', 'Movie', {});
    final film = _item('Bild', 'Movie', {'BackdropImageTags': ['bild']});
    expect(aimflixErsterBildtitel([ohne, film]), same(film));
    final speicher = AimflixSammlungBild();
    var abrufe = 0;
    final angezeigt = <AggregatedItem?>[];
    for (var i = 0; i < 2; i++) {
      await speicher.waehle(box, hatBild: (_) => false, laden: (_) async {
        abrufe++;
        return aimflixErsterBildtitel([ohne]);
      }, aktuell: () => true, anzeigen: angezeigt.add);
    }
    expect(abrufe, 1);
    expect(angezeigt, [null, null]);
  });

  test('Ersatzbild teilt laufende Abrufe, speichert Treffer und verwirft alten Fokus', () async {
    final speicher = AimflixSammlungBild();
    final box = _item('Box', 'BoxSet', {});
    final film = _item('Film', 'Movie', {'BackdropImageTags': ['a']});
    final antwort = Completer<AggregatedItem?>();
    var anfragen = 0;
    final angezeigt = <AggregatedItem?>[];
    var aktuell = box;
    Future<void> waehle(AggregatedItem item) => speicher.waehle(
      item, hatBild: (i) => i.backdropImageTags.isNotEmpty,
      laden: (_) { anfragen++; return antwort.future; },
      aktuell: () => aktuell == item, anzeigen: angezeigt.add,
    );
    final alt = waehle(box);
    final parallel = waehle(box);
    aktuell = film;
    await waehle(film);
    antwort.complete(film);
    await Future.wait([alt, parallel]);
    expect(angezeigt, [film]);
    aktuell = box;
    await waehle(box);
    expect(angezeigt, [film, film]);
    expect(anfragen, 1);
  });
}
