import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/data/models/home_row.dart';
import 'package:moonfin/data/repositories/multi_server_repository.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/viewmodels/media_bar_view_model.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/home/home_view_model.dart';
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
  test('Sammlungen folgen den Home-Reihen, Watch Party bleibt vorn', () {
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
    vm.setAimflixRows(const []);
    expect(vm.rows, [party, basis]);
  });

  test('Home leert und übernimmt die gemeinsamen Kacheln mit den Reihen', () {
    final screen = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    expect(screen, matches(RegExp(
      r'aimflixKacheln\.value = const \[\];\s*'
      r'_viewModel\.setAimflixRows\(const \[\]\);',
    )));
    expect(screen, matches(RegExp(
      r'if \(!nochAktuell\(\)\) return;\s*'
      r'aimflixKacheln\.value = daten\.kacheln;\s*'
      r'_viewModel\.setAimflixRows\(daten\.reihen\);',
    )));
  });

  test('Featured lädt parallel zu den Reihen und bleibt an die Sitzung gebunden', () {
    final screen = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    final start = screen.split('void _onAimflixHomeLoad() {').last
        .split('Future<void> _ladeAimflixReihen(').first;
    expect(start, matches(RegExp(
      r'aimflixBanner\.value = null;\s*aimflixKacheln\.value = const \[\];\s*'
      r'_viewModel\.setAimflixRows\(const \[\]\);',
    )));
    expect(start, contains('if (aimflixThemeAktiv) unawaited(_ladeAimflixReihen(vorgang))'));
    final laden = screen.split('Future<void> _ladeAimflixReihen(int vorgang) async {').last;
    final featured = laden.indexOf('= aimflixBannerLaden(client).then(');
    final konfig = laden.indexOf('await AimflixReihenKonfig.laden()');
    expect(featured, greaterThanOrEqualTo(0));
    expect(konfig, greaterThan(featured));
    expect(laden.substring(featured, konfig), contains('if (nochAktuell()) aimflixBanner.value = banner;'));
  });

  test('Index null baut den reaktiven Startkopf vor Moonfins Banner', () {
    final screen = File('lib/ui/screens/home/home_screen.dart').readAsStringSync();
    final einbezogen = screen.split('bool _isMediaBarIncluded() {').last
        .split('if (!_isMediaBarEnabledByMode())').first;
    expect(einbezogen, contains('if (aimflixThemeAktiv) return true;'));
    final indexNull = screen.split('if (includeMediaBar && index == 0) {').last
        .split('return ValueListenableBuilder<bool>(').first;
    expect(indexNull, matches(RegExp(
      r'if \(aimflixThemeAktiv\) \{\s*return ValueListenableBuilder<AimflixBanner\?>\(',
    )));
    expect(indexNull, contains('valueListenable: aimflixBanner,'));
    expect(indexNull, contains('valueListenable: aimflixKacheln,'));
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
    expect(fokus, contains('if (aimflixBanner.value == null && widget.aimflixKopfLaedt) return;'));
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
