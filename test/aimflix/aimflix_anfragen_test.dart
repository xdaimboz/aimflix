import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_anfragen_seite.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/services/seerr/seerr_models.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/navigation/route_lifecycle_observer.dart';
import 'package:moonfin/ui/widgets/navigation_layout.dart';
import 'package:moonfin/ui/widgets/seerr_download_progress_bar.dart';
import 'package:moonfin_design/moonfin_design.dart';

class _Session extends Fake implements SessionRepository {}

class _FakeSeerr extends Fake implements SeerrRepository {
  final rows = <String, List<SeerrRequest>>{};
  final reads = <(String?, int?, int)>[];
  bool signedIn = true;
  bool enabled = true;
  bool sessionExpired = false;
  bool admin = false;

  @override
  bool get serverReportsEnabled => enabled;
  @override
  bool get isAvailable => enabled && signedIn;
  @override
  Future<void> ensureInitialized({bool force = false}) async {}

  @override
  Future<SeerrUser> getCurrentUser() async {
    if (sessionExpired) throw StateError('Session expired');
    return SeerrUser(id: 7, permissions: admin ? SeerrPermission.admin : 0);
  }

  @override
  Future<SeerrRequestCounts> getRequestCount() async => const SeerrRequestCounts();

  @override
  Future<SeerrRequestListResponse> getRequests({
    String? filter,
    String? sort,
    int? requestedBy,
    int limit = 50,
    int offset = 0,
  }) async {
    reads.add((filter, requestedBy, offset));
    final requests = rows[filter] ?? const <SeerrRequest>[];
    return SeerrRequestListResponse(
      results: requests.skip(offset).take(limit).toList(),
    );
  }

  @override
  Future<SeerrMediaSummary?> getMediaSummary(int tmdbId, String mediaType) async =>
      SeerrMediaSummary(title: 'Titel $tmdbId');
}

SeerrRequest _request(int id, String date, {
  bool pending = false,
  bool download = false,
  int? mediaStatus,
  SeerrUser user = const SeerrUser(id: 7, displayName: 'Liam'),
}) =>
    SeerrRequest(
      id: id,
      type: 'tv',
      status: pending ? SeerrRequest.statusPending : SeerrRequest.statusApproved,
      createdAt: date,
      requestedBy: user,
      media: SeerrMedia(
        id: id,
        tmdbId: id,
        status: download ? SeerrMediaStatus.processing : mediaStatus,
        downloadStatus: download
            ? const [SeerrDownloadingItem(
                downloadId: 'a', size: 100, sizeLeft: 25, timeLeft: '00:04:00',
              )]
            : null,
      ),
    );

Future<void> _pump(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1920, 1080);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: Destinations.seerrRequests,
    observers: [routeLifecycleObserver],
    routes: [
      GoRoute(
        path: Destinations.seerrRequests,
        builder: (_, _) => const AimflixAnfragenSeite(),
      ),
      GoRoute(
        path: Destinations.seerrMediaDetail,
        builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(
    routerConfig: router,
    locale: const Locale('de'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
  ));
  await tester.pumpAndSettle();
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  late _FakeSeerr repo;
  setUp(() {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
    repo = _FakeSeerr();
    GetIt.instance
      ..registerSingleton<PreferenceStore>(PreferenceStore())
      ..registerSingleton<SessionRepository>(_Session())
      ..registerLazySingletonAsync<SeerrRepository>(() async => repo);
  });
  tearDown(() async {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    ThemeRegistry.removeStoreTheme('aimflix');
    await GetIt.instance.reset();
  });

  testWidgets('Reihen, Status, Name, Fortschritt und reine Ansicht', (tester) async {
    repo.admin = true;
    repo.rows.addAll({
      'pending': [_request(1, '2026-01-01', pending: true)],
      'approved': [_request(2, '2026-02-01')],
      'processing': [_request(3, '2026-01-01', download: true)],
      'available': [
        _request(4, '2025-01-01', mediaStatus: SeerrMediaStatus.available),
        _request(5, '2026-01-01', mediaStatus: SeerrMediaStatus.available),
      ],
    });
    await _pump(tester);
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    double left(int id) => tester.getTopLeft(find.text('Titel $id').first).dx;
    expect(top('Anfragen'), lessThan(top('Downloads')));
    expect(top('Downloads'), lessThan(top('Verlauf')));
    expect(left(2), lessThan(left(1)));
    expect(left(5), lessThan(left(4)));
    expect(repo.reads, unorderedEquals([
      for (final filter in repo.rows.keys) (filter, null, 0),
    ]));
    expect(find.text('Ausstehend'), findsOneWidget);
    expect(find.text('Genehmigt'), findsOneWidget);
    expect(find.text('angefragt von Liam'), findsNWidgets(5));
    expect(tester.widget<SeerrDownloadProgressBar>(
      find.byType(SeerrDownloadProgressBar),
    ).summary.fraction, 0.75);
    expect(find.text('Restzeit: 4 Min.'), findsOneWidget);
    for (final action in ['Genehmigen', 'Ablehnen', 'Löschen']) {
      expect(find.textContaining(action), findsNothing);
      expect(find.byTooltip(action), findsNothing);
      expect(find.bySemanticsLabel(action), findsNothing);
    }
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.select);
    expect(find.text('/seerr/media/3?mediaType=tv'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Dieselbe Anfrage erscheint nur als laufender Download', (tester) async {
    repo.rows['approved'] = [
      _request(42, '2026-11-01'),
      _request(43, '2026-11-02', mediaStatus: SeerrMediaStatus.available),
    ];
    repo.rows['processing'] = [_request(42, '2026-11-01', download: true)];
    await _pump(tester);
    expect(find.text('Keine offenen Anfragen'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('In Bearbeitung'), findsOneWidget);
    expect(find.text('angefragt von Liam'), findsOneWidget);
    expect(find.text('Genehmigt'), findsNothing);
    await _key(tester, LogicalKeyboardKey.select);
    expect(find.text('/seerr/media/42?mediaType=tv'), findsOneWidget);
  });

  testWidgets('Medienstatus bestimmt das Etikett auch im approved-Filter', (tester) async {
    repo.rows['approved'] = [
      _request(44, '2026-11-01', mediaStatus: SeerrMediaStatus.partiallyAvailable),
    ];
    await _pump(tester);
    expect(find.text('Teilweise verfügbar'), findsOneWidget);
    expect(find.text('Genehmigt'), findsNothing);
  });

  testWidgets('Erste offene Karte hinter einer Seite verfügbarer Medien erhält Fokus', (tester) async {
    repo.rows['approved'] = [
      for (var id = 21; id > 1; id--)
        _request(id, '2026-11-01', mediaStatus: SeerrMediaStatus.available),
      _request(1, '2026-11-01'),
    ];
    await _pump(tester);
    expect(repo.reads, contains(('approved', 7, 20)));
    expect(find.text('angefragt von Liam'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.select);
    expect(find.text('/seerr/media/1?mediaType=tv'), findsOneWidget);
  });

  testWidgets('Vom E-Mail-Ersatznamen ist nur der lokale Teil sichtbar', (tester) async {
    repo.rows['approved'] = [
      _request(1, '2026-11-01', user: const SeerrUser(id: 7, email: 'liam@example.org')),
    ];
    await _pump(tester);
    expect(find.text('angefragt von liam'), findsOneWidget);
    expect(find.textContaining('@'), findsNothing);
  });

  testWidgets('Titelseite pausiert Polling, Zurück lädt und folgt der Anfrage-ID', (tester) async {
    repo.rows['pending'] = [_request(1, '2026-11-01', pending: true)];
    repo.rows['processing'] = [
      _request(2, '2026-11-02', download: true),
      _request(3, '2026-11-03', download: true),
    ];
    await _pump(tester);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _key(tester, LogicalKeyboardKey.select);
    final titel = find.text('/seerr/media/3?mediaType=tv');
    expect(titel, findsOneWidget);
    repo.reads.clear();
    await tester.pump(const Duration(seconds: 31));
    expect(repo.reads, isEmpty);

    repo.rows['processing'] = [];
    repo.rows['available'] = [
      _request(3, '2026-11-03', mediaStatus: SeerrMediaStatus.available),
    ];
    GoRouter.of(tester.element(titel)).pop();
    await tester.pumpAndSettle();
    expect(repo.reads, unorderedEquals([
      for (final filter in ['pending', 'approved', 'processing', 'available']) (filter, 7, 0),
    ]));
    expect(find.text('Downloads'), findsNothing);
    expect(find.text('Verfügbar'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.select);
    expect(titel, findsOneWidget);
  });

  testWidgets('Leere Seite gibt den Fokus an die Leiste', (tester) async {
    var navbar = 0;
    final previous = NavigationLayout.focusNavbarNotifier.value;
    NavigationLayout.focusNavbarNotifier.value = () { navbar++; };
    addTearDown(() => NavigationLayout.focusNavbarNotifier.value = previous);
    await _pump(tester);
    expect(find.text('Anfragen'), findsOneWidget);
    expect(find.text('Keine offenen Anfragen'), findsOneWidget);
    expect(find.text('Downloads'), findsNothing);
    expect(find.text('Verlauf'), findsNothing);
    expect(navbar, 1);
  });

  testWidgets('Startfokus im Verlauf, Hoch zur Leiste und OK zum Titel', (tester) async {
    repo.rows['available'] = [_request(42, '2026-01-01')];
    var navbar = 0;
    final previous = NavigationLayout.focusNavbarNotifier.value;
    NavigationLayout.focusNavbarNotifier.value = () { navbar++; };
    addTearDown(() => NavigationLayout.focusNavbarNotifier.value = previous);
    await _pump(tester);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    expect(navbar, 1);
    await _key(tester, LogicalKeyboardKey.select);
    expect(find.text('/seerr/media/42?mediaType=tv'), findsOneWidget);
  });

  testWidgets('Verlauf lädt Seite zwei und endet nach 30 Karten', (tester) async {
    repo.rows['available'] = [
      for (var i = 50; i > 0; i--) _request(i, '2026-01-01'),
    ];
    await _pump(tester);
    for (var i = 0; i < 31; i++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(repo.reads.where((call) => call.$1 == 'available'),
        [('available', 7, 0), ('available', 7, 20)]);
    await _key(tester, LogicalKeyboardKey.select);
    expect(find.text('/seerr/media/21?mediaType=tv'), findsOneWidget);
  });

  testWidgets('Neue offene Anfragen bleiben beim Nachladen in Reihenfolge', (tester) async {
    repo.rows['pending'] = [
      for (var tag = 22; tag > 0; tag--)
        _request(tag, '2026-11-${tag.toString().padLeft(2, '0')}', pending: true),
    ];
    repo.rows['approved'] = [_request(90, '2025-01-01')];
    await _pump(tester);
    for (var i = 0; i < 20; i++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(repo.reads, contains(('pending', 7, 20)));
    await _key(tester, LogicalKeyboardKey.select);
    expect(find.text('/seerr/media/2?mediaType=tv'), findsOneWidget);
  });

  for (final state in ['abgemeldet', 'deaktiviert', 'abgelaufen']) {
    testWidgets('Freundlicher Hinweis bei Seerr-Status $state', (tester) async {
      repo.signedIn = state != 'abgemeldet';
      repo.enabled = state != 'deaktiviert';
      repo.sessionExpired = state == 'abgelaufen';
      var navbar = 0;
      final previous = NavigationLayout.focusNavbarNotifier.value;
      NavigationLayout.focusNavbarNotifier.value = () { navbar++; };
      addTearDown(() => NavigationLayout.focusNavbarNotifier.value = previous);
      await _pump(tester);
      expect(find.text('Anfragen sind gerade nicht erreichbar.'), findsOneWidget);
      expect(repo.reads, isEmpty);
      expect(navbar, 1);
      expect(tester.takeException(), isNull);
    });
  }

  test('Anfragen-Route behält Moonfins Builder samt Issues-Tab', () {
    final source = File('lib/ui/navigation/app_router.dart').readAsStringSync();
    final start = source.indexOf('path: Destinations.seerrRequests,');
    expect(start, isNonNegative);
    final route = source.substring(start, source.indexOf('GoRoute(', start));
    expect(route, contains('builder: aimflixSeitenBuilder('));
    expect(route, contains('aimflixBuilder: (_) => const AimflixAnfragenSeite()'));
    expect(route, contains("moonfinVerwenden: (state) => state.uri.queryParameters['tab'] == 'issues'"));
    expect(route, contains('builder: (context, state) => SeerrRequestsScreen('));
    expect(route, contains("state.uri.queryParameters['tab'] == 'issues' ? 1 : 0"));
    final builder = File('lib/aimflix/aimflix_top_toolbar.dart').readAsStringSync();
    expect(builder, contains('if (!aimflixThemeAktiv) return builder(context, state);'));
    expect(builder, contains('if (moonfinVerwenden?.call(state) == true) return builder(context, state);'));
  });
}
