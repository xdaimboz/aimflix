import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin/aimflix/aimflix_featured.dart';
import 'package:moonfin/aimflix/aimflix_reihen_lader.dart';
import 'package:moonfin/aimflix/aimflix_start_kopf.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/data/repositories/item_mutation_repository.dart';
import 'package:moonfin/data/services/user_data_sync.dart';
import 'package:moonfin/ui/navigation/app_router.dart' show PlayerRouteObserver;
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/widgets/offline_aware_image.dart';
import 'package:moonfin/ui/widgets/top_toolbar.dart';
import 'package:moonfin_design/moonfin_design.dart' show ThemeRegistry;
import 'package:server_core/server_core.dart' as server;

const _titel = [
  AimflixBannerTitel(
    id: 'film-1', name: 'Erster Film', bewertung: 8.1,
    jahr: 2026, minuten: 110, tagline: 'Nur heute',
  ),
  AimflixBannerTitel(id: 'film-2', name: 'Zweiter Film'),
  AimflixBannerTitel(
    id: 'film-3', name: 'Dritter Film', bewertung: 8.1, kritik: 94,
    fsk: 'FSK-16', jahr: 2026, minuten: 110,
  ),
];
const _banner = AimflixBanner(titel: _titel, autoplay: false);
const _kacheln = [
  AimflixKachel(marke: 'Disney', sammlungId: 'box-1', logoUrl: null,
      farben: [Colors.indigo, Colors.blue], weiss: true),
  AimflixKachel(marke: 'Pixar', sammlungId: 'box-2', logoUrl: null,
      farben: [Colors.black, Colors.teal], weiss: true),
];

class _Mutationen extends Fake implements ItemMutationRepository {
  final List<(String, bool)> favoriten = [];
  final List<(String, bool)> gesehen = [];
  final Completer<void> antwort = Completer<void>();

  @override
  Future<void> setFavorite(String itemId, {required bool isFavorite}) {
    favoriten.add((itemId, isFavorite));
    return antwort.future;
  }

  @override
  Future<void> setPlayed(String itemId, {required bool isPlayed}) async {
    gesehen.add((itemId, isPlayed));
    userDataSync.publish(itemId, {'Played': isPlayed});
  }
}

class _Bilder extends Fake implements server.ImageApi {
  @override
  String getBackdropImageUrl(String itemId, {int? maxWidth, int? index, String? tag}) =>
      '/$itemId-backdrop-$maxWidth';
  @override
  String getLogoImageUrl(String itemId, {int? maxWidth, String? tag}) =>
      '/$itemId-logo-$maxWidth';
}

class _BildClient extends Fake implements server.MediaServerClient {
  @override
  final server.ImageApi imageApi = _Bilder();
}

Future<void> _zeigen(
  WidgetTester tester, {
  AimflixBanner? banner = _banner,
  List<AimflixKachel> kacheln = _kacheln,
  FocusNode? fokus,
  VoidCallback? onHoch,
  ValueNotifier<bool>? oben,
  ValueNotifier<bool>? schoner,
}) async {
  final router = GoRouter(
    initialLocation: Destinations.home,
    routes: [
      GoRoute(
        path: Destinations.home,
        builder: (_, _) => Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: AimflixStartKopf(
              banner: banner,
              kacheln: kacheln,
              abspielenFokus: fokus,
              onHoch: onHoch,
              oben: oben,
              bildschirmschoner: schoner,
            ),
          ),
        ),
      ),
      GoRoute(
        path: Destinations.itemDetail,
        builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
}

Future<void> _taste(WidgetTester tester, LogicalKeyboardKey taste) async {
  await tester.sendKeyEvent(taste);
  await tester.pump();
}

bool _fokussiert(WidgetTester tester, Finder inhalt) =>
    Focus.of(tester.element(inhalt)).hasPrimaryFocus;

bool _punktAktiv(WidgetTester tester, int nummer) {
  final punkt = find.byWidgetPredicate((w) =>
      w is Semantics && w.properties.label == 'Titel $nummer von 3');
  return tester.widget<Semantics>(punkt).properties.selected!;
}

void main() {
  setUp(() {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
  });
  tearDown(() {
    userDataSync.reset();
    PlayerRouteObserver.instance.isPlayerActive.value = false;
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    ThemeRegistry.removeStoreTheme('aimflix');
  });

  testWidgets('Takt läuft ohne vorheriges Lifecycle-Ereignis', (tester) async {
    const takt = Duration(seconds: 2);
    await _zeigen(tester, banner: const AimflixBanner(
      titel: _titel, autoplay: true, intervall: takt,
    ));
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump(takt);
    expect(find.text('Zweiter Film'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Titelwechsel blendet weich über statt hart zu schneiden', (tester) async {
    const takt = Duration(seconds: 2);
    await _zeigen(tester, banner: const AimflixBanner(
      titel: _titel, autoplay: true, intervall: takt,
    ));
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump(takt);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Erster Film'), findsOneWidget);
    expect(find.text('Zweiter Film'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Erster Film'), findsNothing);
    expect(find.text('Zweiter Film'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Gescrollt wechseln D-Pad und Pfeilknopf den Titel', (tester) async {
    final oben = ValueNotifier(false);
    addTearDown(oben.dispose);
    await _zeigen(tester, oben: oben);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Zweiter Film'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();
    expect(find.text('Dritter Film'), findsOneWidget);
  });

  testWidgets('Titel, lückenlose Angaben und Startfokus auf Abspielen', (tester) async {
    await _zeigen(tester);
    expect(find.text('Erster Film'), findsOneWidget);
    expect(find.text('★ 8,1 · 2026 · 110 min'), findsOneWidget);
    expect(find.text('Nur heute'), findsOneWidget);
    expect(_fokussiert(tester, find.text('Abspielen')), isTrue);
  });

  testWidgets('Serie ohne Laufzeit zeigt nur die deutsche Bewertung', (tester) async {
    final serie = AimflixBannerTitel.fromJson({
      'id': 'serie', 'name': 'Serie', 'mediaType': 'Series',
      'runtimeMinutes': 0, 'community_rating': 7.4,
    });
    await _zeigen(tester, banner: AimflixBanner(titel: [serie], autoplay: false));
    expect(find.text('★ 7,4'), findsOneWidget);
    expect(find.textContaining('0 min'), findsNothing);
  });

  testWidgets('Abspielen hat zwei konzentrische Ringe ohne Layoutsprung', (tester) async {
    await _zeigen(tester);
    final knopf = find.byWidgetPredicate((w) =>
        w is Semantics && w.properties.label == 'Abspielen');
    final vorher = tester.getRect(knopf);
    final boxen = tester.widgetList<DecoratedBox>(
      find.descendant(of: knopf, matching: find.byType(DecoratedBox)),
    ).map((box) => box.decoration).whereType<BoxDecoration>();
    for (final (farbe, radius) in [
      (Colors.white, 8.0), (const Color(0xFF141414), 11.0), (Colors.white, 14.0),
    ]) {
      expect(boxen.any((d) => (d.color ?? (d.border as Border?)?.top.color) == farbe &&
          d.borderRadius == BorderRadius.circular(radius)), isTrue);
    }
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.getRect(knopf), vorher);
  });

  testWidgets('Zweizeiliger Titel und Fokusring passen bei großer TV-Schrift', (tester) async {
    tester.view.physicalSize = const Size(1152, 648);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const name = 'Erster\nZweiter';
    await _zeigen(tester, banner: const AimflixBanner(autoplay: false, titel: [
      AimflixBannerTitel(id: 'a', name: name, tagline: 'Erste Zeile\nZweite Tagline'),
    ]));
    final titel = find.text(name);
    final text = tester.renderObject<RenderParagraph>(titel);
    final ende = text.getBoxesForSelection(TextSelection(
      baseOffset: name.length - 1, extentOffset: name.length,
    )).single;
    expect(ende.bottom, lessThanOrEqualTo(text.size.height + 1));
    // getRect misst die skalierte Bildschirmhöhe nach der FittedBox statt der lokalen Textgröße.
    expect(tester.getRect(titel).height, lessThanOrEqualTo(648 * .7 * .25 + 1));
    expect(tester.getTopLeft(titel).dy, greaterThanOrEqualTo(
        TopToolbar.baseHeightFor(tester.element(titel))));
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    final herz = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Favorit');
    final haken = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Gesehen');
    Finder weisserRing(Finder knopf) => find.descendant(of: knopf, matching: find.byWidgetPredicate((w) =>
        w is DecoratedBox && w.decoration is BoxDecoration &&
        ((w.decoration as BoxDecoration).border as Border?)?.top.color == Colors.white));
    expect(tester.getTopRight(weisserRing(herz)).dx, lessThanOrEqualTo(tester.getTopLeft(haken).dx));
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.getTopLeft(weisserRing(haken)).dx, greaterThanOrEqualTo(tester.getTopRight(herz).dx));
  });

  testWidgets('Titel und aktiver Punkt wechseln an beiden Fokusgrenzen ringsum', (tester) async {
    await _zeigen(tester);
    expect(_punktAktiv(tester, 1), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Dritter Film'), findsOneWidget);
    expect(find.text('★ 8,1 · 94 % · FSK-16 · 2026 · 110 min'), findsOneWidget);
    expect(_punktAktiv(tester, 3), isTrue);
    expect(_punktAktiv(tester, 1), isFalse);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(_fokussiert(tester, find.text('Weitere Infos')), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Erster Film'), findsOneWidget);
    expect(_fokussiert(tester, find.text('Weitere Infos')), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    await _taste(tester, LogicalKeyboardKey.arrowLeft);
    expect(_fokussiert(tester, find.byIcon(Icons.favorite_border)), isTrue);
    expect(find.text('Dritter Film'), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(_fokussiert(tester, find.byIcon(Icons.check_circle_outline)), isTrue);
    expect(find.text('Erster Film'), findsOneWidget);
    expect(_punktAktiv(tester, 1), isTrue);
  });

  testWidgets('zweites OK am Herz übernimmt die letzte Wahl auch beim Speichern', (tester) async {
    final repo = _Mutationen();
    GetIt.instance.registerSingleton<ItemMutationRepository>(repo);
    addTearDown(() => GetIt.instance.unregister<ItemMutationRepository>());
    await _zeigen(tester);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    await _taste(tester, LogicalKeyboardKey.select);
    await _taste(tester, LogicalKeyboardKey.select);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(repo.favoriten, [('film-1', true)]);
    repo.antwort.complete();
    await tester.pumpAndSettle();
    expect(repo.favoriten, [('film-1', true), ('film-1', false)]);
  });

  testWidgets('Herz und Haken schalten sofort und speichern den richtigen Titel', (tester) async {
    final repo = _Mutationen();
    GetIt.instance.registerSingleton<ItemMutationRepository>(repo);
    addTearDown(() => GetIt.instance.unregister<ItemMutationRepository>());
    await _zeigen(tester);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    await _taste(tester, LogicalKeyboardKey.select);
    expect(repo.favoriten, [('film-1', true)]);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    await _taste(tester, LogicalKeyboardKey.select);
    expect(repo.gesehen, [('film-1', true)]);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    repo.antwort.completeError(StateError('Offline'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  for (final (tasten, ziel) in [
    (<LogicalKeyboardKey>[], Destinations.item('film-1', autoPlay: true)),
    ([LogicalKeyboardKey.arrowRight], Destinations.item('film-1')),
    ([LogicalKeyboardKey.arrowDown], Destinations.item('box-1')),
  ]) {
    testWidgets('OK öffnet $ziel', (tester) async {
      await _zeigen(tester);
      for (final taste in tasten) {
        await _taste(tester, taste);
      }
      await _taste(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text(ziel), findsOneWidget);
    });
  }

  testWidgets('Hoch und Runter folgen den beiden Knopfreihen über den Kacheln', (tester) async {
    final fokus = FocusNode();
    addTearDown(fokus.dispose);
    var hoch = 0;
    await _zeigen(tester, fokus: fokus, onHoch: () => hoch++);
    expect(fokus.hasPrimaryFocus, isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(_fokussiert(tester, find.text('Pixar')), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowLeft);
    expect(_fokussiert(tester, find.text('Disney')), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    expect(fokus.hasPrimaryFocus, isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    expect(_fokussiert(tester, find.byIcon(Icons.favorite_border)), isTrue);
    expect(hoch, 0);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    expect(hoch, 1);
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    expect(fokus.hasPrimaryFocus, isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(_fokussiert(tester, find.text('Weitere Infos')), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    expect(_fokussiert(tester, find.byIcon(Icons.favorite_border)), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(_fokussiert(tester, find.byIcon(Icons.check_circle_outline)), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    expect(hoch, 2);
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    expect(fokus.hasPrimaryFocus, isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    expect(_fokussiert(tester, find.text('Disney')), isTrue);
  });

  final fuellung = find.byKey(const Key('aimflix-banner-fuellung'));
  double fortschritt(WidgetTester tester) =>
      tester.widget<FractionallySizedBox>(fuellung).widthFactor!;

  testWidgets('aktiver Punkt ist eine Pille, die sich im Takt füllt', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _zeigen(tester, banner: const AimflixBanner(
      titel: _titel, autoplay: true, intervall: Duration(seconds: 8),
    ));
    for (var i = 1; i <= 3; i++) {
      final punkt = find.byWidgetPredicate((w) =>
          w is Semantics && w.properties.label == 'Titel $i von 3');
      final flaeche = find.descendant(of: punkt, matching: find.byType(DecoratedBox)).first;
      expect(tester.getSize(flaeche), Size(i == 1 ? 28 : 10, 10));
    }
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(fortschritt(tester), closeTo(.5, .05));
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();
    expect(_punktAktiv(tester, 2), isTrue);
    expect(fortschritt(tester), closeTo(0, .05));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Pille steht still, wenn autoplay aus ist', (tester) async {
    await _zeigen(tester);
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(seconds: 4));
    expect(fortschritt(tester), 0);
  });

  testWidgets('Autoplay pausiert im Banner und beginnt nach Fokusverlust neu', (tester) async {
    const intervall = Duration(seconds: 2);
    await _zeigen(tester, banner: const AimflixBanner(
      titel: _titel, autoplay: true, intervall: intervall,
    ));
    await tester.pump(intervall * 2);
    expect(find.text('Erster Film'), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    await tester.pump(intervall);
    expect(find.text('Zweiter Film'), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.arrowUp);
    await tester.pump(intervall * 2);
    expect(find.text('Zweiter Film'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Detailroute und Player pausieren Autoplay bis zur Rückkehr', (tester) async {
    const intervall = Duration(seconds: 8);
    await _zeigen(tester, banner: const AimflixBanner(
      titel: _titel, autoplay: true, intervall: intervall,
    ));
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    final router = GoRouter.of(tester.element(find.text('Disney')));
    unawaited(router.push<void>(Destinations.item('film-1')));
    await tester.pumpAndSettle();
    await tester.pump(intervall * 2);
    expect(find.text('Erster Film', skipOffstage: false), findsOneWidget);
    router.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump(intervall);
    expect(find.text('Zweiter Film'), findsOneWidget);

    final player = PlayerRouteObserver.instance.isPlayerActive;
    await tester.pump(const Duration(seconds: 4));
    player.value = true;
    await tester.pump(intervall * 2);
    expect(find.text('Zweiter Film'), findsOneWidget);
    player.value = false;
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('Zweiter Film'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Dritter Film'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Scrollen, Bildschirmschoner und App-Pause halten den Takt an', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    const takt = Duration(seconds: 2);
    final oben = ValueNotifier(true);
    final schoner = ValueNotifier(false);
    addTearDown(oben.dispose);
    addTearDown(schoner.dispose);
    await _zeigen(tester, oben: oben, schoner: schoner,
        banner: const AimflixBanner(titel: _titel, autoplay: true, intervall: takt));
    await _taste(tester, LogicalKeyboardKey.arrowDown);
    oben.value = false;
    await tester.pump(takt * 2);
    expect(find.text('Erster Film'), findsOneWidget);
    oben.value = true;
    await tester.pump(takt);
    expect(find.text('Zweiter Film'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(takt * 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Zweiter Film'), findsOneWidget);
    await tester.pump(takt);
    expect(find.text('Dritter Film'), findsOneWidget);
    schoner.value = true;
    await tester.pump(takt * 2);
    expect(find.text('Dritter Film'), findsOneWidget);
    schoner.value = false;
    await tester.pump(takt);
    expect(find.text('Erster Film'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Herz und Haken übernehmen Detailänderungen am selben Banner', (tester) async {
    userDataSync.publish('film-1', {'Played': true});
    await _zeigen(tester);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    final router = GoRouter.of(tester.element(find.text('Weitere Infos')));
    unawaited(router.push<void>(Destinations.item('film-1')));
    await tester.pumpAndSettle();
    userDataSync.requestFavorite('film-1', true);
    userDataSync.publish('film-1', {'IsFavorite': false, 'Played': false});
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    userDataSync.confirmFavorite('film-1', true);
    userDataSync.publish('film-1', {'IsFavorite': false, 'Played': true});
    await tester.pump();
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('Bei 720p wartet der Wechsel auf das gestufte Bild und Logo', (tester) async {
    addTearDown(PaintingBinding.instance.imageCache.clear);
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    GetIt.instance.registerSingleton<server.MediaServerClient>(_BildClient());
    addTearDown(() => GetIt.instance.unregister<server.MediaServerClient>());
    final pixel = (await tester.runAsync(() => createTestImage(width: 4, height: 4)))!;
    addTearDown(pixel.dispose);
    Future<Completer<ImageInfo>> bild(String url, int breite) async {
      final provider = offlineAwareImageProvider(url, maxWidth: breite);
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final antwort = Completer<ImageInfo>();
      PaintingBinding.instance.imageCache.putIfAbsent(key, () => OneFrameImageStreamCompleter(antwort.future));
      return antwort;
    }

    final erstes = await bild('/a-backdrop-1440', 1280);
    final zweites = await bild('/b-backdrop-1440', 1280);
    final logo = await bild('/b-logo-720', 520);
    final drittes = await bild('/c-backdrop-1440', 1280);
    erstes.complete(ImageInfo(image: pixel.clone()));
    await _zeigen(tester, banner: const AimflixBanner(autoplay: false, titel: [
      AimflixBannerTitel(id: 'a', name: 'Film A'),
      AimflixBannerTitel(id: 'b', name: 'Film B', hasLogo: true),
      AimflixBannerTitel(id: 'c', name: 'Film C'),
    ]));
    final rechts = find.byIcon(Icons.chevron_right);
    await tester.tap(rechts);
    expect(find.text('Film A'), findsOneWidget);
    zweites.complete(ImageInfo(image: pixel.clone()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Film A'), findsOneWidget);
    logo.complete(ImageInfo(image: pixel.clone()));
    await tester.pump();
    await tester.pump();
    final urls = tester.widgetList<OfflineAwareImage>(find.byType(OfflineAwareImage)).map((w) => w.imageUrl);
    expect(urls, containsAll(['/b-backdrop-1440', '/b-logo-720']));

    // Zwei schnelle Schritte von B führen über das noch ladende C zurück zu A.
    await tester.tap(rechts);
    await tester.tap(rechts);
    await tester.pump();
    expect(find.text('Film A'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pump(const Duration(milliseconds: 899));
    expect(find.text('Film A'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('Film C'), findsOneWidget);
    drittes.complete(ImageInfo(image: pixel.clone()));
    await tester.pump();
  });

  for (final banner in [null, const AimflixBanner(titel: [], autoplay: false)]) {
    testWidgets('nur Markenkacheln mit Leistenabstand bei Banner ${banner?.titel.length}', (tester) async {
      await _zeigen(tester, banner: banner);
      expect(find.text('Abspielen'), findsNothing);
      expect(find.text('Disney'), findsOneWidget);
      final marke = find.text('Disney');
      expect(tester.getTopLeft(marke).dy,
          greaterThanOrEqualTo(TopToolbar.baseHeightFor(tester.element(marke))));
    });
  }

  testWidgets('ohne Kacheln bleibt das Banner bedienbar', (tester) async {
    await _zeigen(tester, kacheln: []);
    expect(find.text('Disney'), findsNothing);
    expect(find.text('Erster Film'), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Dritter Film'), findsOneWidget);
  });

  testWidgets('ohne Kopfinhalt bleibt der Platz für die feste Leiste frei', (tester) async {
    await _zeigen(tester, banner: null, kacheln: []);
    final kopf = find.byType(AimflixStartKopf);
    expect(tester.getSize(kopf).height, TopToolbar.baseHeightFor(tester.element(kopf)));
  });
}
