import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';

import '../preference/user_preferences.dart';
import '../ui/widgets/exit_confirmation_dialog.dart';
import '../util/app_exit.dart';

Future<void> aimflixAnmeldungVerlassen(BuildContext context) {
  if (GetIt.instance<UserPreferences>().get(UserPreferences.confirmExit)) {
    return showExitConfirmationDialog(context);
  }
  return AppExit.closeApp();
}
