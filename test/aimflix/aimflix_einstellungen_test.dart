import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _quelle(String pfad) => File(pfad)
    .readAsStringSync()
    .replaceAll(RegExp(r'//[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

void main() {
  const panel = 'lib/ui/screens/settings/panel';

  test('Allgemein zeigt Extras anstelle der Oberflächensprache', () {
    expect(
      _quelle('$panel/general_screen.dart'),
      contains(
        'if (kAimflix) const _AimflixExtras() else ...[ '
        '_SectionHeader(l10n.settingsLanguageSection)',
      ),
    );
  });

  test('Konto und Info blenden Abgleich und Assistent aus', () {
    expect(
      _quelle('$panel/account_screen.dart'),
      contains(
        'if (!kAimflix && moonfinPluginOnAnySignedInServer()) '
        'adaptiveListSection( children: [ _TvSettingsListTile( '
        'leading: const Icon(Icons.sync), title: Text(l10n.settingsSync)',
      ),
    );
    expect(
      _quelle('$panel/about_category_screen.dart'),
      contains(
        'if (!kAimflix) _TvSettingsListTile( '
        'leading: const Icon(Icons.auto_awesome), title: Text(l10n.runSetupAgain)',
      ),
    );
  });

  test('die Suche blendet dieselben drei Einträge aus', () {
    final suche = _quelle('$panel/settings_search_index.dart');
    expect(
      suche,
      matches(RegExp(r"if \(!kAimflix\) general\.leaf\( ?'pref_language_override'")),
    );
    expect(
      suche,
      contains('if (!kAimflix && moonfinPluginOnAnyServer) settingsSync.screen('),
    );
    expect(suche, contains("if (!kAimflix) about.leaf( 'run_setup_again'"));
  });

  test('Extras nutzt Moonfins Kalenderbedingung, Ziele und Zufallsdialog', () {
    final extras = _quelle('lib/aimflix/aimflix_einstellungen_extras.dart');
    expect(extras, contains("_SectionHeader('Extras')"));
    expect(
      extras,
      contains(
        '!prefs.get(UserPreferences.kidsModeEnabled) && '
        'prefs.get(UserPreferences.showCalendarButton) && sync.calendarAvailable',
      ),
    );
    expect(extras, contains('if (showCalendar) _TvSettingsListTile('));
    for (final (titel, ziel) in [
      ('Kalender', 'navigateTopLevel(Destinations.calendar)'),
      ('Genres', 'navigateTopLevel(Destinations.allGenres)'),
      ('Zufall', 'showShuffleOverlay('),
    ]) {
      final beginn = extras.indexOf("title: const Text('$titel')");
      expect(beginn, isNonNegative, reason: titel);
      final eintrag = extras.substring(beginn).split('_TvSettingsListTile(').first;
      expect(eintrag, contains(ziel), reason: titel);
    }
  });

  test('Navigation zeigt bei aimflix nur den Anfragen-Schalter', () {
    final code = File('lib/ui/screens/settings/panel/navigation_category_screen.dart').readAsStringSync();
    expect(code, contains('if (aimflixThemeAktiv) return _aimflixNavigation(l10n, seerrEnabledOnAccount);'));
    final aimflix = code.substring(code.indexOf('Widget _aimflixNavigation('),
        code.indexOf('Widget build(BuildContext context)'));
    expect(aimflix, contains('UserPreferences.showSeerrButton'));
    expect(aimflix, contains('UserPreferences.showCalendarButton'));
    for (final schalter in ['navbarPosition', 'navbarOpacity', 'showShuffleButton',
        'showGenresButton', 'showLibrariesInToolbar', 'navbarAlwaysExpanded']) {
      expect(aimflix, isNot(contains(schalter)), reason: schalter);
    }
  });

  test('Startseite und Detailseite blenden wirkungslose Moonfin-Optionen bei aimflix aus', () {
    final start = _quelle('$panel/home_screen_category_screen.dart');
    expect(start, contains('if (!aimflixThemeAktiv) _TvSettingsListTile( leading: const Icon(Icons.featured_play_list)'));
    final detail = _quelle('$panel/details_screen_settings_screen.dart');
    expect(detail, contains('if (!aimflixThemeAktiv) EnumPreferenceTile<DetailScreenStyle>('));
  });

  test('Live-Vorschau mit Moonfins Leiste fehlt bei aimflix', () {
    final code = File('lib/ui/screens/settings/settings_side_panel.dart').readAsStringSync();
    expect(code, contains(
        'if (aimflixThemeAktiv) return Align(alignment: Alignment.topCenter, child: inspector());'));
  });
}
