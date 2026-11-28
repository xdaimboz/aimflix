// aimflix: Branding-Regeln - kein "Moonfin" in den deutschen Texten, eigene
// Logos und App-Symbole. Der Hinweis auf die Herkunft (GPL-3) bleibt.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// Schluessel, die "Moonfin" behalten duerfen: der Quellcode-Link (Herkunft
/// nach GPL-3) und die Spende an den Moonfin-Entwickler (Danksagung).
const allowMoonfin = {'sourceCodeUrl', 'settingsSupportMoonfin'};

/// SHA-256 der Moonfin-Originale (Moonfin-Core 3.1.1). Schlaegt ein Test hier
/// an, hat ein Upstream-Merge unser Logo ueberschrieben.
const _moonfinLogoAndText =
    '9c21cf4ed730a406a398c5331246c873dd6ef0c85e597c39be1ade954110a6da';
const _moonfinTvBanner =
    '121bbe6a977ec7a57cbb4912720cb13294ee219651b5fad4970dcba66a255264';

String _sha256(String pfad) =>
    sha256.convert(File(pfad).readAsBytesSync()).toString();

void main() {
  test('angezeigte Texte nennen Moonfin nur in den erlaubten Schluesseln', () {
    // Angezeigt wird der deutsche Text, fehlt er, fuellt gen-l10n den
    // englischen ein. Darum zaehlt pro Schluessel der Vorlage (app_en.arb)
    // der deutsche Wert, sonst der englische.
    Map<String, dynamic> lies(String datei) =>
        jsonDecode(File(datei).readAsStringSync()) as Map<String, dynamic>;
    final englisch = lies('lib/l10n/app_en.arb');
    final deutsch = lies('lib/l10n/app_de.arb');
    final treffer = <String>[
      for (final eintrag in englisch.entries)
        if (!eintrag.key.startsWith('@') &&
            eintrag.value is String &&
            ((deutsch[eintrag.key] ?? eintrag.value) as String)
                .toLowerCase()
                .contains('moonfin') &&
            !allowMoonfin.contains(eintrag.key))
          eintrag.key,
    ];
    expect(treffer, isEmpty, reason: 'Moonfin in: ${treffer.join(', ')}');
  });

  test('logo_and_text.png ist der aimflix-Schriftzug', () {
    expect(
      _sha256('assets/images/logo_and_text.png'),
      isNot(_moonfinLogoAndText),
    );
  });

  test('moonfin_logo.svg zeigt das aimflix-A', () {
    final svg = File('assets/icons/moonfin_logo.svg').readAsStringSync();
    expect(svg, contains('aimflix'));
    expect(svg, isNot(contains('moonfinGradient')));
  });

  test('Flavor aimflix bringt eigenes TV-Banner und App-Symbole mit', () {
    const res = 'android/app/src/aimflix/res';
    const banner = '$res/drawable-nodpi/moonfin_tv_banner.png';
    expect(File(banner).existsSync(), isTrue, reason: banner);
    expect(_sha256(banner), isNot(_moonfinTvBanner));
    for (final dichte in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      for (final name in ['ic_launcher', 'ic_launcher_foreground']) {
        final datei = '$res/mipmap-$dichte/$name.png';
        expect(File(datei).existsSync(), isTrue, reason: datei);
      }
    }
  });
}
