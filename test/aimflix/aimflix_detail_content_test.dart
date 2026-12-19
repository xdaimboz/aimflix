import 'dart:async';
import 'dart:io';

import 'package:custom_tv_text_field/custom_tv_text_field.dart' show CustomTVTextField;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/aimflix/aimflix_detail_abschnitte.dart';
import 'package:moonfin/aimflix/aimflix_detail_content.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/repositories/user_repository.dart';
import 'package:moonfin/data/repositories/item_mutation_repository.dart';
import 'package:moonfin/data/repositories/mdblist_repository.dart';
import 'package:moonfin/data/repositories/offline_repository.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/repositories/tmdb_repository.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/viewmodels/item_detail_view_model.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/preference_constants.dart' show RecommendationSystemSource;
import 'package:moonfin/preference/seerr_preferences.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/detail/item_detail_screen.dart';
import 'package:moonfin/ui/screens/detail/nouveau/discovery/nouveau_discovery_section.dart';
import 'package:moonfin/ui/screens/detail/nouveau/episodes/nouveau_episodes_section.dart';
import 'package:moonfin/ui/screens/detail/nouveau/episodes/nouveau_season_selector.dart';
import 'package:moonfin/ui/screens/detail/nouveau/people/nouveau_people_section.dart';
import 'package:moonfin/ui/theme/app_theme.dart';
import 'package:moonfin/ui/widgets/navigation_layout.dart';
import 'package:moonfin/ui/widgets/offline_aware_image.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:playback_core/playback_core.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends Mock implements MediaServerClient {}

class _Items extends Mock implements ItemsApi {}

class _Library extends Mock implements UserLibraryApi {}

class _Images extends Mock implements ImageApi {}

class _Plugins extends Mock implements PluginSyncService {}

class _Seerr extends Mock implements SeerrRepository {}

class _Session extends Mock implements SessionRepository {}

class _Offline extends Mock implements OfflineRepository {}

class _Playback extends Mock implements PlaybackManager {}

class _Queue extends Mock implements QueueService {}

class _RahmenCanvas extends Mock implements Canvas {
  BorderSide? rahmen;
  Rect? bereich;

  @override
  void drawRRect(RRect rect, Paint paint) {
    rahmen = BorderSide(color: paint.color, width: paint.strokeWidth);
    bereich = rect.outerRect;
  }
}

void main() {
  test('aimflix blendet Moonfins Seerr-„Problem melden“ auf der Detailseite aus', () {
    final code = File('lib/ui/screens/detail/item_detail_screen.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(code, contains('seerr.canReportIssue &&\n          !aimflixThemeAktiv &&'));
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  test('der aimflix-Zweig vor den Moonfin-Stilen lässt Quick Look durch', () {
    final source = File('lib/ui/screens/detail/item_detail_screen.dart')
        .readAsStringSync();
    final body = source.substring(source.indexOf('Widget _buildBody('));
    final beforeStyles = body.substring(0, body.indexOf('switch (_style)'));
    expect(source, contains('pinTopToolbar: aimflixThemeAktiv,'));
    expect(source, contains("aktiv: !widget.quickLook && _viewModel.item?.type == 'BoxSet',"));
    expect(beforeStyles, matches(RegExp(
      r'when aimflixThemeAktiv && !widget\.quickLook &&\s*'
      r"_viewModel\.item\?\.type == 'BoxSet' =>\s*AimflixSammlungSeite\(",
    )));
    expect(beforeStyles, matches(RegExp(
      r'ItemDetailState\.ready\s+when\s+aimflixThemeAktiv\s*&&\s*'
      r'!widget\.quickLook\s*&&\s*'
      r'aimflixDetailFuer\(_viewModel\.item\?\.type\)\s*=>\s*AimflixDetailContent\(',
    )));
  });

  test('nur die sechs Video-Typen verwenden die aimflix-Detailseite', () {
    for (final type in ['Movie', 'Series', 'Season', 'Episode', 'Video', 'MusicVideo']) {
      expect(aimflixDetailFuer(type), isTrue, reason: type);
    }
    for (final type in ['BoxSet', 'Playlist', 'Photo', 'Audio', null]) {
      expect(aimflixDetailFuer(type), isFalse, reason: type);
    }
  });

  group('Detailkopf am Fernseher', () {
    late UserPreferences prefs;
    late _Client client;
    late _Items items;
    late FocusNode play;

    setUp(() async {
      PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
      ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
      ThemeRegistry.setActiveById('aimflix');
      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      prefs = UserPreferences(store);
      await prefs.set(UserPreferences.use24HourClock, true);
      play = FocusNode();
      client = _Client();
      items = _Items();
      final library = _Library();
      final plugins = _Plugins();
      final offline = _Offline();
      final playback = _Playback();
      when(() => library.supportsNumericUserRatings).thenReturn(false);
      when(() => plugins.pluginAvailable).thenReturn(false);
      when(() => plugins.seerrAvailable).thenReturn(false);
      when(() => offline.getItem(any())).thenAnswer((_) async => null);
      when(() => offline.getSeriesEpisodes(any())).thenAnswer((_) async => const []);
      when(() => offline.getSeasonEpisodes(any())).thenAnswer((_) async => const []);
      when(() => playback.queueService).thenReturn(_Queue());
      when(() => client.itemsApi).thenReturn(items);
      when(() => client.userLibraryApi).thenReturn(library);
      when(() => client.imageApi).thenReturn(_Images());
      when(() => client.baseUrl).thenReturn('http://test-server');
      when(() => client.userId).thenReturn('elias');
      when(() => client.serverType).thenReturn(ServerType.jellyfin);
      GetIt.instance
        ..registerSingleton<UserPreferences>(prefs)
        ..registerSingleton<UserRepository>(UserRepository())
        ..registerSingleton<MediaServerClient>(client)
        ..registerSingleton<RowDataSource>(RowDataSource(client))
        ..registerSingleton<PluginSyncService>(plugins)
        ..registerSingleton<PlaybackManager>(playback)
        ..registerSingleton<OfflineRepository>(offline)
        ..registerSingleton<SeerrPreferences>(SeerrPreferences(store, _Session()));
    });

    tearDown(() async {
      play.dispose();
      await GetIt.instance.reset();
      ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
      ThemeRegistry.removeStoreTheme('aimflix');
      PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    });

    Future<void> show(
      WidgetTester tester,
      Map<String, dynamic> fields, {
      String? selectedSource,
      DateTime Function()? now,
      Future<Map<String, String>> Function(MediaServerClient)? abschiedLaden,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.reset);
      final data = <String, dynamic>{
        'Id': 'film',
        'Name': 'Der Aufbruch',
        'Type': 'Movie',
        ...fields,
      };
      when(
        () => items.getItem('film', mediaSourceId: any(named: 'mediaSourceId')),
      ).thenAnswer((_) async => data);
      final tmdb = TmdbRepository(client);
      final vm = ItemDetailViewModel(
        itemId: 'film',
        client: client,
        mutations: ItemMutationRepository(client),
        mdbListRepository: MdbListRepository(client, tmdb),
        tmdbRepository: tmdb,
      );
      addTearDown(vm.dispose);
      await vm.load();
      expect(vm.state, ItemDetailState.ready);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.buildTheme(aimflixThemeSpec),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: vm,
              builder: (context, _) => AimflixDetailContent(
                viewModel: vm,
                prefs: prefs,
                selectedMediaSourceId: selectedSource,
                initialFocusNode: play,
                onSelectedMediaSourceChanged: (_) {},
                actionsExpanded: false,
                onActionsExpandedChanged: (_) {},
                now: now ?? (() => DateTime(2026, 11, 29, 19, 12)),
                abschiedLaden: abschiedLaden ?? ((_) async => const <String, String>{}),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    for (final aimflix in [true, false]) {
      test('Film und Sammlung laden die Daten des Themes (aimflix=$aimflix)', () async {
        if (!aimflix) ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
        final abrufe = <String>[];
        final serie = {'Id': 's', 'Type': 'Series', 'Name': 'Serie'};
        final seerr = _Seerr();
        when(() => seerr.ensureInitialized()).thenAnswer((_) async {});
        GetIt.instance.registerLazySingletonAsync<SeerrRepository>(() async => seerr);
        final plugins = GetIt.instance<PluginSyncService>();
        when(() => plugins.collectionOrderSupported(client)).thenReturn(false);
        when(() => items.getAncestors('Movie')).thenAnswer((_) async => []);
        when(() => items.getItems(includeItemTypes: ['BoxSet'], recursive: true,
          sortBy: 'SortName', fields: 'BasicSyncInfo,PrimaryImageAspectRatio,ImageTags,ProviderIds',
          startIndex: 0, limit: 200, enableTotalRecordCount: true,
        )).thenAnswer((_) async {
          abrufe.add('Sammlungssuche');
          return {'Items': []};
        });
        when(() => items.getItems(parentId: 'BoxSet', startIndex: 0,
          limit: any(named: 'limit'), fields: 'PrimaryImageAspectRatio,BasicSyncInfo,People',
        )).thenAnswer((_) async => {'Items': [serie], 'TotalRecordCount': 1});
        when(() => items.getItems(parentId: 'BoxSet', fields: 'ProviderIds')).thenAnswer((_) async {
          abrufe.add('Seerr');
          return {'Items': []};
        });
        when(() => items.getItems(parentId: 'BoxSet', limit: any(named: 'limit'),
          fields: 'BasicSyncInfo',
        )).thenAnswer((_) async {
          abrufe.add('Index');
          return {'Items': [serie]};
        });
        when(() => items.getEpisodes('s')).thenAnswer((_) async {
          abrufe.add('Folgen');
          return {'Items': [{'Id': 'e', 'Type': 'Episode'}]};
        });
        when(() => items.getSpecialFeatures('Movie')).thenAnswer((_) async {
          abrufe.add('Extras');
          return [];
        });
        for (final typ in ['Movie', 'BoxSet']) {
          when(() => plugins.seerrAvailable).thenReturn(typ == 'BoxSet');
          when(() => items.getItem(typ, mediaSourceId: any(named: 'mediaSourceId')))
              .thenAnswer((_) async => {'Id': typ, 'Type': typ});
          final tmdb = TmdbRepository(client);
          final vm = ItemDetailViewModel(itemId: typ, client: client,
              mutations: ItemMutationRepository(client),
              mdbListRepository: MdbListRepository(client, tmdb), tmdbRepository: tmdb);
          addTearDown(vm.dispose);
          await vm.load();
          await pumpEventQueue();
          expect(vm.actionsSettled, isTrue);
          if (typ == 'BoxSet') expect(vm.collectionItems.map((i) => i.id), ['s']);
        }
        expect(abrufe, unorderedEquals(aimflix ? <String>[] :
            ['Sammlungssuche', 'Extras', 'Index', 'Folgen', 'Seerr']));
      });
    }

    const film = {
      'ProductionYear': 2026,
      'RunTimeTicks': 125 * 600000000,
      'UserData': {'PlaybackPositionTicks': 20 * 600000000},
    };

    Map<String, dynamic> episode(int season) => {
      'Id': 's${season}e1',
      'Name': 'Auftakt $season',
      'Type': 'Episode',
      'ParentIndexNumber': season,
      'IndexNumber': 1,
    };

    const tracks = [
      {'Type': 'Video', 'Index': 0, 'Codec': 'hevc'},
      {'Type': 'Audio', 'Index': 1, 'Language': 'jpn', 'DisplayTitle': 'AAC'},
      {'Type': 'Subtitle', 'Index': 2, 'Language': 'deu'},
    ];

    List<String?> metadata(WidgetTester tester) => tester.widgetList<Text>(
      find.descendant(
        of: find.ancestor(of: find.text('2026'), matching: find.byType(Wrap)).first,
        matching: find.byType(Text),
      ),
    ).map((text) => text.data).toList();

    for (final type in ['Series', 'Season']) {
      testWidgets('$type zeigt weder Folgenlaufzeit noch Endzeit', (tester) async {
        await show(tester, {
          ...film,
          'Type': type,
          'MediaSources': [
            {'Id': 'hd', 'RunTimeTicks': 45 * 600000000},
          ],
        });
        expect(metadata(tester), ['2026']);
      });

      testWidgets('$type überspringt die Spuren und fokussiert direkt die Folgen', (tester) async {
        final result = {'Items': [episode(1)]};
        when(() => items.getEpisodes('film', fields: any(named: 'fields')))
            .thenAnswer((_) async => result);
        when(() => items.getEpisodes('serie', seasonId: 'film', fields: any(named: 'fields')))
            .thenAnswer((_) async => result);
        await show(tester, {
          'Type': type,
          if (type == 'Season') 'SeriesId': 'serie',
          'MediaStreams': tracks,
        });
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.translate), findsNothing);
        for (final text in ['Video', 'Audio', 'Untertitel', 'Japanisch']) {
          expect(find.text(text), findsNothing);
        }
        expect(play.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<NouveauEpisodesSection>(),
          isNotNull,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        final whiteFocusBorder = find.byWidgetPredicate((widget) {
          if (widget is! Container) return false;
          final decoration = widget.decoration;
          final border = decoration is BoxDecoration ? decoration.border : null;
          return border is Border && border.top.color == Colors.white &&
              border.top.width == aimflixThemeSpec.borders.focusBorder.width;
        });
        expect(find.descendant(
          of: find.byType(NouveauEpisodesSection),
          matching: whiteFocusBorder,
        ), findsWidgets);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        expect(play.hasPrimaryFocus, isTrue);
      });
    }

    for (final type in ['Movie', 'Episode', 'Video', 'MusicVideo']) {
      testWidgets('$type zeigt Tonsprach- und Spurzeilen', (tester) async {
        await show(tester, {'Type': type, 'MediaStreams': tracks});
        expect(find.byIcon(Icons.translate), findsOneWidget);
        for (final text in ['Japanisch', 'Video', 'Audio', 'Untertitel']) {
          expect(find.text(text), findsOneWidget);
        }
      });
    }

    testWidgets('ein Film ohne Besetzung oder ähnliche Titel endet am Kopf', (tester) async {
      await show(tester, {
        'MediaStreams': [
          {'Type': 'Audio', 'Index': 1, 'Language': 'jpn', 'DisplayTitle': 'AAC'},
        ],
      });
      expect(find.text('Japanisch'), findsOneWidget);
      expect(find.byType(NouveauSeasonSelector), findsNothing);
      expect(find.byType(NouveauEpisodesSection), findsNothing);
      expect(find.byType(NouveauPeopleSection), findsNothing);
      expect(find.byType(NouveauDiscoverySection), findsNothing);
    });

    testWidgets('Ohne Tonspur steht in der Audiozeile ein Gedankenstrich', (tester) async {
      await show(tester, {});
      final zeile = find.ancestor(of: find.text('Audio'), matching: find.byType(Row)).first;
      expect(find.descendant(of: zeile, matching: find.text('–')), findsOneWidget);
    });

    testWidgets('Aktionsknopf und Spurzeile zeichnen denselben Fokusrahmen', (tester) async {
      await show(tester, {'MediaStreams': tracks});
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(play.hasPrimaryFocus, isFalse);
      final aktionen = find.byType(DetailActionButtons);
      final rahmen = find.ancestor(of: aktionen, matching: find.byType(CustomPaint)).first;
      final canvas = _RahmenCanvas();
      tester.widget<CustomPaint>(rahmen).foregroundPainter!.paint(canvas, tester.getSize(rahmen));
      expect(canvas.rahmen, aimflixThemeSpec.borders.focusBorder);
      final knopf = FocusManager.instance.primaryFocus!.rect;
      expect(canvas.bereich!.shift(tester.getTopLeft(rahmen)).center.dx, closeTo(knopf.center.dx, 1));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final spur = Focus.of(tester.element(find.text('Untertitel')));
      expect(spur.hasPrimaryFocus, isTrue);
      expect(find.descendant(of: find.byWidget(spur.context!.widget),
        matching: find.byWidgetPredicate((w) {
          final deko = w is Container ? w.decoration : null;
          final rand = deko is BoxDecoration ? deko.border : null;
          return rand is Border && rand.top == canvas.rahmen;
        }),
      ), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<DetailActionButtons>(), isNotNull);
    });

    testWidgets('Folgen zeigen Gesehen-Haken und Fortschritt in Akzentfarbe bei weißem Fokus', (tester) async {
      when(() => items.getSeasons('film', fields: any(named: 'fields')))
          .thenAnswer((_) async => {
            'Items': [
              for (final number in [1, 2])
                {'Id': 's$number', 'Type': 'Season', 'IndexNumber': number, 'Name': 'Staffel $number'},
            ],
          });
      when(() => items.getEpisodes('film', fields: any(named: 'fields')))
          .thenAnswer((_) async => {
            'Items': [
              {...episode(1), 'UserData': {'Played': true}},
              {...episode(2), 'UserData': {'PlayedPercentage': 45.0}},
            ],
          });
      await show(tester, {'Type': 'Series'});
      await tester.pumpAndSettle();
      final gesehen = tester.widget<Container>(find.byKey(const ValueKey('watched')));
      expect((gesehen.decoration as BoxDecoration).color, aimflixThemeSpec.colors.accent);
      final haken = tester.widget<Icon>(find.descendant(
        of: find.byKey(const ValueKey('watched')), matching: find.byIcon(Icons.check_rounded),
      ));
      expect(haken.color, aimflixThemeSpec.colors.onAccent);
      final fortschritt = tester.widget<LinearProgressIndicator>(find.descendant(
        of: find.byType(NouveauEpisodesSection), matching: find.byType(LinearProgressIndicator),
      ));
      expect(fortschritt.color, aimflixThemeSpec.colors.accent);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.descendant(
        of: find.byType(NouveauSeasonSelector),
        matching: find.byWidgetPredicate((w) {
          final deko = w is Container ? w.decoration : null;
          final rand = deko is BoxDecoration ? deko.border : null;
          return rand is Border && rand.top == aimflixThemeSpec.borders.focusBorder;
        }),
      ), findsOneWidget);
    });

    testWidgets('eine Serie lädt die Folgen beider Staffeln für den Selektor', (tester) async {
      when(() => items.getSeasons('film', fields: any(named: 'fields')))
          .thenAnswer((_) async => {
            'Items': [
              for (final number in [1, 2])
                {'Id': 's$number', 'Type': 'Season', 'IndexNumber': number, 'Name': 'Staffel $number'},
            ],
          });
      when(() => items.getEpisodes('film', fields: any(named: 'fields')))
          .thenAnswer((_) async => {'Items': [episode(1), episode(2)]});
      await show(tester, {'Type': 'Series'});
      await tester.pumpAndSettle();
      expect(tester.widget<NouveauSeasonSelector>(find.byType(NouveauSeasonSelector))
          .seasonNumbers, [1, 2]);
      expect(find.text('Staffel 2'), findsOneWidget);
      expect(find.textContaining('Auftakt 1'), findsWidgets);
      expect(find.textContaining('Auftakt 2'), findsWidgets);
    });

    testWidgets('nach einem Ladefehler versucht der nächste Aufbau die Serienfolgen erneut', (tester) async {
      final first = Completer<Map<String, dynamic>>();
      var requests = 0;
      when(() => items.getEpisodes('film', fields: any(named: 'fields')))
          .thenAnswer((_) async {
        requests++;
        if (requests == 1) return first.future;
        return {'Items': [episode(1)]};
      });
      await show(tester, {'Type': 'Series'});
      final sections = tester.element(find.byType(AimflixDetailAbschnitte));
      sections.markNeedsBuild();
      await tester.pump();
      expect(requests, 1);
      first.completeError(StateError('Folgen nicht verfügbar'));
      await tester.pump();
      sections.markNeedsBuild();
      await tester.pumpAndSettle();
      expect(find.textContaining('Auftakt 1'), findsWidgets);
      expect(requests, 2);
    });

    testWidgets('von der letzten Spur gelangt der Fokus zur Regie und zurück', (tester) async {
      await show(tester, {
        'People': [{'Id': 'director', 'Name': 'Ada', 'Type': 'Director'}],
        'MediaStreams': [
          {'Type': 'Subtitle', 'Index': 1, 'Language': 'deu', 'DisplayTitle': 'Deutsch'},
        ],
      });
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      await press(LogicalKeyboardKey.arrowDown);
      final subtitle = Focus.of(tester.element(find.text('Untertitel')));
      expect(subtitle.hasPrimaryFocus, isTrue);
      await press(LogicalKeyboardKey.arrowDown);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<NouveauPeopleSection>(),
        isNotNull,
      );
      await press(LogicalKeyboardKey.arrowUp);
      expect(subtitle.hasPrimaryFocus, isTrue);
    });

    for (final type in ['Season', 'Episode']) {
      testWidgets('$type zeigt nur die Folgen der aktuellen Staffel', (tester) async {
        final seasonId = type == 'Season' ? 'film' : 'staffel2';
        final images = client.imageApi;
        when(() => images.getPrimaryImageUrl('s2e1', maxWidth: any(named: 'maxWidth'), tag: 'folge'))
            .thenReturn(File('assets/images/splash.png').absolute.path);
        when(() => items.getEpisodes('serie', seasonId: seasonId, fields: any(named: 'fields')))
            .thenAnswer((_) async => {'Items': [
              {...episode(2), if (type == 'Episode') 'ImageTags': {'Primary': 'folge'}},
            ]});
        when(() => items.getEpisodes('serie', fields: any(named: 'fields')))
            .thenAnswer((_) async => {'Items': [episode(1), episode(2)]});
        await show(tester, {
          'Type': type, 'SeriesId': 'serie', 'SeasonId': seasonId, 'ParentIndexNumber': 2,
        });
        await tester.pumpAndSettle();
        expect(find.byType(NouveauSeasonSelector), findsNothing);
        expect(find.textContaining('Auftakt 2'), findsWidgets);
        expect(find.textContaining('Auftakt 1'), findsNothing);
        if (type == 'Episode') {
          tester.view.devicePixelRatio = 2;
          tester.view.physicalSize = const Size(2560, 1440);
          await tester.pumpAndSettle();
          verify(() => images.getPrimaryImageUrl('s2e1', maxWidth: 720, tag: 'folge'))
              .called(greaterThan(0));
        }
      });
    }

    testWidgets('Runter und Hoch verbinden Kopf, Besetzung und Ähnliches', (tester) async {
      await prefs.set(UserPreferences.recommendationSystemSource, RecommendationSystemSource.server);
      when(() => items.getSimilarItems('film', limit: any(named: 'limit'), bypass: 'moonfin'))
          .thenAnswer((_) async => {
            'Items': [{'Id': 'film2', 'Name': 'Die Rückkehr', 'Type': 'Movie'}],
          });
      await show(tester, {
        'People': [{'Id': 'person', 'Name': 'Ada', 'Type': 'Actor'}],
      });
      bool focusedInside<T extends Widget>() => FocusManager
          .instance.primaryFocus?.context?.findAncestorWidgetOfExactType<T>() != null;
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      expect(play.hasPrimaryFocus, isTrue);
      await press(LogicalKeyboardKey.arrowDown);
      expect(focusedInside<NouveauPeopleSection>(), isTrue);
      await press(LogicalKeyboardKey.arrowDown);
      expect(focusedInside<NouveauDiscoverySection>(), isTrue);
      expect(tester.getRect(find.byType(NouveauDiscoverySection)).bottom, lessThanOrEqualTo(721));
      await press(LogicalKeyboardKey.arrowUp);
      expect(focusedInside<NouveauPeopleSection>(), isTrue);
      await press(LogicalKeyboardKey.arrowUp);
      expect(play.hasPrimaryFocus, isTrue);
    });

    testWidgets('die TV-Einstellung blendet Ähnliches auch bei vorhandenen Treffern aus', (tester) async {
      await prefs.set(UserPreferences.recommendationSystemSource, RecommendationSystemSource.server);
      await prefs.set(UserPreferences.hiddenDetailSectionsTv, 'moreLikeThis');
      when(() => items.getSimilarItems('film', limit: any(named: 'limit'), bypass: 'moonfin'))
          .thenAnswer((_) async => {
            'Items': [{'Id': 'film2', 'Name': 'Die Rückkehr', 'Type': 'Movie'}],
          });
      await show(tester, {});
      final vm = tester.widget<AimflixDetailContent>(find.byType(AimflixDetailContent)).viewModel;
      expect(vm.similar.single.id, 'film2');
      expect(find.byType(NouveauDiscoverySection), findsNothing);
    });

    testWidgets('Schalter für Besetzung und Crew blenden Personen gezielt aus', (tester) async {
      const people = [
        {'Id': 'actor', 'Name': 'Ada', 'Type': 'Actor'},
        {'Id': 'director', 'Name': 'Bea', 'Type': 'Director'},
        {'Id': 'writer', 'Name': 'Carl', 'Type': 'Writer'},
      ];

      await prefs.set(UserPreferences.hiddenDetailSectionsTv, 'cast');
      await show(tester, {'People': people});
      var section = tester.widget<NouveauPeopleSection>(find.byType(NouveauPeopleSection));
      expect(section.actors, isEmpty);
      expect(section.directors, hasLength(1));
      expect(section.writers, hasLength(1));
      expect(find.text('Ada'), findsNothing);
      expect(find.text('Bea'), findsOneWidget);
      expect(find.text('Carl'), findsOneWidget);

      await prefs.set(UserPreferences.hiddenDetailSectionsTv, 'crew');
      await show(tester, {'People': people});
      section = tester.widget<NouveauPeopleSection>(find.byType(NouveauPeopleSection));
      expect(section.actors, hasLength(1));
      expect(section.directors, isEmpty);
      expect(section.writers, isEmpty);
      expect(find.text('Ada'), findsOneWidget);
      expect(find.text('Bea'), findsNothing);
      expect(find.text('Carl'), findsNothing);

      await prefs.set(UserPreferences.hiddenDetailSectionsTv, 'cast,crew');
      await show(tester, {'People': people});
      expect(find.byType(NouveauPeopleSection), findsNothing);
    });

    testWidgets('Film mit Abschied-Eintrag zeigt den Hinweis unter den Angaben', (tester) async {
      final liste = Completer<Map<String, String>>();
      await show(tester, film, abschiedLaden: (_) => liste.future);
      expect(find.text('Der Aufbruch'), findsOneWidget);
      expect(find.textContaining('Verlässt aimflix'), findsNothing);
      liste.complete({'FI-LM': '2026-12-28'});
      await tester.pump();
      await tester.pump();
      final hinweis = find.text('Verlässt aimflix am 28.12.');
      expect(tester.getTopLeft(hinweis).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(find.text('2026')).dy));
    });

    for (final typ in ['Movie', 'Series']) {
      testWidgets('ohne Eintrag und bei Serien kein Hinweis ($typ)', (tester) async {
        var abrufe = 0;
        if (typ == 'Series') {
          when(() => items.getEpisodes('film', fields: any(named: 'fields')))
              .thenAnswer((_) async => {'Items': []});
        }
        await show(tester, {'Type': typ}, abschiedLaden: (_) async {
          abrufe++;
          return {if (typ == 'Series') 'film': '2026-12-28'};
        });
        expect(find.textContaining('Verlässt aimflix'), findsNothing);
        expect(abrufe, typ == 'Movie' ? 1 : 0);
      });
    }

    testWidgets('Angaben und Endzeit verwenden die Restlaufzeit', (tester) async {
      await show(tester, {...film, 'OfficialRating': 'FSK-18', 'CommunityRating': 6.7});
      expect(metadata(tester), [
        '2026', '·', '2 Std. 5 Min.', '·', 'FSK-18', '·', '6,7', '·', 'Endet um 20:57',
      ]);
      expect(find.byIcon(Icons.star), findsOneWidget);
    });

    testWidgets('fehlende Freigabe und Bewertung lassen keine Trenner übrig', (tester) async {
      await show(tester, film);
      expect(metadata(tester), ['2026', '·', '2 Std. 5 Min.', '·', 'Endet um 20:57']);
    });

    testWidgets('Endzeit folgt dem 24-Stunden-Schalter', (tester) async {
      await prefs.set(UserPreferences.use24HourClock, false);
      await show(tester, film);
      expect(find.text('Endet um 8:57 PM'), findsOneWidget);

      await prefs.set(UserPreferences.use24HourClock, true);
      await show(tester, film);
      expect(find.text('Endet um 20:57'), findsOneWidget);
    });

    testWidgets('Laufzeit und Endzeit folgen der ausgewählten Filmfassung', (tester) async {
      await show(tester, {
        ...film,
        'MediaSources': [
          {'Id': 'hd', 'RunTimeTicks': 100 * 600000000},
          {'Id': 'uhd', 'RunTimeTicks': 140 * 600000000},
        ],
      }, selectedSource: 'uhd');
      expect(metadata(tester), ['2026', '·', '2 Std. 20 Min.', '·', 'Endet um 21:12']);
    });

    testWidgets('nur die Endzeit tickt zur vollen Minute und nur auf der aktuellen Route', (tester) async {
      final clock = tester.binding.clock;
      final start = clock.now();
      final at = DateTime(2026, 11, 29, 19, 12, 59, 250);
      await show(tester, film, now: () => at.add(clock.now().difference(start)));
      final sections = find.byType(AimflixDetailAbschnitte);
      final beforeTick = tester.widget(sections);
      // show hat seit dem ersten Frame bereits 500 ms vorgespult.
      await tester.pump(const Duration(milliseconds: 249));
      expect(find.text('Endet um 20:57'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('Endet um 20:58'), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('Endet um 20:59'), findsOneWidget);
      expect(tester.widget(sections), same(beforeTick));

      final navigator = Navigator.of(tester.element(sections));
      unawaited(navigator.push<void>(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(),
      )));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('Endet um 20:59', skipOffstage: false), findsOneWidget);
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Endet um 21:00'), findsOneWidget);
    });

    testWidgets('die Endzeit pausiert im Hintergrund und holt bei Rückkehr auf', (tester) async {
      addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final clock = tester.binding.clock;
      final start = clock.now();
      final at = DateTime(2026, 11, 29, 19, 12, 59, 250);
      await show(tester, film, now: () => at.add(clock.now().difference(start)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Endet um 20:58'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(minutes: 2));
      expect(find.text('Endet um 20:58'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('Endet um 21:00'), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('Endet um 21:01'), findsOneWidget);
    });

    for (final hasSeriesPoster in [true, false]) {
      final posterId = hasSeriesPoster ? 'serie' : 'film';
      final tag = hasSeriesPoster ? 'plakat' : 'standbild';
      testWidgets('Folgenplakat verwendet Bild $tag von $posterId', (tester) async {
        final images = client.imageApi;
        when(() => images.getPrimaryImageUrl(
          any(), maxWidth: any(named: 'maxWidth'), tag: any(named: 'tag'),
        )).thenAnswer((call) =>
            '/poster/${call.positionalArguments.first}/${call.namedArguments[#tag]}');
        await show(tester, {
          'Type': 'Episode',
          'SeriesId': 'serie',
          if (hasSeriesPoster) 'SeriesPrimaryImageTag': 'plakat',
          'ImageTags': {'Primary': 'standbild'},
        });
        final poster = find.descendant(
          of: find.byWidgetPredicate((w) => w is AspectRatio && w.aspectRatio == 2 / 3),
          matching: find.byType(OfflineAwareImage),
        );
        expect(tester.widget<OfflineAwareImage>(poster).imageUrl, '/poster/$posterId/$tag');
      });
    }

    testWidgets('Serienname und Folgennummer stehen über dem Folgentitel', (tester) async {
      await show(tester, {
        'Type': 'Episode',
        'SeriesName': 'Heimkehr',
        'ParentIndexNumber': 1,
        'IndexNumber': 2,
      });
      final titleTop = tester.getTopLeft(find.text('Der Aufbruch')).dy;
      for (final label in ['Heimkehr', 'S1:E2']) {
        expect(tester.getBottomLeft(find.text(label)).dy, lessThanOrEqualTo(titleTop));
      }
      for (final text in ['Der Aufbruch', 'Heimkehr']) {
        final widget = tester.widget<Text>(find.text(text));
        expect(widget.maxLines, 2);
        expect(widget.overflow, TextOverflow.ellipsis);
      }
    });

    for (final (typ, titel) in [
      ('Movie', 'Der Aufbruch'),
      ('Series', 'Der Aufbruch'),
      ('Season', 'Heimkehr – Staffel 1'),
      ('Episode', 'Heimkehr – S01E02 – Der Aufbruch'),
      ('Video', null),
      ('MusicVideo', null),
    ]) {
      testWidgets('Problem melden auf der Detailseite für $typ', (tester) async {
        if (typ == 'Series') {
          when(() => items.getEpisodes('film', fields: any<String>(named: 'fields')))
              .thenAnswer((_) async => <String, dynamic>{'Items': []});
        }
        await show(tester, {
          'Type': typ,
          if (typ == 'Season' || typ == 'Episode') 'SeriesName': 'Heimkehr',
          if (typ == 'Season') 'Name': 'Staffel 1',
          if (typ == 'Episode') ...{'ParentIndexNumber': 1, 'IndexNumber': 2},
        });
        final flagge = find.byIcon(Icons.flag_outlined);
        if (titel == null) {
          expect(flagge, findsNothing);
          return;
        }
        final fokus = Focus.of(tester.element(flagge));
        fokus.requestFocus();
        await tester.pumpAndSettle();
        expect(fokus.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
        expect(find.text('Deine Meldungen'), findsOneWidget);
        final feld = tester.widget<CustomTVTextField>(find.byType(CustomTVTextField).first);
        expect(feld.controller.text, titel);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(fokus.hasPrimaryFocus, isTrue);
      });
    }

    testWidgets('Abspielen erhält den Startfokus', (tester) async {
      await show(tester, {});
      expect(find.byType(DetailActionButtons), findsOneWidget);
      expect(play.hasPrimaryFocus, isTrue);
      expect(Focus.of(tester.element(find.text('Abspielen'))), same(play));
    });

    testWidgets('Pfeil runter und OK öffnen die Audiospurwahl', (tester) async {
      await prefs.set(UserPreferences.preferDefaultAudioTrack, true);
      await show(tester, {
        'MediaStreams': [
          {
            'Type': 'Audio', 'Index': 1, 'Language': 'eng',
            'DisplayTitle': 'English 5.1', 'IsDefault': true,
          },
          {
            'Type': 'Audio', 'Index': 2, 'Language': 'deu',
            'DisplayTitle': 'Deutsch Stereo',
          },
          {
            'Type': 'Subtitle', 'Index': 3, 'Language': 'eng',
            'DisplayTitle': 'English SDH',
          },
        ],
      });
      expect(find.text('Englisch'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(Focus.of(tester.element(find.text('Audio'))).hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Audiospur'), findsOneWidget);
      expect(find.descendant(
        of: find.byType(Dialog),
        matching: find.byWidgetPredicate((w) => w is Container && w.foregroundDecoration == aimflixFokusrahmen),
      ), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Deutsch Stereo'), findsOneWidget);
      expect(find.text('Deutsch'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Untertitelspur'), findsOneWidget);
    });

    testWidgets('das Plakat sitzt neben dem Titel und die gewählte Version liefert das Video', (tester) async {
      await show(tester, {
        'Overview': 'Eine Reise beginnt.',
        'MediaSources': [
          {
            'Id': 'hd', 'Name': 'HD',
            'MediaStreams': [{'Type': 'Video', 'Codec': 'h264'}],
          },
          {
            'Id': 'uhd', 'Name': 'UHD',
            'MediaStreams': [{'Type': 'Video', 'Codec': 'hevc'}],
          },
        ],
      }, selectedSource: 'uhd');
      final poster = tester.getRect(find.byWidgetPredicate(
        (widget) => widget is AspectRatio && widget.aspectRatio == 2 / 3,
      ));
      final title = tester.getTopLeft(find.text('Der Aufbruch'));
      expect(poster.width, 320);
      expect(poster.height, 480);
      expect(poster.top, title.dy);
      expect(poster.right, lessThan(title.dx));
      expect(find.text('HEVC'), findsOneWidget);
      expect(find.text('H264'), findsNothing);
      expect(find.text('Version'), findsOneWidget);
      final overview = tester.widget<Text>(find.text('Eine Reise beginnt.'));
      expect(overview.maxLines, 6);
      expect(overview.overflow, TextOverflow.ellipsis);
    });

    testWidgets('links von Version erhält der benachbarte Aktionsknopf den Fokus', (tester) async {
      var leiste = 0;
      NavigationLayout.focusNavbarNotifier.value = () { leiste++; };
      addTearDown(() => NavigationLayout.focusNavbarNotifier.value = null);
      await show(tester, {
        'MediaSources': [
          {'Id': 'hd', 'Name': 'HD'},
          {'Id': 'uhd', 'Name': 'UHD'},
        ],
      });
      final version = Focus.of(tester.element(find.text('Version')));
      version.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(play.hasPrimaryFocus, isFalse);
      expect(FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<DetailActionButtons>(), isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(version.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(leiste, 1);
    });

    testWidgets('ohne Overview endet die Textspalte an den Spuren', (tester) async {
      await show(tester, {'Overview': '   '});
      final column = tester.widget<Column>(find.ancestor(
        of: find.text('Der Aufbruch'), matching: find.byType(Column),
      ).first);
      expect(find.descendant(
        of: find.byWidget(column.children.last), matching: find.text('Untertitel'),
      ), findsOneWidget);
    });
  });
}
