import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/data/models/aggregated_library.dart';
import 'package:moonfin/data/repositories/mdblist_repository.dart';
import 'package:moonfin/data/repositories/user_views_repository.dart';
import 'package:moonfin/data/services/background_service.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/seerr_preferences.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/navigation/app_router.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/screens/browse/favorites_screen.dart';
import 'package:moonfin/ui/screens/browse/library_browse_screen.dart';
import 'package:moonfin/ui/widgets/navigation_layout.dart';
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
  bool seerrAvailable = true;
  @override
  bool get pluginAvailable => false;
  @override
  bool get calendarAvailable => false;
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
  @override
  Future<Map<String, dynamic>> getItem(
    String itemId, {
    String? mediaSourceId,
    String? fields,
  }) async => {'Name': 'Serien', 'CollectionType': 'tvshows'};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getItems) {
      return Future.value(<String, dynamic>{'Items': [], 'TotalRecordCount': 0});
    }
    return super.noSuchMethod(invocation);
  }
}

class _Client extends Fake implements server.MediaServerClient {
  @override
  final server.ItemsApi itemsApi = _Items();
  @override
  String get baseUrl => 'http://test.invalid';
  @override
  String get userId => 'user';
  @override
  server.ServerType get serverType => server.ServerType.jellyfin;
}

class _Background extends Fake implements BackgroundService {
  @override
  String? get currentUrl => null;
  @override
  Stream<String?> get backgroundStream => const Stream.empty();
}

class _Ratings extends Fake implements MdbListRepository {}

Future<GoRouter> _pump(
  WidgetTester tester, {
  String activeRoute = Destinations.home,
  String location = '/',
  List<GoRoute> routes = const [],
  double width = 1600,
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
    MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

BoxDecoration _pill(WidgetTester tester, Finder label) =>
    tester.widget<DecoratedBox>(
      find.ancestor(of: label, matching: find.byType(DecoratedBox)).first,
    ).decoration as BoxDecoration;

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

  testWidgets('LG-Reihenfolge von der Wortmarke bis zur Uhr', (tester) async {
    await _pump(tester);
    final points = [
      find.image(const AssetImage('assets/images/logo_and_text.png')),
      for (final label in ['Startseite', 'Serien', 'Filme', 'Favoriten', 'Anfragen'])
        find.text(label),
      find.byIcon(Icons.search_rounded),
      find.byType(UserAvatarImage),
      find.byIcon(Icons.settings_rounded),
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
        final hintergrund = (material.child! as DecoratedBox).decoration as BoxDecoration;
        expect(hintergrund.color, isNull);
        final verlauf = hintergrund.gradient as LinearGradient;
        expect(verlauf.begin, Alignment.topCenter);
        expect(verlauf.end, Alignment.bottomCenter);
        expect(verlauf.colors, const [Color(0xB3000000), Color(0x00000000)]);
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

  testWidgets('Moonfin zeigt seine eigenen Toolbar-Knöpfe', (tester) async {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    await _pump(tester);
    expect(find.byKey(const ValueKey('toolbar_shuffle')), findsOneWidget);
    expect(find.text('Startseite'), findsNothing);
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
}
