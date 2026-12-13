import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_vorgaben.dart';
import 'package:moonfin/preference/preference_constants.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/playback/osd_buttons.dart';
import 'package:moonfin/util/language_matching.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PreferenceStore store;
  late UserPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
  });

  tearDown(() {
    ThemeRegistry.removeStoreTheme('aimflix');
  });

  test('erster Start registriert das Theme und setzt die TV-Vorgaben', () async {
    await aimflixVorgabenSetzen(prefs);
    expect(ThemeRegistry.availableThemes, contains('aimflix'));
    expect(prefs.get(UserPreferences.customThemeId), 'aimflix');
    expect(prefs.get(UserPreferences.use24HourClock), isTrue);
    expect(prefs.containsPreference(UserPreferences.homeRowInfoOverlay), isTrue);
    expect(prefs.get(UserPreferences.homeRowInfoOverlay), isFalse);
    expect(prefs.containsPreference(UserPreferences.homeRowsStyle), isTrue);
    expect(prefs.get(UserPreferences.homeRowsStyle), HomeRowsStyle.v1);
    expect(
      prefs.get(UserPreferences.mediaSegmentActions),
      'intro:askToSkip,outro:askToSkip,recap:askToSkip,preview:askToSkip',
    );
    expect(prefs.get(UserPreferences.replaceSkipOutroWithNextUp), isTrue);
    expect(prefs.get(UserPreferences.stillWatchingBehavior),
        StillWatchingBehavior.medium);
    expect(prefs.get(UserPreferences.sleepAfterIdle), 60);
  });

  test('TV-Vorgabe lässt Kapitel, Folgen, Untertitel und Audio sichtbar', () async {
    PlatformDetection.setTvMode(true);
    addTearDown(() => PlatformDetection.setTvMode(false));

    await aimflixVorgabenSetzen(prefs);

    expect(prefs.containsPreference(UserPreferences.hiddenOsdButtonsTv), isTrue);
    expect(osdButtonLayout.hidden(prefs), {
      OsdButton.syncPlay.id,
      OsdButton.favorite.id,
      OsdButton.speed.id,
      OsdButton.castAndCrew.id,
      OsdButton.quality.id,
      OsdButton.zoom.id,
      OsdButton.info.id,
    });
    expect(visibleOsdButtonIds(prefs), [
      OsdButton.chapters.id,
      OsdButton.episodes.id,
      OsdButton.subtitles.id,
      OsdButton.audio.id,
    ]);
  });

  test('Neustart erhält eine eigene Auswahl ausgeblendeter TV-Knöpfe', () async {
    final auswahl = OsdButton.subtitles.id;
    await prefs.set(UserPreferences.hiddenOsdButtonsTv, auswahl);
    await aimflixVorgabenSetzen(UserPreferences(store));
    expect(prefs.get(UserPreferences.hiddenOsdButtonsTv), auswahl);
  });

  test('Neustart erhält auch explizit gewählte Moonfin-Standardwerte', () async {
    await prefs.set(UserPreferences.customThemeId, '');
    await prefs.set(UserPreferences.use24HourClock, false);
    await prefs.set(UserPreferences.homeRowInfoOverlay, true);
    await prefs.set(UserPreferences.homeRowsStyle, HomeRowsStyle.carousel);
    await prefs.set(UserPreferences.hiddenOsdButtonsTv, '');
    const segmente = 'intro:askToSkip,outro:askToSkip';
    await prefs.set(UserPreferences.mediaSegmentActions, segmente);
    await prefs.set(UserPreferences.replaceSkipOutroWithNextUp, false);
    await prefs.set(UserPreferences.stillWatchingBehavior,
        StillWatchingBehavior.disabled);
    await prefs.set(UserPreferences.sleepAfterIdle, 0);
    await aimflixVorgabenSetzen(UserPreferences(store));
    expect(prefs.get(UserPreferences.customThemeId), '');
    expect(prefs.get(UserPreferences.use24HourClock), isFalse);
    expect(prefs.get(UserPreferences.homeRowInfoOverlay), isTrue);
    expect(prefs.get(UserPreferences.homeRowsStyle), HomeRowsStyle.carousel);
    expect(prefs.get(UserPreferences.hiddenOsdButtonsTv), '');
    expect(prefs.get(UserPreferences.mediaSegmentActions), segmente);
    expect(prefs.get(UserPreferences.replaceSkipOutroWithNextUp), isFalse);
    expect(prefs.get(UserPreferences.stillWatchingBehavior),
        StillWatchingBehavior.disabled);
    expect(prefs.get(UserPreferences.sleepAfterIdle), 0);
  });

  test('Schoner-Auswahl ohne Moonfin-Verläufe und Figur', () {
    expect(aimflixSchonerHintergruende, [
      ScreensaverBackdrop.library,
      ScreensaverBackdrop.black,
    ]);
    expect(aimflixSchonerBausteine, [
      ScreensaverComponent.none,
      ScreensaverComponent.moonfinLogo,
      ScreensaverComponent.clock,
    ]);
    final seite = File('lib/ui/screens/settings/screensaver_settings_screen.dart')
        .readAsStringSync();
    expect(seite, contains(
      'values: aimflixThemeAktiv ? aimflixSchonerHintergruende : null',
    ));
    expect(seite, contains(
      'values: aimflixThemeAktiv ? aimflixSchonerBausteine : null',
    ));
  });

  test('zweites Profil bekommt eigene Vorgaben nach der Migration', () async {
    await prefs.set(UserPreferences.customThemeId, '');
    await prefs.set(UserPreferences.use24HourClock, false);
    await store.setString('pref_last_server_id', 'server');
    await store.setString('pref_last_user_id', 'eins');
    prefs = UserPreferences(store);
    await aimflixVorgabenSetzen(prefs);
    await store.setString('pref_last_user_id', 'zwei');
    await aimflixVorgabenSetzen(prefs);
    expect(prefs.get(UserPreferences.customThemeId), 'aimflix');
    expect(prefs.get(UserPreferences.use24HourClock), isTrue);
    await store.setString('pref_last_user_id', 'eins');
    expect(prefs.get(UserPreferences.customThemeId), '');
    expect(prefs.get(UserPreferences.use24HourClock), isFalse);
  });

  test('deutsche Oberfläche liefert deutsche Audio- und Untertitelsprache',
      () async {
    expect(ui.PlatformDispatcher.instance.locale.languageCode, isNot('de'));
    await store.setString('pref_last_server_id', 'server');
    await store.setString('pref_last_user_id', 'nutzer');
    await prefs.set(UserPreferences.languageOverride, 'de');
    prefs.initLanguagePrefs(const UserConfiguration());
    expect(prefs.get(UserPreferences.defaultAudioLanguage), 'deu');
    expect(prefs.get(UserPreferences.defaultSubtitleLanguage), 'deu');

    await prefs.set(UserPreferences.subtitleMode, SubtitleMode.none);
    await prefs.removePreference(UserPreferences.defaultSubtitleLanguage);
    await prefs.set(UserPreferences.subtitleMode, SubtitleMode.foreign);
    expect(prefs.get(UserPreferences.defaultSubtitleLanguage), 'deu');
  });

  test('ohne Sprachvorgabe gelten Systemsprache und Serverauswahl', () async {
    final systemIso3 = toIso3Language(
      normalizeLanguage(ui.PlatformDispatcher.instance.locale.languageCode),
    );
    await store.setString('pref_last_server_id', 'server');
    await store.setString('pref_last_user_id', 'nutzer');
    prefs.initLanguagePrefs(
      const UserConfiguration(subtitleLanguagePreference: 'fra'),
    );
    expect(prefs.get(UserPreferences.defaultAudioLanguage), systemIso3);
    expect(prefs.get(UserPreferences.defaultSubtitleLanguage), 'fra');
  });

  test('beim Start mit gespeichertem Profil bleibt Audio bis zum Login offen',
      () async {
    await store.setString('pref_last_server_id', 'server');
    await store.setString('pref_last_user_id', 'nutzer');
    prefs = UserPreferences(store);
    await prefs.set(UserPreferences.languageOverride, 'de');
    prefs.initLanguagePrefs(const UserConfiguration());
    expect(prefs.get(UserPreferences.defaultAudioLanguage), 'deu');

    await prefs.set(UserPreferences.defaultAudioLanguage, 'auto');
    prefs = UserPreferences(store);
    prefs.initLanguagePrefs(const UserConfiguration());
    expect(prefs.get(UserPreferences.defaultAudioLanguage), 'auto');
  });

  test('Start, Anmeldung und Router sind an die Vorgaben angebunden', () {
    final start = File('lib/main.dart').readAsStringSync();
    final session = File(
      'lib/auth/repositories/session_repository.dart',
    ).readAsStringSync();
    final router = File('lib/ui/navigation/app_router.dart').readAsStringSync();
    expect(start, matches(RegExp(
      r'\.loadAndRegister\(\);\s*//[^\n]*\s+'
      r'if \(kAimflix\) await aimflixVorgabenSetzen\(prefs\);',
    )));
    final init = session.indexOf(
      'GetIt.instance<UserPreferences>().initLanguagePrefs(',
    );
    expect(init, isNonNegative);
    final vorSprachinitialisierung = session.substring(0, init);
    expect(vorSprachinitialisierung, contains('aimflixSpracheFestlegen(prefs)'));
    expect(vorSprachinitialisierung, contains('aimflixVorgabenSetzen(prefs)'));
    expect(router, matches(RegExp(
      r'bool _shouldRunSetupWizard\(\) \{\s*//[^\n]*\s+'
      r'if \(kAimflix\) return false;',
    )));
  });
}
