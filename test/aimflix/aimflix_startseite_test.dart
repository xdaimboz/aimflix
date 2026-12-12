import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_featured.dart';
import 'package:moonfin/aimflix/aimflix_reihen_lader.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/models/home_row.dart';
import 'package:moonfin/data/repositories/multi_server_repository.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/services/user_data_sync.dart';
import 'package:moonfin/data/viewmodels/media_bar_view_model.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/home/home_view_model.dart';
import 'package:moonfin_design/moonfin_design.dart' show ThemeRegistry;
import 'package:server_core/server_core.dart';

class _Client extends Fake implements MediaServerClient {
  @override
  String get userId => 'user';
}

class _Quelle extends Fake implements RowDataSource {}
class _Prefs extends Fake implements UserPreferences {}
class _MediaBar extends Fake implements MediaBarViewModel {}
class _Server extends Fake implements MultiServerRepository {}

void main() {
  test('Home lässt Moonfins Hintergrundschichten und Vollbildabruf bei aimflix aus', () {
    final home = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    expect(home, matches(RegExp(
      r'if \(!aimflixThemeAktiv\) \.\.\.\[\s*if \(backdropStyle[^\]]*'
      r'HomeBackdrop\([^\]]*const HomeGradientScrim\(\),\s*\]',
    )));
    expect(home, isNot(contains('pinTopToolbar:')));
    expect(home, isNot(contains('aimflixHomeScroll')));
    expect(home, matches(RegExp(
      r'if \(aimflixThemeAktiv\) return;\s*_backgroundService\.setBackground\(',
    )));
  });

  test('Home zeigt bei aimflix keine Zahl ungesehener Folgen', () {
    final home = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    expect(home, contains(
      'final hideUnwatchedCount = aimflixThemeAktiv || '
      'prefs.get(UserPreferences.hideHomeUnwatchedCount);',
    ));
    expect(home, contains('unplayedCount: hideUnwatchedCount ? null : item.unplayedItemCount,'));
  });

  test('Sammlungen folgen den Home-Reihen, Watch Party bleibt vorn', () {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
    addTearDown(() {
      ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
      ThemeRegistry.removeStoreTheme('aimflix');
    });
    final vm = HomeViewModel(
      dataSource: _Quelle(),
      prefs: _Prefs(),
      client: _Client(),
      mediaBarViewModel: _MediaBar(),
      multiServerRepo: _Server(),
    );
    addTearDown(vm.dispose);
    const basis = HomeRow(id: 'resume', title: '', rowType: HomeRowType.resume);
    const box = HomeRow(
      id: 'aimflix-Pixar',
      title: 'Pixar',
      rowType: HomeRowType.collections,
    );
    const party = HomeRow(
      id: 'party',
      title: '',
      rowType: HomeRowType.watchParties,
    );
    vm.setRowsForTesting([basis]);
    var meldungen = 0;
    vm.addListener(() => meldungen++);
    vm.setAimflixRows([box]);
    expect(meldungen, 1);
    expect(vm.rows, [basis, box]);
    vm.setWatchPartyRow(party);
    expect(vm.rows, [party, basis, box]);
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    expect(vm.rows, [party, basis]);
    ThemeRegistry.setActiveById('aimflix');
    expect(vm.rows, [party, basis, box]);
    vm.setAimflixRows(const []);
    expect(vm.rows, [party, basis]);
  });

  for (final mitTiteln in [true, false]) {
    test(mitTiteln ? 'Neu für dich steht als erste Reihe vor Moonfins Reihen' : 'ohne Titel keine Reihe', () async {
      ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
      ThemeRegistry.setActiveById('aimflix');
      addTearDown(() {
        ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
        ThemeRegistry.removeStoreTheme('aimflix');
      });
      final vm = HomeViewModel(dataSource: _Quelle(), prefs: _Prefs(), client: _Client(),
        mediaBarViewModel: _MediaBar(), multiServerRepo: _Server());
      addTearDown(vm.dispose);
      const basis = HomeRow(id: 'resume', title: 'Fortsetzen', rowType: HomeRowType.resume);
      const party = HomeRow(id: 'party', title: 'Party', rowType: HomeRowType.watchParties);
      vm.setRowsForTesting([basis]);
      vm.aimflixStart.wechsleSitzung('server|user');
      await vm.aimflixStart.laden(ladeBanner: () async => null, ladeReihen: () async => null,
        nochAktuell: () => true, ladeNeuFuerDich: () async => [
          if (mitTiteln) const AggregatedItem(id: 'film', serverId: 's', rawData: {}),
        ]);
      expect(vm.rows.map((r) => r.title), [if (mitTiteln) 'Neu für dich', 'Fortsetzen']);
      vm.setWatchPartyRow(party);
      expect(vm.rows.map((r) => r.title), ['Party', if (mitTiteln) 'Neu für dich', 'Fortsetzen']);
      ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
      expect(vm.rows, [party, basis]);
    });
  }

  group('Laden der Startseite', () {
    const banner = AimflixBanner(
      titel: [AimflixBannerTitel(id: 'film', name: 'Film')], autoplay: false,
    );
    const daten = AimflixStartDaten(
      reihen: [HomeRow(id: 'r', title: 'Pixar', rowType: HomeRowType.collections)],
      kacheln: [AimflixKachel(
        marke: 'Pixar', sammlungId: 'r', logoUrl: null, farben: [], weiss: true,
      )],
    );
    late AimflixStartSpeicher start;
    late List<HomeRow> reihen;
    late DateTime jetzt;
    late int bannerAufrufe;
    late int reihenAufrufe;
    Future<void> laden({bool erzwingen = false}) => start.laden(
      erzwingen: erzwingen,
      nochAktuell: () => true,
      ladeBanner: () async {
        bannerAufrufe++;
        return banner;
      },
      ladeReihen: () async {
        reihenAufrufe++;
        return daten;
      },
    );
    setUp(() async {
      jetzt = DateTime.utc(2026);
      bannerAufrufe = 0;
      reihenAufrufe = 0;
      start = AimflixStartSpeicher((wert) => reihen = wert, () {}, jetzt: () => jetzt);
      start.wechsleSitzung('server|user|profil');
      await laden();
    });
    tearDown(() => start.dispose());

    test('Featured erscheint auch bei ausstehender Sammlungsantwort', () async {
      start.wechsleSitzung('andererServer|user|profil');
      final featured = Completer<AimflixBanner?>();
      final sammlungen = Completer<AimflixStartDaten>();
      final lauf = start.laden(
        ladeBanner: () => featured.future,
        ladeReihen: () => sammlungen.future,
        nochAktuell: () => true,
      );
      featured.complete(banner);
      await Future<void>.delayed(Duration.zero);
      expect(start.banner.value, same(banner));
      expect(start.laedt, isTrue);
      expect(reihen, isEmpty);
      sammlungen.complete(daten);
      await lauf;
      expect(start.laedt, isFalse);
      expect(reihen, same(daten.reihen));
    });

    test('Sanfter Reload behält alle Daten bis einschließlich Minute zehn', () async {
      start.wechsleSitzung('server|user|profil');
      jetzt = jetzt.add(const Duration(minutes: 10));
      await laden();
      expect([bannerAufrufe, reihenAufrufe], [1, 1]);
      expect(start.banner.value, same(banner));
      expect(start.kacheln.value, same(daten.kacheln));
      expect(reihen, same(daten.reihen));
      jetzt = jetzt.add(const Duration(seconds: 1));
      await laden();
      expect([bannerAufrufe, reihenAufrufe], [2, 2]);
    });

    test('Erzwungenes Laden umgeht die Drossel, der nächste sanfte Abruf wartet', () async {
      await laden(erzwingen: true);
      await laden();
      expect([bannerAufrufe, reihenAufrufe], [2, 2]);
    });

    test('Späte Antworten verdrängen einen neueren erzwungenen Abruf nicht', () async {
      final alt = Completer<AimflixStartDaten?>();
      final alterLauf = start.laden(erzwingen: true, nochAktuell: () => true,
          ladeBanner: () async => null, ladeReihen: () => alt.future);
      await laden(erzwingen: true);
      alt.complete(const AimflixStartDaten(reihen: [], kacheln: []));
      await alterLauf;
      expect(reihen, same(daten.reihen));
      await laden();
      expect(reihenAufrufe, 2);
    });

    test('Ausgefallenes Banner behält das alte und drosselt nicht, leeres Banner leert und drosselt', () async {
      final vorher = reihenAufrufe;
      await start.laden(
        erzwingen: true, nochAktuell: () => true,
        ladeBanner: () async => null, ladeReihen: () async => daten,
      );
      expect(start.banner.value, same(banner));
      await laden();
      expect(reihenAufrufe, vorher + 1);

      await start.laden(
        erzwingen: true, nochAktuell: () => true,
        ladeBanner: () async => const AimflixBanner(titel: [], autoplay: false),
        ladeReihen: () async => daten,
      );
      expect(start.banner.value, isNull);
      final nachLeer = reihenAufrufe;
      await laden();
      expect(reihenAufrufe, nachLeer);
    });

    test('Gesehen und Favorit ändern nur den betroffenen Titel ohne Reihenabruf', () async {
      const zweiter = AggregatedItem(id: 'b', serverId: 'server', rawData: {});
      final mitTiteln = AimflixStartDaten(reihen: [
        daten.reihen.first.copyWith(items: const [
          AggregatedItem(id: 'a', serverId: 'server', rawData: {}), zweiter,
        ]),
      ], kacheln: []);
      addTearDown(userDataSync.reset);
      var abrufe = 0;
      await start.laden(erzwingen: true, nochAktuell: () => true,
          ladeBanner: () async => banner, ladeReihen: () async { abrufe++; return mitTiteln; });
      userDataSync.publish('a', {'Played': true, 'IsFavorite': true});
      expect(reihen.single.items.first.isPlayed, isTrue);
      expect(reihen.single.items.first.isFavorite, isTrue);
      expect(reihen.single.items.last, same(zweiter));
      expect(abrufe, 1);
    });

    test('Sitzungswechsel leert sofort und verwirft die laufenden Antworten', () async {
      jetzt = jetzt.add(const Duration(minutes: 11));
      final featured = Completer<AimflixBanner?>();
      final sammlungen = Completer<AimflixStartDaten>();
      final alt = start.laden(
        ladeBanner: () => featured.future, ladeReihen: () => sammlungen.future,
        nochAktuell: () => true,
      );
      await laden();
      expect([bannerAufrufe, reihenAufrufe], [1, 1]);
      expect(start.banner.value, same(banner));
      expect(start.kacheln.value, same(daten.kacheln));
      expect(reihen, same(daten.reihen));
      start.wechsleSitzung('server|user|anderesProfil');
      expect(start.banner.value, isNull);
      expect(start.kacheln.value, isEmpty);
      expect(reihen, isEmpty);
      featured.complete(banner);
      sammlungen.complete(daten);
      await alt;
      expect(start.banner.value, isNull);
      expect(start.kacheln.value, isEmpty);
      expect(reihen, isEmpty);
      await laden();
      expect([bannerAufrufe, reihenAufrufe], [2, 2]);
    });

    test('Fehler behalten vorhandene Daten und erlauben einen neuen Versuch', () async {
      jetzt = jetzt.add(const Duration(minutes: 11));
      for (final teilfehler in [false, true]) {
        await start.laden(
          ladeBanner: () async => null,
          ladeReihen: () async {
            if (!teilfehler) throw StateError('Sammlungen offline');
            return const AimflixStartDaten(reihen: [], kacheln: [], vollstaendig: false);
          },
          nochAktuell: () => true,
        );
        expect(start.laedt, isFalse);
        expect(start.banner.value, same(banner));
        expect(start.kacheln.value, same(daten.kacheln));
        expect(reihen, same(daten.reihen));
      }
      await laden();
      expect([bannerAufrufe, reihenAufrufe], [2, 2]);
    });
  });

  test('Home verbindet den Speicher mit Server, Nutzer und Profil des Clients', () {
    final screen = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    final listener = screen.split('void _onAimflixHomeLoad(').last
        .split('/// Counts returns to Home').first;
    expect(listener, contains('final start = _viewModel.aimflixStart;'));
    expect(listener, contains(r"""final schluessel = '$serverId|$userId|${profilId ?? ''}|$gesperrt';"""));
    expect(listener, contains('start.wechsleSitzung(schluessel);'));
    expect(listener, contains('unawaited(start.laden('));
  });

  test('Index null baut den reaktiven Startkopf vor Moonfins Banner', () {
    final screen = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    final einbezogen = screen.split('bool _isMediaBarIncluded() {').last
        .split('if (!_isMediaBarEnabledByMode())').first;
    expect(einbezogen, contains('_aimflixHatKopf || widget.viewModel.aimflixStart.laedt'));
    final indexNull = screen.split('if (includeMediaBar && index == 0) {').last
        .split('return ValueListenableBuilder<bool>(').first;
    expect(indexNull, matches(RegExp(
      r'if \(aimflixThemeAktiv\) \{\s*return ValueListenableBuilder<AimflixBanner\?>\(',
    )));
    expect(indexNull, contains('valueListenable: widget.viewModel.aimflixStart.banner,'));
    expect(indexNull, contains('valueListenable: widget.viewModel.aimflixStart.kacheln,'));
    expect(indexNull, matches(RegExp(
      r'AimflixStartKopf\(\s*banner: banner,\s*kacheln: kacheln,\s*'
      r'abspielenFokus: _aimflixAbspielenFokus,\s*onHoch: NavigationLayout.focusNavbar,',
    )));
  });

  test('Der Startfokus bei aimflix ist unabhängig von Moonfins Bannerzustand', () {
    final screen = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    final modus = screen.split('bool _isMediaBarEnabledByMode() {').last
        .split('final mode =').first;
    expect(modus, contains('if (aimflixThemeAktiv) return false;'));
    final fokus = screen.split('void _ensureInitialHomeFocus(').last
        .split('if (mediaBarEnabled)').first;
    final vorKopf = fokus.split('if (_aimflixHatKopf)').first;
    expect(vorKopf, matches(RegExp(
      r'if \(aimflixThemeAktiv\) \{\s*(?://[^\n]*\n\s*)?'
      r'if \(_hasEverFocusedHomeContent\) \{\s*_initialFocusResolved = true;\s*return;',
    )));
    expect(vorKopf, isNot(contains('if (start.banner.value == null && start.laedt) return;')));
    expect(fokus, matches(RegExp(r'if \(_aimflixHatKopf\) \{\s*_requestMediaBarFocus\(\);')));
  });

  test('Moonfins Banner-Datenabruf endet bei aimflix vor der Inhaltsauswahl', () {
    final repository = File('lib/data/repositories/media_bar_repository.dart')
        .readAsStringSync();
    final vorInhaltsauswahl = repository
        .split('Future<MediaBarState> loadItems() async {').last
        .split('final contentType =').first;
    expect(vorInhaltsauswahl, matches(RegExp(
      r'if\s*\(\s*aimflixThemeAktiv\s*\)\s*\{?\s*return const MediaBarDisabled\(\);',
    )), reason: 'Der gemeinsame Ladeweg muss vor dem Datenabruf abbrechen.');
  });

  test('Der aimflix-Titelstrich steht vor Titel und einzeiligem Untertitel', () {
    final screen = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    final header = screen.split('Widget _buildTitledRow({').last
        .split('if (showHeaderControls)').first;
    final theme = header.indexOf('if (aimflixThemeAktiv)');
    expect(theme, greaterThanOrEqualTo(0));
    final strich = header.indexOf('Color(0xFFE50914)');
    expect(strich, greaterThan(theme));
    expect(header.substring(theme, strich), contains('width: 4,'));
    expect(header.substring(theme, strich), contains('titleMedium?.fontSize'));
    final titel = header.indexOf('title,', strich);
    expect(titel, greaterThan(strich));
    expect(header.substring(strich, titel), contains('BorderRadius.circular'));
    final untertitel = header.indexOf('aimflixUntertitel,', titel);
    expect(untertitel, greaterThan(titel));
    expect(header.substring(untertitel), contains('Colors.white60'));
  });
}
