import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:moonfin/aimflix/aimflix_anfragen_seite.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/services/seerr/seerr_models.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/navigation/route_lifecycle_observer.dart';
import 'package:moonfin/ui/widgets/navigation_layout.dart';
import 'package:moonfin/ui/widgets/seerr_download_progress_bar.dart';
import 'package:moonfin/ui/widgets/top_toolbar.dart';
import 'package:moonfin_design/moonfin_design.dart';

class _FakeSeerr extends Fake implements SeerrRepository {
  final Map<String, List<SeerrRequest>> rows = {};
  final List<(String?, int?, int)> reads = [];
  Completer<void>? antwort;
  String? fehler;
  bool signedIn = true;
  bool enabled = true;
  bool pruefungGescheitert = false;
  bool sessionExpired = false;
  bool admin = false;
  Object? nutzerFehler;

  @override
  bool get serverReportsEnabled => enabled;
  @override
  bool get isAvailable => enabled && signedIn;
  @override
  bool get aimflixPruefungGescheitert => pruefungGescheitert;
  @override
  Future<void> ensureInitialized({bool force = false}) async {}

  @override
  Future<SeerrUser> getCurrentUser() async {
    if (nutzerFehler case final fehler?) throw fehler;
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
    if (antwort != null) await antwort!.future;
    if (filter == fehler) throw StateError('Nicht erreichbar');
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

Future<void> _pump(WidgetTester tester, {Size size = const Size(1920, 1080)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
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
    GetIt.instance.registerLazySingletonAsync<SeerrRepository>(() async => repo);
  });
  tearDown(() async {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    ThemeRegistry.removeStoreTheme('aimflix');
    await GetIt.instance.reset();
  });

  testWidgets('Seite lädt ohne vorheriges Lifecycle-Ereignis', (tester) async {
    expect(tester.binding.lifecycleState, isNull);
    repo.rows['pending'] = [_request(1, '2026-11-01', pending: true)];
    await _pump(tester);
    expect(repo.reads, contains(('pending', 7, 0)));
    expect(find.text('Titel 1'), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);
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

  testWidgets('Fortschrittstext bleibt am TV lesbar und Plakate tragen den abgerundeten Fokusrahmen', (tester) async {
    repo.rows['processing'] = [_request(3, '2026-11-01', download: true)];
    await _pump(tester, size: const Size(1150, 647));
    expect(tester.takeException(), isNull);
    final info = tester.widget<Text>(find.text('angefragt von Liam')).style!.fontSize!;
    final fortschritt = tester.widget<Text>(find.descendant(
      of: find.byType(SeerrDownloadProgressBar),
      matching: find.text('75%'),
    )).style!.fontSize!;
    expect(info, greaterThanOrEqualTo(12));
    expect(fortschritt, greaterThanOrEqualTo(info));
    expect(find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration == aimflixFokusrahmen), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is ClipRRect && w.borderRadius == aimflixThemeSpec.borders.cardRadius), findsOneWidget);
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

  testWidgets('Ein kurzer Dialog kostet keinen Abruf, ein langer lädt still nach', (tester) async {
    repo.rows['processing'] = [_request(7, '2026-11-01', download: true)];
    await _pump(tester);
    final context = tester.element(find.byType(AimflixAnfragenSeite));
    for (final sekunden in [2, 31]) {
      repo.reads.clear();
      unawaited(showDialog<void>(context: context,
          builder: (_) => const AlertDialog(content: Text('Dialog'))));
      await tester.pumpAndSettle();
      await tester.pump(Duration(seconds: sekunden));
      expect(repo.reads, isEmpty);
      repo.antwort = Completer<void>();
      Navigator.of(context).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Titel 7'), findsWidgets);
      expect(repo.reads, hasLength(sekunden == 2 ? 0 : 4));
      repo.antwort!.complete();
      repo.antwort = null;
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('App-Pause und Teilfehler halten den gemeinsamen Takt an', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    repo.rows['processing'] = [_request(7, '2026-11-01', download: true)];
    repo.rows['approved'] = repo.rows['processing']!;
    await _pump(tester);
    repo.reads.clear();
    await tester.pump(const Duration(seconds: 15));
    expect(repo.reads, [('processing', 7, 0)]);
    void pause() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    }
    void weiter() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    pause();
    repo.reads.clear();
    await tester.pump(const Duration(seconds: 45));
    expect(repo.reads, isEmpty);
    repo.fehler = 'approved';
    weiter();
    await tester.pumpAndSettle();
    expect(repo.reads, contains(('approved', 7, 0)));
    expect(find.text('Titel 7'), findsWidgets);
    repo.reads.clear();
    await tester.pump(const Duration(seconds: 45));
    expect(repo.reads, isEmpty);
    repo.fehler = null;
    pause();
    weiter();
    await tester.pumpAndSettle();
    expect(repo.reads, contains(('approved', 7, 0)));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Ein Netzaussetzer lässt die geladene Seite stehen, eine abgelaufene Anmeldung nicht', (tester) async {
    addTearDown(() => TopToolbar.isFocusedNotifier.value = false);
    repo.rows['pending'] = [_request(7, '2026-11-01', pending: true)];
    await _pump(tester);
    Future<void> zurueckkehren() async {
      final context = tester.element(find.byType(AimflixAnfragenSeite));
      unawaited(showDialog<void>(context: context, builder: (_) => const Text('Dialog')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 31));
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
    }
    DioException fehler([int? status]) {
      final anfrage = RequestOptions(path: '/auth/me');
      return DioException(requestOptions: anfrage,
          response: status == null ? null : Response<void>(requestOptions: anfrage, statusCode: status));
    }
    repo.nutzerFehler = fehler();
    await zurueckkehren();
    expect(find.text('Titel 7'), findsWidgets);
    expect(find.text('Anfragen sind gerade nicht erreichbar.'), findsNothing);
    // Auch ohne laufenden Download lädt die Seite nach einer Minute still nach.
    repo.reads.clear();
    repo.nutzerFehler = null;
    repo.rows['pending']!.add(_request(8, '2026-11-02', pending: true));
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    TopToolbar.isFocusedNotifier.value = true;
    await tester.pump(const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect(repo.reads, contains(('pending', 7, 0)));
    expect(find.text('Titel 8'), findsWidgets);
    // Wer inzwischen in der Leiste steht, behält dort den Fokus.
    expect(find.byWidgetPredicate((w) => w is DecoratedBox && w.decoration == aimflixFokusrahmen), findsNothing);
    TopToolbar.isFocusedNotifier.value = false;

    repo.nutzerFehler = fehler(401);
    await zurueckkehren();
    expect(find.text('Titel 7'), findsNothing);
    expect(find.text('Anfragen sind gerade nicht erreichbar.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Gescheiterte Seerr-Prüfung behält geladene Karten, fehlende Anmeldung verwirft sie', (tester) async {
    repo.rows['pending'] = [_request(7, '2026-11-01', pending: true)];
    await _pump(tester);
    Future<void> zurueckkehren() async {
      final context = tester.element(find.byType(AimflixAnfragenSeite));
      unawaited(showDialog<void>(context: context, builder: (_) => const Text('Dialog')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 31));
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
    }

    repo.signedIn = false;
    repo.pruefungGescheitert = true;
    await zurueckkehren();
    expect(find.text('Titel 7'), findsWidgets);
    expect(find.text('Anfragen sind gerade nicht erreichbar.'), findsNothing);

    repo.reads.clear();
    repo.signedIn = true;
    repo.pruefungGescheitert = false;
    repo.rows['pending']!.add(_request(8, '2026-11-02', pending: true));
    await tester.pump(const Duration(seconds: 60));
    await tester.pumpAndSettle();
    expect(repo.reads, contains(('pending', 7, 0)));
    expect(find.text('Titel 8'), findsWidgets);

    repo.signedIn = false;
    repo.pruefungGescheitert = false;
    await zurueckkehren();
    expect(find.text('Titel 7'), findsNothing);
    expect(find.text('Anfragen sind gerade nicht erreichbar.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Fehler im Download-Takt versucht es nach einer Minute erneut', (tester) async {
    repo.rows['processing'] = [_request(7, '2026-11-01', download: true)];
    await _pump(tester);
    repo.reads.clear();
    repo.fehler = 'processing';
    await tester.pump(const Duration(seconds: 15));
    expect(repo.reads, [('processing', 7, 0)]);
    repo.reads.clear();
    repo.fehler = null;
    await tester.pump(const Duration(seconds: 59));
    expect(repo.reads, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(repo.reads, [('processing', 7, 0)]);
    repo.reads.clear();
    await tester.pump(const Duration(seconds: 15));
    expect(repo.reads, [('processing', 7, 0)]);
    await tester.pump(const Duration(seconds: 1));

    await _key(tester, LogicalKeyboardKey.select);
    GoRouter.of(tester.element(find.text('/seerr/media/7?mediaType=tv'))).pop();
    await tester.pumpAndSettle();
    expect(repo.reads, contains(('processing', 7, 0)));
    repo.reads.clear();
    await tester.pump(const Duration(seconds: 15));
    expect(repo.reads, [('processing', 7, 0)]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Fertiger Download lädt still neu und wandert in den Verlauf', (tester) async {
    repo.rows['processing'] = [_request(3, '2026-11-01', download: true)];
    await _pump(tester);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Verlauf'), findsNothing);

    repo.reads.clear();
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    expect(repo.reads, [('processing', 7, 0)]);
    expect(find.text('Downloads'), findsOneWidget);

    repo.reads.clear();
    repo.rows['processing'] = [];
    repo.rows['available'] = [
      _request(3, '2026-11-01', mediaStatus: SeerrMediaStatus.available),
    ];
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(repo.reads, containsAll([
      for (final filter in ['pending', 'approved', 'processing', 'available']) (filter, 7, 0),
    ]));
    expect(repo.reads.where((r) => r.$1 == 'processing'), hasLength(2));
    expect(find.text('Downloads'), findsNothing);
    expect(find.text('Verlauf'), findsOneWidget);
    expect(find.text('Titel 3'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Eine vollständig verfügbare Genehmigt-Reihe endet bei 100', (tester) async {
    repo.rows['approved'] = [
      for (var id = 0; id < 150; id++)
        _request(id, '2026-11-01', mediaStatus: SeerrMediaStatus.available),
    ];
    await _pump(tester);
    expect(repo.reads.where((r) => r.$1 == 'approved').map((r) => r.$3),
        [0, 20, 40, 60, 80]);
    expect(find.text('Keine offenen Anfragen'), findsOneWidget);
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
      expect(navbar, 0);
      expect(Focus.of(tester.element(find.text('Erneut versuchen'))).hasPrimaryFocus, isTrue);
      repo.signedIn = true;
      repo.enabled = true;
      repo.sessionExpired = false;
      repo.rows['pending'] = [_request(9, '2026-11-01', pending: true)];
      await _key(tester, LogicalKeyboardKey.select);
      expect(find.text('Erneut versuchen'), findsNothing);
      expect(find.text('Titel 9'), findsWidgets);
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
