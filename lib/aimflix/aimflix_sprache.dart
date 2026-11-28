// aimflix: Oberflaeche immer Deutsch - ueber Moonfins eigene Einstellung
// "Sprache der App-Oberflaeche" (languageOverride). Sie gilt fuer den
// Widget-Baum UND fuer currentAppLocale()/currentAppLocalizations() (Texte
// ohne BuildContext: Reihentitel, TV-Kanaele, Benachrichtigungen).
import '../preference/user_preferences.dart';
import 'aimflix_config.dart';

/// Setzt die Oberflaechensprache fest auf Deutsch. Wird bei jedem Start
/// aufgerufen, damit eine andere Auswahl nicht dauerhaft bleibt.
Future<void> aimflixSpracheFestlegen(UserPreferences prefs) async {
  final deutsch = aimflixLocale.toLanguageTag();
  if (prefs.get(UserPreferences.languageOverride) != deutsch) {
    await prefs.set(UserPreferences.languageOverride, deutsch);
  }
}
