import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_ueberspringen.dart';
import 'package:moonfin/data/models/media_segment.dart';

void main() {
  test('Texte je Segmenttyp', () {
    const texte = <MediaSegmentType, String>{
      MediaSegmentType.intro: 'Intro überspringen',
      MediaSegmentType.recap: 'Rückblick überspringen',
      MediaSegmentType.preview: 'Vorschau überspringen',
      MediaSegmentType.commercial: 'Werbung überspringen',
      MediaSegmentType.outro: 'Abspann überspringen',
      MediaSegmentType.unknown: 'Überspringen',
    };
    for (final eintrag in texte.entries) {
      expect(aimflixUeberspringenText(eintrag.key), eintrag.value);
    }
  });

  int aufrufe = 0;
  Widget knopf(MediaSegmentType typ, {FocusNode? fokus}) {
    aufrufe = 0;
    final MediaSegment segment = MediaSegment(
      id: 'intro-oder-outro',
      itemId: 'film',
      type: typ,
      start: Duration.zero,
      end: const Duration(seconds: 10),
    );
    return MaterialApp(
      home: Stack(children: [
        AimflixUeberspringenKnopf(
          segment: segment,
          onSkip: () => aufrufe++,
          focusNode: fokus,
        ),
      ]),
    );
  }

  testWidgets('OK überspringt', (tester) async {
    final fokus = FocusNode();
    addTearDown(fokus.dispose);
    await tester.pumpWidget(knopf(MediaSegmentType.intro, fokus: fokus));
    fokus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(aufrufe, 1);
  });

  testWidgets('Tippen überspringt', (tester) async {
    await tester.pumpWidget(knopf(MediaSegmentType.intro));
    await tester.tap(find.text('Intro überspringen'));
    expect(aufrufe, 1);
  });

  testWidgets('Abspann ohne Nachfolger', (tester) async {
    await tester.pumpWidget(knopf(MediaSegmentType.outro));
    expect(find.text('Abspann überspringen'), findsOneWidget);
  });

  test('Einhängepunkt', () {
    final player = File('lib/ui/screens/playback/video_player_screen.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'//[^\n]*'), '');
    final zweig = player.substring(
      player.lastIndexOf('if (_isSkipSegmentButtonVisible)'),
      player.indexOf('SkipSegmentOverlay('),
    );
    expect(zweig, contains('aimflixThemeAktiv'));
    expect(zweig, contains('AimflixUeberspringenKnopf('));
  });
}
