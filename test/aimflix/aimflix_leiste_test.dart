import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart' show Mock, any, when, verify;
import 'package:moonfin/aimflix/aimflix_featured.dart';
import 'package:moonfin/aimflix/aimflix_reihen_lader.dart';
import 'package:moonfin/aimflix/aimflix_start_kopf.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/models/home_row.dart';
import 'package:moonfin/data/models/media_bar_state.dart';
import 'package:moonfin/data/services/theme_music_service.dart';
import 'package:moonfin/data/viewmodels/media_bar_view_model.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/ui/screens/home/home_screen.dart';
import 'package:moonfin/ui/screens/home/home_view_model.dart';
import 'package:moonfin/ui/screensaver/screensaver_controller.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/data/models/aggregated_library.dart';
import 'package:moonfin/data/repositories/mdblist_repository.dart';
import 'package:moonfin/data/repositories/tmdb_repository.dart';
import 'package:moonfin/data/repositories/user_views_repository.dart';
import 'package:moonfin/data/services/background_service.dart';
import 'package:moonfin/data/services/achievements_service.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/seerr_preferences.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/navigation/app_router.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/screens/browse/favorites_screen.dart';
import 'package:moonfin/ui/screens/browse/library_browse_screen.dart';
import 'package:moonfin/ui/screens/detail/item_detail_screen.dart';
import 'package:moonfin/ui/screens/detail/quick_look/quick_look_detail_content.dart';
import 'package:moonfin/ui/screens/settings/settings_side_panel.dart';
import 'package:moonfin/l10n/app_localizations_de.dart';
import 'package:moonfin/ui/widgets/focus/hub_focus_memory.dart';
import 'package:moonfin/ui/widgets/left_sidebar.dart';
import 'package:moonfin/ui/widgets/navigation_layout.dart';
import 'package:moonfin/ui/widgets/settings/settings_panel.dart';
import 'package:moonfin/ui/widgets/skeleton/skeleton_detail_screen.dart';
import 'package:moonfin/ui/widgets/sliding_pill_tabs.dart';
import 'package:moonfin/ui/widgets/top_toolbar.dart';
import 'package:moonfin/ui/widgets/user_avatar_image.dart';
import 'package:moonfin/util/game_library.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart' as server;
import 'package:shared_preferences/shared_preferences.dart';

const _films = AggregatedLibrary(
  id: '1',
  name: 'Filme',
  collectionType: 'movies',
  serverId: 'a',
);
const _series = AggregatedLibrary(
  id: '1',
  name: 'Serien',
  collectionType: 'tvshows',
  serverId: 'b',
);

class _Views extends ChangeNotifier implements UserViewsRepository {
  List<AggregatedLibrary> libraries = [_series, _films];

  void replace(List<AggregatedLibrary> next) {
    libraries = next;
    notifyListeners();
  }

  @override
  Future<List<AggregatedLibrary>> getUserViews() async => libraries;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Plugins extends ChangeNotifier implements PluginSyncService {
  @override
  bool get tmdbAvailable => false;
  @override
  bool get calendarRemindersAvailable => false;
  @override
  bool seerrAvailable = true;
  @override
  bool get pluginAvailable => false;
  @override
  bool calendarAvailable = false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Users extends Fake implements UserRepository {
  @override
  User? get currentUser => null;
  @override
  Stream<User?> get currentUserStream => const Stream.empty();
}

class _Session extends Fake implements SessionRepository {
  @override
  String? get activeUserId => null;
}

class _Games extends Fake implements GameLibraryRegistry {
  @override
  bool get loaded => false;
  @override
  Future<void> refresh() async {}
}

class _Playback extends Fake implements PlaybackManager {
  @override
  final PlayerState state = PlayerState();
  @override
  final QueueService queueService = QueueService();
}

class _ClientFactory extends Fake implements MediaServerClientFactory {
  @override
  server.MediaServerClient clientForServerOrActive(String? serverId) =>
      GetIt.instance<server.MediaServerClient>();
}

class _Items extends Fake implements server.ItemsApi {
  final Completer<Map<String, dynamic>>? antwort;
  _Items([this.antwort]);

  @override
  Future<Map<String, dynamic>> getItem(
    String itemId, {
    String? mediaSourceId,
    String? fields,
  }) async {
    if (itemId == 'film' && antwort != null) return antwort!.future;
    return {'Name': 'Serien', 'CollectionType': 'tvshows'};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getItems) {
      final typen = invocation.namedArguments[#includeItemTypes] as List<String>?;
      if (invocation.namedArguments[#isFavorite] == true && antwort != null &&
          (typen == null || typen.contains('Movie'))) {
        return antwort!.future;
      }
      return Future.value(<String, dynamic>{'Items': [], 'TotalRecordCount': 0});
    }
    return super.noSuchMethod(invocation);
  }
}

class _Bilder extends Fake implements server.ImageApi {}

class _Client extends Fake implements server.MediaServerClient {
  _Client([server.ItemsApi? api]) : itemsApi = api ?? _Items();
  @override
  final server.ItemsApi itemsApi;
  @override
  final server.ImageApi imageApi = _Bilder();
  @override
  String get baseUrl => 'http://test.invalid';
  @override
  String get userId => 'user';
  @override
  server.ServerType get serverType => server.ServerType.jellyfin;
}

class _Background extends Fake implements BackgroundService {
  @override
  void clearBackgrounds() {}
  @override
  String? get currentUrl => null;
  @override
  Stream<String?> get backgroundStream => const Stream.empty();
}

class _Ratings extends Fake implements MdbListRepository {}
class _Achievements extends Mock implements AchievementsService {}
class _Tmdb extends Fake implements TmdbRepository {}
class _Startseite extends Mock implements HomeViewModel {}
class _Medienleiste extends Mock implements MediaBarViewModel {}
class _Musik extends Mock implements ThemeMusicService {}
class _Bildschirmschoner extends Mock implements ScreensaverController {}

Future<GoRouter> _pump(
  WidgetTester tester, {
  String activeRoute = Destinations.home,
  String location = '/',
  List<GoRoute> routes = const [],
  double width = 1600,
  bool warten = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(body: TopToolbar(activeRoute: activeRoute)),
      ),
      ...routes,
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    )),
  );
  if (warten) await tester.pumpAndSettle();
  return router;
}

BoxDecoration _pill(WidgetTester tester, Finder label) =>
    tester.widget<DecoratedBox>(
      find.ancestor(of: label, matching: find.byType(DecoratedBox)).first,
    ).decoration as BoxDecoration;

Finder _schwarzerVerlauf() => find.byWidgetPredicate((w) {
  if (w is! DecoratedBox || w.decoration is! BoxDecoration) return false;
  final verlauf = (w.decoration as BoxDecoration).gradient;
  return verlauf is LinearGradient && verlauf.begin == Alignment.topCenter &&
      verlauf.end == Alignment.bottomCenter &&
      verlauf.colors.first == const Color(0xB3000000);
});

void main() {
  late _Plugins plugins;
  late _Views views;

  setUp(() async {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    await prefs.set(UserPreferences.showSeerrButton, true);
    await prefs.set(UserPreferences.use24HourClock, true);
    plugins = _Plugins();
    views = _Views();
    GetIt.instance
      ..registerSingleton<PreferenceStore>(store)
      ..registerSingleton<UserPreferences>(prefs)
      ..registerSingleton<UserRepository>(_Users())
      ..registerSingleton<UserViewsRepository>(views)
      ..registerSingleton<GameLibraryRegistry>(_Games())
      ..registerSingleton<PluginSyncService>(plugins)
      ..registerSingleton<SeerrPreferences>(SeerrPreferences(store, _Session()))
      ..registerSingleton<PlaybackManager>(_Playback())
      ..registerSingleton<MediaServerClientFactory>(_ClientFactory());
  });

  tearDown(() async {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    ThemeRegistry.removeStoreTheme('aimflix');
    NavigationLayout.chromeFocusRoots.clear();
    PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    await GetIt.instance.reset();
  });

  for (final (breite, links) in [(1600.0, 900 * 64 / 1080), (1920.0, 64.0)]) {
    testWidgets('Wortmarke steht auf der Banner-Linie bei $breite', (tester) async {
      await _pump(tester, width: breite);
      final logo = find.image(const AssetImage('assets/images/logo_and_text.png'));
      final hoehe = tester.view.physicalSize.height;
      expect(tester.getTopLeft(logo).dx,
          closeTo(math.min(breite / 1920, hoehe / 1080) * 64, 0.5), reason: '$links');
    });
  }

  Future<(_Startseite, AimflixStartSpeicher)> startseiteEinrichten() async {
    addTearDown(HubFocusMemory.clearAll);
    final vm = _Startseite();
    final kopf = AimflixStartSpeicher((_) {}, () {});
    addTearDown(kopf.dispose);
    final medien = _Medienleiste();
    when(() => vm.aimflixStart).thenReturn(kopf);
    when(() => vm.isLoading).thenReturn(false);
    when(() => vm.hasDeferredSections).thenReturn(false);
    when(() => vm.rows).thenReturn(const []);
    when(() => vm.mediaBarViewModel).thenReturn(medien);
    when(() => vm.load(preserveExisting: false)).thenAnswer((_) async {});
    when(() => vm.load(preserveExisting: true)).thenAnswer((_) async {});
    when(() => vm.loadMoreForRow(any())).thenAnswer((_) async {});
    when(() => vm.imageApiForServer(any())).thenReturn(_Bilder());
    when(() => vm.refresh(preserveExisting: false)).thenAnswer((_) async {});
    when(() => vm.refresh(preserveExisting: true)).thenAnswer((_) async {});
    when(() => medien.state).thenReturn(const MediaBarDisabled());
    final musik = _Musik();
    when(() => musik.fadeOutAndStop()).thenAnswer((_) async {});
    final schoner = _Bildschirmschoner();
    final schonerSichtbar = ValueNotifier<bool>(false);
    addTearDown(schonerSichtbar.dispose);
    when(() => schoner.visible).thenReturn(schonerSichtbar);
    GetIt.instance
      ..registerSingleton<HomeViewModel>(vm)
      ..registerSingleton<ThemeMusicService>(musik)
      ..registerSingleton<PlaybackArbiter>(PlaybackArbiter())
      ..registerSingleton<ScreensaverController>(schoner)
      ..registerSingleton<BackgroundService>(_Background());
    final prefs = GetIt.instance<UserPreferences>();
    await prefs.set(UserPreferences.navbarPosition, NavbarPosition.top);
    await prefs.set(UserPreferences.homeRowsStyle, HomeRowsStyle.v1);
    await prefs.set(UserPreferences.homeRowInfoOverlay, false);
    return (vm, kopf);
  }

  testWidgets('Leere Startseite fokussiert Erneut laden und erlaubt sofortige Versuche', (tester) async {
    final (vm, kopf) = await startseiteEinrichten();
    final router = await _pump(tester,
      location: Destinations.home,
      activeRoute: Destinations.allFavorites,
      routes: [GoRoute(path: Destinations.home, builder: (_, _) => const HomeScreen())],
    );
    final knopf = find.text('Erneut laden');
    expect(find.ancestor(of: knopf, matching: find.byType(ShaderMask)), findsNothing);
    expect(Focus.of(tester.element(knopf)).hasFocus, isTrue);

    var abrufe = 0;
    Future<void> ladeKopf() => kopf.laden(
      nochAktuell: () => true,
      ladeBanner: () async { abrufe++; return null; },
      ladeReihen: () async => const AimflixStartDaten(reihen: [], kacheln: []),
    );
    kopf.wechsleSitzung('server|user|');
    await ladeKopf();
    await ladeKopf();
    expect(abrufe, 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    verify(() => vm.refresh(preserveExisting: false)).called(1);
    kopf.wechsleSitzung('server|user|');
    await ladeKopf();
    expect(abrufe, 3);

    unawaited(router.push<void>('/'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Startseite'));
    await tester.pumpAndSettle();
    verify(() => vm.refresh(preserveExisting: true)).called(1);
    verify(() => vm.load(preserveExisting: false)).called(1);
  });

  testWidgets('Zurück aus Sammlung und Detail erhält den gewählten Kopffokus', (tester) async {
    final (_, kopf) = await startseiteEinrichten();
    kopf.banner.value = const AimflixBanner(
      titel: [AimflixBannerTitel(id: 'film', name: 'Film')], autoplay: false,
    );
    kopf.kacheln.value = [
      for (final name in ['Disney', 'Pixar'])
        AimflixKachel(marke: name, sammlungId: name, logoUrl: null,
            farben: const [Colors.black, Colors.blue], weiss: true),
    ];
    final router = await _pump(tester, location: Destinations.home, routes: [
      GoRoute(path: Destinations.home, builder: (_, _) => const HomeScreen()),
      GoRoute(path: Destinations.itemDetail,
          builder: (_, state) => Scaffold(body: Text(state.uri.path))),
    ]);
    Future<void> taste(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    Future<void> oeffnenUndZurueck(String label, String id) async {
      final knopf = Focus.of(tester.element(find.text(label)));
      expect(knopf.hasPrimaryFocus, isTrue);
      final kopfFokus = knopf.ancestors.firstWhere((n) => n.debugLabel == 'home_media_bar_focus');
      await taste(LogicalKeyboardKey.select);
      expect(find.text(Destinations.item(id)), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(knopf.hasPrimaryFocus, isTrue);
      // Auch Moonfins anschließende Fokusanforderung an den ganzen Kopf landet hier.
      kopfFokus.requestFocus();
      await tester.pumpAndSettle();
      expect(knopf.hasPrimaryFocus, isTrue);
      // Auch nach einem Ausflug in die Leiste kehrt der Kopffokus genau hierhin zurück.
      Focus.of(tester.element(find.text('Startseite'))).requestFocus();
      await tester.pumpAndSettle();
      kopfFokus.requestFocus();
      await tester.pumpAndSettle();
      expect(knopf.hasPrimaryFocus, isTrue);
    }
    expect(Focus.of(tester.element(find.text('Abspielen'))).hasPrimaryFocus, isTrue);
    await taste(LogicalKeyboardKey.arrowDown);
    await taste(LogicalKeyboardKey.arrowRight);
    await oeffnenUndZurueck('Pixar', 'Pixar');
    await taste(LogicalKeyboardKey.arrowUp);
    await taste(LogicalKeyboardKey.arrowRight);
    await oeffnenUndZurueck('Weitere Infos', 'film');
  });

  testWidgets('Startfokus landet auf Abspielen, auch wenn Reihen vor dem Banner da sind', (tester) async {
    final (vm, kopf) = await startseiteEinrichten();
    const reihen = [
      HomeRow(
        id: 'resume',
        title: 'Weiterschauen',
        rowType: HomeRowType.resume,
        items: [AggregatedItem(id: 'w1', serverId: 'a', rawData: {'Name': 'Film 1', 'Type': 'Movie'})],
      ),
      HomeRow(
        id: 'latest_movies',
        title: 'Neu in Filme',
        rowType: HomeRowType.latestMedia,
        items: [AggregatedItem(id: 'n1', serverId: 'a', rawData: {'Name': 'Neu 1', 'Type': 'Movie'})],
      ),
    ];
    when(() => vm.rows).thenReturn(reihen);
    await _pump(tester, location: Destinations.home, routes: [
      GoRoute(path: Destinations.home, builder: (_, _) => const HomeScreen()),
    ]);
    expect(find.text('Abspielen'), findsNothing);
    expect(Focus.of(tester.element(find.text('Film 1').first)).hasPrimaryFocus, isTrue);

    kopf.banner.value = const AimflixBanner(
      titel: [AimflixBannerTitel(id: 'film', name: 'Bannerfilm')], autoplay: false,
    );
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Abspielen'))).hasPrimaryFocus, isTrue);
    expect(Focus.of(tester.element(find.text('Film 1').first)).hasPrimaryFocus, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Film 1').first)).hasPrimaryFocus, isTrue);
    expect(Focus.of(tester.element(find.text('Neu 1').first)).hasPrimaryFocus, isFalse);
  });

  testWidgets('Kacheln vor dem Banner hindern Abspielen nicht am Startfokus', (tester) async {
    final (_, kopf) = await startseiteEinrichten();
    kopf.kacheln.value = const [
      AimflixKachel(marke: 'Disney', sammlungId: 'd', logoUrl: null,
          farben: [Colors.black, Colors.blue], weiss: true),
    ];
    await _pump(tester, location: Destinations.home, routes: [
      GoRoute(path: Destinations.home, builder: (_, _) => const HomeScreen()),
    ]);
    expect(Focus.of(tester.element(find.text('Disney'))).hasPrimaryFocus, isTrue);

    kopf.banner.value = const AimflixBanner(
      titel: [AimflixBannerTitel(id: 'film', name: 'Film')], autoplay: false,
    );
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Abspielen'))).hasPrimaryFocus, isTrue);
  });

  testWidgets('Verspätetes Banner stiehlt den Fokus nicht nach eigener Reihen-Navigation', (tester) async {
    final (vm, kopf) = await startseiteEinrichten();
    const reihen = [
      HomeRow(
        id: 'resume',
        title: 'Weiterschauen',
        rowType: HomeRowType.resume,
        items: [AggregatedItem(id: 'w1', serverId: 'a', rawData: {'Name': 'Film 1', 'Type': 'Movie'})],
      ),
      HomeRow(
        id: 'latest_movies',
        title: 'Neu in Filme',
        rowType: HomeRowType.latestMedia,
        items: [AggregatedItem(id: 'n1', serverId: 'a', rawData: {'Name': 'Neu 1', 'Type': 'Movie'})],
      ),
    ];
    when(() => vm.rows).thenReturn(reihen);
    await _pump(tester, location: Destinations.home, routes: [
      GoRoute(path: Destinations.home, builder: (_, _) => const HomeScreen()),
    ]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Neu 1').first)).hasPrimaryFocus, isTrue);

    kopf.banner.value = const AimflixBanner(
      titel: [AimflixBannerTitel(id: 'film', name: 'Bannerfilm')], autoplay: false,
    );
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Neu 1').first)).hasPrimaryFocus, isTrue);
    expect(find.text('Abspielen'), findsOneWidget);
    expect(Focus.of(tester.element(find.text('Abspielen'))).hasPrimaryFocus, isFalse);
  });

  testWidgets('Zufall wartet auf das geschlossene Panel und gibt den Fokus an Home zurück', (tester) async {
    views.replace([]);
    GetIt.instance.registerSingleton<server.MediaServerClient>(_Client());
    await _pump(tester);
    final einstellungen = find.byIcon(Icons.settings_rounded);
    final l10n = AppLocalizations.of(tester.element(einstellungen));
    final fokus = Focus.of(tester.element(einstellungen));
    fokus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(SlidingPillTabs), matching: find.text(l10n.general)));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final zufall = find.text('Zufall');
    final tile = tester.widget<ListTile>(find.ancestor(of: zufall, matching: find.byType(ListTile)));
    tile.focusNode!.requestFocus();
    await tester.pump();
    expect(tile.focusNode!.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    final dialogKnopf = find.text(l10n.randomShuffleLabel.toUpperCase());
    expect(dialogKnopf, findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPanel, skipOffstage: false), findsNothing);
    expect(dialogKnopf, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(dialogKnopf, findsNothing);
    expect(fokus.hasPrimaryFocus, isTrue);
  });

  testWidgets('Der schwarze Lesbarkeitsverlauf scrollt mit dem Banner aus der Leiste', (tester) async {
    final (_, kopf) = await startseiteEinrichten();
    kopf.banner.value = const AimflixBanner(
      titel: [AimflixBannerTitel(id: 'film', name: 'Film')], autoplay: false,
    );
    await _pump(tester, location: Destinations.home, routes: [
      GoRoute(path: Destinations.home, builder: (_, _) => const HomeScreen()),
    ]);
    final verlauf = _schwarzerVerlauf();
    final reihenVerlauf = find.byWidgetPredicate((w) {
      if (w is! DecoratedBox || w.decoration is! BoxDecoration) return false;
      final gradient = (w.decoration as BoxDecoration).gradient;
      return gradient is LinearGradient && gradient.begin == Alignment.topCenter &&
          gradient.end == Alignment.bottomCenter &&
          gradient.colors.first == const Color(0xFF141414);
    });
    final leiste = find.byType(TopToolbar);
    final oben = tester.getRect(leiste);
    expect(verlauf, findsOneWidget);
    expect(tester.getRect(verlauf).overlaps(oben), isTrue);
    expect(reihenVerlauf, findsNothing);
    final position = Scrollable.of(tester.element(find.byType(AimflixStartKopf))).position;
    position.jumpTo(oben.height + 1);
    await tester.pump();
    expect(tester.getRect(leiste).bottom, lessThanOrEqualTo(0));
    expect(tester.getBottomLeft(verlauf).dy, lessThanOrEqualTo(oben.top));
    // Die Leiste bleibt auch ohne grauen Streifen und kehrt ganz oben an ihre Stelle zurück.
    expect(reihenVerlauf, findsNothing);
    position.jumpTo(0);
    await tester.pump();
    expect(tester.getRect(leiste), oben);
  });

  testWidgets('Fokus in die Leiste scrollt gescrollte Startseite nach oben', (tester) async {
    final (_, kopf) = await startseiteEinrichten();
    kopf.banner.value = const AimflixBanner(
      titel: [AimflixBannerTitel(id: 'film', name: 'Film')], autoplay: false,
    );
    await _pump(tester, location: Destinations.home, routes: [
      GoRoute(path: Destinations.home, builder: (_, _) => const HomeScreen()),
    ]);
    final leiste = find.byType(TopToolbar);
    final oben = tester.getRect(leiste);
    final position = Scrollable.of(tester.element(find.byType(AimflixStartKopf))).position;

    position.jumpTo(oben.height + 120);
    await tester.pump();
    expect(position.pixels, greaterThan(0));
    expect(tester.getRect(leiste).bottom, lessThanOrEqualTo(0));

    expect(NavigationLayout.focusNavbar(), isTrue);
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(TopToolbar.isFocusedNotifier.value, isTrue);
    expect(tester.getRect(leiste), oben);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(Focus.of(tester.element(find.text('Abspielen'))).hasPrimaryFocus, isTrue);
    position.jumpTo(oben.height + 120);
    await tester.pump();
    expect(tester.getRect(leiste).bottom, lessThanOrEqualTo(0));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(TopToolbar.isFocusedNotifier.value, isTrue);
    expect(tester.getRect(leiste), oben);
  });

  testWidgets('Andere Route zeigt die Leiste trotz gescrollter Startseite normal', (tester) async {
    final (_, kopf) = await startseiteEinrichten();
    kopf.banner.value = const AimflixBanner(
      titel: [AimflixBannerTitel(id: 'film', name: 'Film')], autoplay: false,
    );
    final router = await _pump(tester, location: Destinations.home, routes: [
      GoRoute(path: Destinations.home, builder: (_, _) => const HomeScreen()),
      GoRoute(
        path: Destinations.libraryBrowse,
        builder: aimflixSeitenBuilder(
          builder: (_, _) => Scaffold(
            body: ListView(
              children: const [SizedBox(height: 2000, child: Text('Filme-Inhalt'))],
            ),
          ),
        ),
      ),
    ]);
    final leiste = find.byType(TopToolbar);
    final oben = tester.getRect(leiste);
    final homePosition = Scrollable.of(tester.element(find.byType(AimflixStartKopf))).position;
    homePosition.jumpTo(oben.height + 120);
    await tester.pump();
    expect(tester.getRect(leiste).bottom, lessThanOrEqualTo(0));

    unawaited(router.push<void>('/library/1?serverId=a'));
    await tester.pumpAndSettle();
    expect(find.text('Filme-Inhalt'), findsOneWidget);
    expect(tester.getRect(leiste), oben);

    final filmePosition = Scrollable.of(tester.element(find.text('Filme-Inhalt'))).position;
    filmePosition.jumpTo(oben.height + 120);
    await tester.pump();
    expect(tester.getRect(leiste), oben);

    expect(NavigationLayout.focusNavbar(), isTrue);
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(homePosition.pixels, greaterThan(0));
  });

  testWidgets('LG-Reihenfolge von der Wortmarke bis zur Uhr', (tester) async {
    await _pump(tester);
    final points = [
      find.image(const AssetImage('assets/images/logo_and_text.png')),
      for (final label in ['Startseite', 'Serien', 'Filme', 'Favoriten', 'Anfragen'])
        find.text(label),
      find.byIcon(Icons.search_rounded),
      find.byType(UserAvatarImage),
      find.byIcon(Icons.settings_rounded),
      find.byIcon(Icons.flag_outlined),
      find.textContaining(RegExp(r'^\d{2}:\d{2}$')),
    ];
    for (var i = 1; i < points.length; i++) {
      expect(
        tester.getTopRight(points[i - 1]).dx,
        lessThanOrEqualTo(tester.getTopLeft(points[i]).dx),
      );
    }
  });

  for (final route in [Destinations.home, '/library/1?serverId=b']) {
    testWidgets('Startseite durchsichtig, Bibliothek deckend ($route)', (tester) async {
      await _pump(tester, activeRoute: route);
      final material = tester.widget<Material>(find.descendant(
        of: find.byType(TopToolbar),
        matching: find.byType(Material),
      ).first);
      if (route == Destinations.home) {
        expect(material.type, MaterialType.transparency);
        expect(_schwarzerVerlauf(), findsNothing);
      } else {
        expect(material.type, MaterialType.canvas);
        expect(material.color, const Color(0xFF141414));
      }
    });
  }

  testWidgets('Über einem Sammlungsbild ist die Leiste durchsichtig', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 900);
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => Scaffold(body: aimflixLeisteUeberBild(
        aktiv: true, child: const TopToolbar(),
      ))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      locale: const Locale('de'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    ));
    await tester.pump();
    final material = tester.widget<Material>(find.descendant(
      of: find.byType(TopToolbar), matching: find.byType(Material),
    ).first);
    expect(material.type, MaterialType.transparency);
    expect(_schwarzerVerlauf(), findsOneWidget);
  });

  testWidgets('Anfragen braucht Seerr und die Menüfreigabe', (tester) async {
    plugins.seerrAvailable = false;
    await _pump(tester);
    expect(find.text('Anfragen'), findsNothing);
    plugins.seerrAvailable = true;
    await GetIt.instance<UserPreferences>().set(
      UserPreferences.showSeerrButton, false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Anfragen'), findsNothing);
  });

  testWidgets('Server-Reihenfolge ändert sich auch bei gleichen IDs', (
    tester,
  ) async {
    await _pump(tester);
    views.replace([_films, _series]);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Filme')).dx,
      lessThan(tester.getCenter(find.text('Serien')).dx),
    );
  });

  testWidgets('OK öffnet die Bibliothek auf dem passenden Server', (tester) async {
    await _pump(tester, routes: [
      GoRoute(
        path: Destinations.libraryBrowse,
        builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
      ),
    ]);
    NavigationLayout.focusNavbar();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('/library/1?serverId=b'), findsOneWidget);
  });

  testWidgets('aktive und fokussierte Bibliothek haben eigene Farben', (
    tester,
  ) async {
    await _pump(tester, activeRoute: '/library/1?serverId=b');
    final active = find.text('Serien');
    final inactive = find.text('Filme');
    expect(_pill(tester, active).color, const Color(0x33FFFFFF));
    expect(tester.widget<Text>(active).style!.color, Colors.white);
    expect(_pill(tester, active).borderRadius, isNotNull);
    expect(_pill(tester, active).boxShadow, isNull);
    expect(_pill(tester, inactive).color, Colors.transparent);
    expect(tester.widget<Text>(inactive).style!.color, Colors.white70);
    Focus.of(tester.element(active)).requestFocus();
    await tester.pumpAndSettle();
    expect(_pill(tester, active).color, Colors.white);
    expect(_pill(tester, active).boxShadow, isNull);
    expect(tester.widget<Text>(active).style!.color, Colors.black);
    Focus.of(tester.element(inactive)).requestFocus();
    await tester.pumpAndSettle();
    expect(_pill(tester, active).color, const Color(0x33FFFFFF));
  });

  testWidgets('OK auf Anfragen öffnet die Anfragen-Route mit aktiver Pille', (
    tester,
  ) async {
    await _pump(tester, routes: [
      GoRoute(
        path: Destinations.seerrRequests,
        builder: (_, state) => Scaffold(
          body: Column(children: [
            TopToolbar(activeRoute: state.uri.path),
            Text(state.uri.path),
          ]),
        ),
      ),
    ]);
    Focus.of(tester.element(find.text('Anfragen'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('/seerr/requests'), findsOneWidget);
    Focus.of(tester.element(find.text('Favoriten'))).requestFocus();
    await tester.pumpAndSettle();
    expect(_pill(tester, find.text('Anfragen')).color, const Color(0x33FFFFFF));
  });

  testWidgets('Links und Rechts erreichen jedes Ziel bei sechs langen Namen', (
    tester,
  ) async {
    views.libraries = List.generate(
      6,
      (i) => AggregatedLibrary(
        id: '$i',
        name: 'Bibliothek $i mit einem sehr langen Namen',
        collectionType: 'movies',
        serverId: 'a',
      ),
    );
    await _pump(tester, width: 1280);
    final search = find.byIcon(Icons.search_rounded);
    final points = [
      find.text('Startseite'),
      for (final lib in views.libraries) find.text(lib.name),
      find.text('Favoriten'),
      find.text('Anfragen'),
      search,
      find.byType(UserAvatarImage),
      find.byIcon(Icons.settings_rounded),
      find.byIcon(Icons.flag_outlined),
    ];
    NavigationLayout.focusNavbar();
    await tester.pumpAndSettle();
    void check(Finder point) {
      expect(Focus.of(tester.element(point)).hasPrimaryFocus, isTrue);
      expect(point.hitTestable(), findsOneWidget);
      if (tester.widget(point) is Text) {
        expect(
          tester.getTopRight(point).dx,
          lessThan(tester.getTopLeft(search).dx),
        );
      }
    }
    check(points.first);
    for (final point in points.skip(1)) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      check(point);
    }
    for (final point in points.reversed.skip(1)) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      check(point);
    }
  });

  testWidgets('Kindermodus zeigt keine Bibliotheken', (tester) async {
    await GetIt.instance<UserPreferences>().set(
      UserPreferences.kidsModeEnabled, true,
    );
    await _pump(tester);
    expect(find.text('Startseite'), findsOneWidget);
    expect(find.text('Filme'), findsNothing);
    expect(find.text('Serien'), findsNothing);
  });

  testWidgets('Leistenziele ersetzen sich, Zurück führt zur Startseite', (
    tester,
  ) async {
    final router = await _pump(tester, routes: [
      GoRoute(
        path: Destinations.libraryBrowse,
        builder: (_, state) => Scaffold(
          body: Column(
            children: [
              TopToolbar(activeRoute: state.uri.toString()),
              Text('Seite ${state.uri}'),
            ],
          ),
        ),
      ),
    ]);
    // Sichtbar ist nur die oberste Seite (andere liegen offstage).
    String ort() {
      final seiten = find.textContaining('Seite ');
      if (seiten.evaluate().isEmpty) return '/';
      return tester.widget<Text>(seiten.last).data!.substring(6);
    }
    Future<void> taste(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    NavigationLayout.focusNavbar();
    await tester.pumpAndSettle();
    await taste(LogicalKeyboardKey.arrowRight); // Serien
    await taste(LogicalKeyboardKey.select);
    expect(ort(), '/library/1?serverId=b');

    NavigationLayout.focusNavbar();
    await tester.pumpAndSettle();
    await taste(LogicalKeyboardKey.arrowRight); // Serien, schon aktiv
    await taste(LogicalKeyboardKey.select);
    expect(ort(), '/library/1?serverId=b');
    await taste(LogicalKeyboardKey.arrowRight); // Filme
    await taste(LogicalKeyboardKey.select);
    expect(ort(), '/library/1?serverId=a');

    router.pop();
    await tester.pumpAndSettle();
    expect(ort(), '/');
  });

  testWidgets('OK auf der Flagge öffnet das Meldefenster, Zurück fokussiert die Flagge', (tester) async {
    await _pump(tester);
    final flagge = Focus.of(tester.element(find.byIcon(Icons.flag_outlined)));
    Focus.of(tester.element(find.byIcon(Icons.settings_rounded))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(flagge.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Problem melden'), findsOneWidget);
    expect(find.text('Deine Meldungen'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Deine Meldungen'), findsNothing);
    expect(flagge.hasPrimaryFocus, isTrue);
  });

  testWidgets('Moonfin zeigt seine eigenen Toolbar-Knöpfe', (tester) async {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    await _pump(tester);
    expect(find.byKey(const ValueKey('toolbar_shuffle')), findsOneWidget);
    expect(find.byIcon(Icons.flag_outlined), findsNothing);
    expect(find.text('Startseite'), findsNothing);
  });

  for (final detail in [false, true]) {
    testWidgets('${detail ? "Detailseite" : "Favoriten"} fokussiert nach Ladefehler den Wiederholen-Knopf', (tester) async {
      ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
      final prefs = GetIt.instance<UserPreferences>();
      await prefs.set(UserPreferences.navbarPosition, NavbarPosition.top);
      await prefs.set(UserPreferences.favoritesViewStyle, FavoritesViewStyle.library);
      final antwort = Completer<Map<String, dynamic>>();
      GetIt.instance
        ..registerSingleton<server.MediaServerClient>(_Client(_Items(antwort)))
        ..registerSingleton<BackgroundService>(_Background())
        ..registerSingleton<MdbListRepository>(_Ratings())
        ..registerSingleton<TmdbRepository>(_Tmdb())
        ..registerSingleton<ThemeMusicService>(_Musik());
      await _pump(tester, location: '/test', warten: false, routes: [
        GoRoute(path: '/test', builder: (_, _) => detail
            ? const ItemDetailScreen(itemId: 'film') : const FavoritesScreen()),
      ]);
      await tester.pump(const Duration(milliseconds: 300));
      final seite = find.byType(detail ? ItemDetailScreen : FavoritesScreen);
      final label = find.text(AppLocalizations.of(tester.element(seite)).retry);
      expect(label, findsNothing);
      antwort.completeError(StateError('Server nicht erreichbar'));
      await tester.pumpAndSettle();
      expect(label, findsOneWidget);
      final knopf = tester.widget<ButtonStyleButton>(find.ancestor(
        of: label, matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ));
      expect(knopf.focusNode!.hasPrimaryFocus, isTrue);
    });
  }

  testWidgets('Gespeichertes Quick Look öffnet die vollständige aimflix-Detailseite', (tester) async {
    await GetIt.instance<UserPreferences>().set(UserPreferences.detailScreenStyle, DetailScreenStyle.quickLook);
    final antwort = Completer<Map<String, dynamic>>();
    GetIt.instance
      ..registerSingleton<server.MediaServerClient>(_Client(_Items(antwort)))
      ..registerSingleton<BackgroundService>(_Background())
      ..registerSingleton<MdbListRepository>(_Ratings())
      ..registerSingleton<TmdbRepository>(_Tmdb())
      ..registerSingleton<ThemeMusicService>(_Musik());
    final route = appRouter.configuration.routes.whereType<GoRoute>()
        .firstWhere((r) => r.path == Destinations.itemDetail);
    await _pump(tester, location: '/item/film', warten: false, routes: [route]);
    await tester.pump(const Duration(milliseconds: 300));
    final screen = tester.widget<ItemDetailScreen>(find.byType(ItemDetailScreen));
    expect(screen.quickLook, isFalse);
    expect(find.byType(QuickLookFrame), findsNothing);
    expect(find.byType(DetailScreenSkeleton), findsNothing);
    expect(find.descendant(of: find.byType(ItemDetailScreen),
        matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    expect(const ItemDetailScreen(itemId: 'film', quickLook: true).quickLook, isTrue);
  });

  test('Nur wirksame Einstellungen erscheinen im aimflix-Suchindex', () {
    final achievements = _Achievements();
    when(() => achievements.socialAvailable).thenReturn(false);
    when(() => achievements.available).thenReturn(false);
    GetIt.instance.registerSingleton<AchievementsService>(achievements);
    plugins.calendarAvailable = true;
    final l10n = AppLocalizationsDe();
    for (final aimflix in [true, false]) {
      ThemeRegistry.setActiveById(aimflix ? 'aimflix' : ThemeRegistry.moonfinId);
      final ids = settingsSearchIdsForTesting(l10n);
      for (final id in [
        'media-bar',
        'media-bar.mediaBarMode',
        'navigation.navbarColor',
        'navigation.pref_navbar_position',
        'navigation.pref_show_shuffle_button',
        'details.pref_detail_screen_style',
        'details.pref_show_details_backdrop',
        'details.detailsBackgroundBlurAmount',
        'detail-metadata',
        'home.pref_show_home_backdrop',
      ]) {
        expect(ids.contains(id), !aimflix, reason: '$id (aimflix=$aimflix)');
      }
      expect(ids, contains('details.pref_recommendation_system_source'));
      expect(ids, contains('navigation.pref_show_seerr_button'));
      expect(ids, contains('navigation.pref_show_calendar_button'));
    }
  });

  testWidgets('Favoriten im Home-Stil warten beim Laden auf den ersten sichtbaren Reiter', (tester) async {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    await GetIt.instance<UserPreferences>().set(UserPreferences.favoritesViewStyle, FavoritesViewStyle.home);
    final antwort = Completer<Map<String, dynamic>>();
    GetIt.instance
      ..registerSingleton<server.MediaServerClient>(_Client(_Items(antwort)))
      ..registerSingleton<BackgroundService>(_Background())
      ..registerSingleton<MdbListRepository>(_Ratings());
    await _pump(tester, location: '/test', warten: false, routes: [
      GoRoute(path: '/test', builder: (_, _) => const FavoritesScreen()),
    ]);
    // Moonfins Favoritenkarten laufen in der Testumgebung um 1 px über; Thema hier ist nur der Fokus.
    final onError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (!details.exceptionAsString().contains('overflowed')) onError?.call(details);
    };
    addTearDown(() => FlutterError.onError = onError);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SlidingPillTabs), findsNothing);
    antwort.complete({
      'Items': [{'Id': 'film', 'Name': 'Film', 'Type': 'Movie'}],
      'TotalRecordCount': 1,
    });
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 50));
    final reiter = tester.widget<SlidingPillTabs>(find.byType(SlidingPillTabs));
    expect(reiter.focusNode!.hasPrimaryFocus, isTrue);
  });

  for (final aimflix in [true, false]) {
    for (final library in [true, false]) {
      final page = library ? LibraryBrowseScreen : FavoritesScreen;
      testWidgets('$page mit ${aimflix ? "aimflix" : "Moonfin"}', (tester) async {
        if (!aimflix) ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
        GetIt.instance
          ..registerSingleton<server.MediaServerClient>(_Client())
          ..registerSingleton<BackgroundService>(_Background())
          ..registerSingleton<MdbListRepository>(_Ratings());
        final path = library
            ? Destinations.libraryBrowse
            : Destinations.allFavorites;
        final location = library
            ? '/library/1?serverId=b'
            : Destinations.allFavorites;
        final route = appRouter.configuration.routes
            .whereType<GoRoute>()
            .firstWhere((r) => r.path == path);
        await _pump(tester, location: location, routes: [route]);
        expect(find.byType(page), findsOneWidget);
        expect(
          find.descendant(of: find.byType(page), matching: find.byIcon(Icons.home)),
          aimflix ? findsNothing : findsOneWidget,
        );
        final toolbar = find.byType(TopToolbar);
        expect(toolbar, aimflix ? findsOneWidget : findsNothing);
        if (aimflix) {
          final label = find.descendant(
            of: toolbar,
            matching: find.text(library ? 'Serien' : 'Favoriten'),
          );
          expect(_pill(tester, label).color, const Color(0x33FFFFFF));
          expect(
            tester.getBottomLeft(toolbar).dy,
            lessThanOrEqualTo(tester.getTopLeft(find.byType(page)).dy),
          );
        }
      });
    }
  }

  testWidgets('Gespeicherte Seitenleiste wird im aimflix-Theme auf oben korrigiert, ohne aimflix bleibt sie erhalten', (tester) async {
    final prefs = GetIt.instance<UserPreferences>();
    await prefs.set(UserPreferences.navbarPosition, NavbarPosition.left);
    await _pump(
      tester,
      location: '/seite',
      routes: [
        GoRoute(
          path: '/seite',
          builder: aimflixSeitenBuilder(
            builder: (_, _) => const Scaffold(body: Text('Seiteninhalt')),
          ),
        ),
      ],
    );
    expect(find.byType(TopToolbar), findsOneWidget);
    expect(find.byType(LeftSidebar), findsNothing);
    expect(
      tester.getBottomLeft(find.byType(TopToolbar)).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.text('Seiteninhalt')).dy),
    );
    expect(prefs.get(UserPreferences.navbarPosition), NavbarPosition.top);

    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    await prefs.set(UserPreferences.navbarPosition, NavbarPosition.left);
    await _pump(
      tester,
      location: '/moonfin',
      routes: [
        GoRoute(
          path: '/moonfin',
          builder: (_, _) => const NavigationLayout(
            child: Scaffold(body: Text('Seiteninhalt')),
          ),
        ),
      ],
    );
    expect(find.byType(LeftSidebar), findsOneWidget);
    expect(find.byType(TopToolbar), findsNothing);
    expect(prefs.get(UserPreferences.navbarPosition), NavbarPosition.left);
  });
}
