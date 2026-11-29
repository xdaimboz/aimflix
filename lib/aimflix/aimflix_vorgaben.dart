import 'package:moonfin_design/moonfin_design.dart';

import '../preference/preference_constants.dart' show HomeRowsStyle;
import '../preference/user_preferences.dart';
import '../ui/screens/playback/osd_buttons.dart' show OsdButton;
import 'aimflix_theme.dart';

Future<void> aimflixVorgabenSetzen(UserPreferences prefs) async {
  ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
  await Future.wait([
    if (!prefs.containsPreference(UserPreferences.customThemeId))
      prefs.set(UserPreferences.customThemeId, aimflixThemeSpec.id),
    if (!prefs.containsPreference(UserPreferences.use24HourClock))
      prefs.set(UserPreferences.use24HourClock, true),
    if (!prefs.containsPreference(UserPreferences.homeRowInfoOverlay))
      prefs.set(UserPreferences.homeRowInfoOverlay, false),
    if (!prefs.containsPreference(UserPreferences.homeRowsStyle))
      prefs.set(UserPreferences.homeRowsStyle, HomeRowsStyle.v1),
    if (!prefs.containsPreference(UserPreferences.hiddenOsdButtonsTv))
      prefs.set(
        UserPreferences.hiddenOsdButtonsTv,
        const [
          OsdButton.syncPlay,
          OsdButton.favorite,
          OsdButton.speed,
          OsdButton.castAndCrew,
          OsdButton.quality,
          OsdButton.zoom,
          OsdButton.info,
        ].map((button) => button.id).join(','),
      ),
  ]);
}
