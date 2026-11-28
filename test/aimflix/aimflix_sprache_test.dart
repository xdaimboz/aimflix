// aimflix: Deutsch gilt auch fuer Texte ohne BuildContext (Reihentitel,
// TV-Kanaele, Benachrichtigungen), nicht nur fuer den Widget-Baum.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_sprache.dart';
import 'package:moonfin/l10n/current_app_localizations.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late UserPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);
    GetIt.instance.registerSingleton<UserPreferences>(prefs);
  });

  tearDown(() async {
    await GetIt.instance.reset();
  });

  test('Texte ohne Kontext sind Deutsch, auch bei englischem System', () async {
    await aimflixSpracheFestlegen(prefs);

    expect(currentAppLocale(const Locale('en')), const Locale('de'));
    expect(currentAppLocalizations().continueWatching, 'Weiterschauen');
  });

  test('eine andere gewaehlte Sprache wird auf Deutsch zurueckgesetzt',
      () async {
    await prefs.set(UserPreferences.languageOverride, 'en');

    await aimflixSpracheFestlegen(prefs);

    expect(prefs.get(UserPreferences.languageOverride), 'de');
  });
}
