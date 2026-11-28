import 'package:moonfin_design/moonfin_design.dart';

import '../preference/user_preferences.dart';
import 'aimflix_theme.dart';

Future<void> aimflixVorgabenSetzen(UserPreferences prefs) async {
  ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
  await Future.wait([
    if (!prefs.containsPreference(UserPreferences.customThemeId))
      prefs.set(UserPreferences.customThemeId, aimflixThemeSpec.id),
    if (!prefs.containsPreference(UserPreferences.use24HourClock))
      prefs.set(UserPreferences.use24HourClock, true),
  ]);
}
