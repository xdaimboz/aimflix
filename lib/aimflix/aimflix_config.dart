// aimflix: Grundeinstellungen der aimflix-App (Fork von Moonfin, GPL-3).
//
// Alles, was aimflix von Moonfin unterscheidet, haengt an diesen Werten.
// Einhaengepunkte in Moonfin-Dateien sind mit `// aimflix:` markiert.
import 'package:flutter/widgets.dart';

export 'aimflix_theme.dart' show aimflixThemeAktiv;
export 'aimflix_update_dialog.dart' show pruefeAimflixUpdateManuell;

/// Diese Fassung ist die aimflix-App.
const bool kAimflix = true;

const String kAimflixRepo = 'xdaimboz/aimflix';
const String kAimflixClientName = 'aimflix for Android TV';

String aimflixRepoUrl([String pfad = '']) => 'https://github.com/$kAimflixRepo$pfad';

/// Server, mit dem die App ab Werk verbindet.
const String kAimflixServerDefault = 'https://jellyfin.xdaimboz.de';

/// Server der App. Nur Test-Builds setzen `AIMFLIX_SERVER` per
/// `--dart-define`; Release-Builds nutzen immer [kAimflixServerDefault].
String aimflixServerUrl({
  String override = const String.fromEnvironment('AIMFLIX_SERVER'),
}) {
  final wert = override.trim();
  if (!wert.startsWith('http://') && !wert.startsWith('https://')) {
    return kAimflixServerDefault;
  }
  return wert.replaceFirst(RegExp(r'/+$'), '');
}

/// Die App zeigt sich immer auf Deutsch, unabhaengig von der Systemsprache.
const Locale aimflixLocale = Locale('de');
