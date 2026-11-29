import 'dart:async';

import 'package:flutter/material.dart';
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
import 'package:moonfin/ui/widgets/top_toolbar.dart';
import 'package:moonfin_design/moonfin_design.dart' show ThemeRegistry;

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
  final favoriten = <(String, bool)>[];
  final gesehen = <(String, bool)>[];
  final antwort = Completer<void>();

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

Future<void> _zeigen(
  WidgetTester tester, {
  AimflixBanner? banner = _banner,
  List<AimflixKachel> kacheln = _kacheln,
  FocusNode? fokus,
  VoidCallback? onHoch,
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

  testWidgets('Titel, lückenlose Angaben und Startfokus auf Abspielen', (tester) async {
    await _zeigen(tester);
    expect(find.text('Erster Film'), findsOneWidget);
    expect(find.text('★ 8.1 · 2026 · 110 min'), findsOneWidget);
    expect(find.text('Nur heute'), findsOneWidget);
    expect(_fokussiert(tester, find.text('Abspielen')), isTrue);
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

  testWidgets('Titel und aktiver Punkt wechseln an beiden Fokusgrenzen ringsum', (tester) async {
    await _zeigen(tester);
    expect(_punktAktiv(tester, 1), isTrue);
    await _taste(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Dritter Film'), findsOneWidget);
    expect(find.text('★ 8.1 · 94 % · FSK-16 · 2026 · 110 min'), findsOneWidget);
    expect(_punktAktiv(tester, 3), isTrue);
    expect(_punktAktiv(tester, 1), isFalse);
    for (final ziel in [
      find.text('Weitere Infos'), find.byIcon(Icons.favorite_border),
      find.byIcon(Icons.check_circle_outline),
    ]) {
      await _taste(tester, LogicalKeyboardKey.arrowRight);
      expect(_fokussiert(tester, ziel), isTrue);
    }
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Erster Film'), findsOneWidget);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Zweiter Film'), findsOneWidget);
    expect(_punktAktiv(tester, 2), isTrue);
  });

  testWidgets('zweites OK am Herz übernimmt die letzte Wahl auch beim Speichern', (tester) async {
    final repo = _Mutationen();
    GetIt.instance.registerSingleton<ItemMutationRepository>(repo);
    addTearDown(() => GetIt.instance.unregister<ItemMutationRepository>());
    await _zeigen(tester);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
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
    await _taste(tester, LogicalKeyboardKey.arrowRight);
    await _taste(tester, LogicalKeyboardKey.arrowRight);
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
    await tester.pumpAndSettle();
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
