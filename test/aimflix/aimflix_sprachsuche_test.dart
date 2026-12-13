import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_sprachsuche.dart';

void main() {
  test('stilles Ende', () {
    const werte = [false, true];
    for (final vorher in werte) {
      for (final jetzt in werte) {
        for (final ergebnis in werte) {
          for (final fehler in werte) {
            final fall = (vorher, jetzt, ergebnis, fehler);
            expect(
              aimflixStillesEnde(
                warAmZuhoeren: vorher,
                hoertZu: jetzt,
                ergebnisKam: ergebnis,
                fehlerKam: fehler,
              ),
              fall == (true, false, false, false),
              reason: fall.toString(),
            );
          }
        }
      }
    }
  });

  double deckkraft(WidgetTester tester) {
    final punkt = find.descendant(
      of: find.byType(AimflixZuhoerHinweis),
      matching: find.byType(FadeTransition),
    );
    return tester.widget<FadeTransition>(punkt).opacity.value;
  }

  testWidgets('Hinweistext und pulsierender Punkt', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AimflixZuhoerHinweis())),
    );
    expect(find.text('Sprich jetzt …'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(deckkraft(tester), lessThan(1.0));
    await tester.pump(const Duration(milliseconds: 400));
    expect(deckkraft(tester), closeTo(0.3, 0.001));
    await tester.pump(const Duration(milliseconds: 800));
    expect(deckkraft(tester), closeTo(1.0, 0.001));
  });

  testWidgets('Ohne Animationen bleibt der Punkt voll sichtbar', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: AimflixZuhoerHinweis(),
          ),
        ),
      ),
    );
    expect(deckkraft(tester), 1.0);
    await tester.pump(const Duration(milliseconds: 400));
    expect(deckkraft(tester), 1.0);
  });

  test('Einhängepunkte', () {
    final suche = File('lib/ui/screens/search/search_screen.dart')
        .readAsStringSync();
    expect(suche, contains('aimflixThemeAktiv && _voiceController.isListening'));
    expect(suche, contains('const AimflixZuhoerHinweis()'));
    expect(suche, contains('aimflixStillesEnde('));
    expect(suche, contains('_aimflixFehlerKam || _voiceController.lastErrorCode != null'));
    expect(suche, contains('Nichts verstanden – noch einmal versuchen'));
    expect(suche, contains('aimflixThemeAktiv && (isFinal || result.trim().isNotEmpty)'));
    expect(suche, contains('if (aimflixThemeAktiv) _aimflixErgebnisKam = true; // aimflix: bewusster Abbruch'));
    expect(suche, contains('aimflixThemeAktiv ? const Color(0xFFE50914)'));
    expect(suche, contains('TopToolbar.baseHeightFor(context)'));
    expect(suche, contains(
      'if (isListening && !aimflixThemeAktiv && !MediaQuery.disableAnimationsOf(context))',
    ));
    expect(suche, contains(
      'searchHeight = PlatformDetection.isTV ? (aimflixThemeAktiv ? 66.0 : 64.0) : 52.0',
    ));
  });
}
