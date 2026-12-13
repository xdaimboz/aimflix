import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_naechste_folge.dart';
import 'package:moonfin/data/models/aggregated_item.dart';

void main() {
  int gespielt = 0;
  int ausgeblendet = 0;
  int abgelaufen = 0;
  final fuellung = find.descendant(
    of: find.byType(AimflixNaechsteFolgeKarte),
    matching: find.byType(FractionallySizedBox),
  );

  setUp(() {
    gespielt = ausgeblendet = abgelaufen = 0;
  });

  Widget karte({
    String id = 'zwei',
    int timeoutMs = 7000,
    bool autoplay = true,
    FocusNode? fokus,
    FocusNode? abspann,
  }) {
    final AggregatedItem item = AggregatedItem(
      id: id,
      serverId: 'server',
      rawData: const {
        'Name': 'Folge 2',
        'ParentIndexNumber': 9,
        'IndexNumber': 2,
      },
    );
    return MaterialApp(
      home: Stack(children: [
        AimflixNaechsteFolgeKarte(
          nextItem: item,
          timeoutMs: timeoutMs,
          onPlayNext: () => gespielt++,
          onDismiss: () => ausgeblendet++,
          onTimeout: autoplay ? () => abgelaufen++ : null,
          focusNode: fokus,
          dismissFocusNode: abspann,
        ),
      ]),
    );
  }

  testWidgets('Countdown ruft onTimeout einmal', (tester) async {
    await tester.pumpWidget(karte());
    await tester.pump(const Duration(seconds: 7));
    expect(abgelaufen, 1);
    await tester.pump(const Duration(seconds: 7));
    expect(abgelaufen, 1);
    expect(gespielt, 0);
  });

  testWidgets('Neuaufbau startet den Countdown nicht neu', (tester) async {
    await tester.pumpWidget(karte());
    await tester.pump(const Duration(seconds: 4));
    expect(abgelaufen, 0);
    expect(tester.widget<FractionallySizedBox>(fuellung).widthFactor,
        closeTo(4 / 7, 0.001));
    await tester.pumpWidget(karte());
    await tester.pump(const Duration(seconds: 3));
    expect(abgelaufen, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(abgelaufen, 1);
  });

  testWidgets('Andere Folge bekommt die volle Zeit', (tester) async {
    await tester.pumpWidget(karte());
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(karte(id: 'drei'));
    await tester.pump(const Duration(seconds: 3));
    expect(abgelaufen, 0);
    await tester.pump(const Duration(seconds: 4));
    expect(abgelaufen, 1);
  });

  testWidgets('ohne onTimeout keine Füllung', (tester) async {
    for (final widget in [karte(autoplay: false), karte(id: 'drei', timeoutMs: 0)]) {
      await tester.pumpWidget(widget);
      await tester.pump(const Duration(seconds: 10));
      expect(fuellung, findsNothing);
      expect([gespielt, ausgeblendet, abgelaufen], [0, 0, 0]);
    }
  });

  testWidgets('OK auf Abspann ansehen blendet nur aus', (tester) async {
    final fokus = FocusNode();
    addTearDown(fokus.dispose);
    await tester.pumpWidget(karte(abspann: fokus));
    fokus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(seconds: 7));
    expect(ausgeblendet, 1);
    expect(gespielt, 0);
    expect(abgelaufen, 0);
  });

  testWidgets('OK auf Nächste Folge spielt', (tester) async {
    final fokus = FocusNode();
    addTearDown(fokus.dispose);
    await tester.pumpWidget(karte(fokus: fokus));
    fokus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(gespielt, 1);
    expect(ausgeblendet, 0);
  });

  testWidgets('Texte', (tester) async {
    await tester.pumpWidget(karte());
    expect(find.text('Nächste Folge'), findsNWidgets(2));
    expect(find.text('Abspann ansehen'), findsOneWidget);
    expect(find.text('S9:F2 · Folge 2'), findsOneWidget);
  });

  test('Einhängepunkt', () {
    final player = File('lib/ui/screens/playback/video_player_screen.dart')
        .readAsStringSync();
    final start = player.indexOf('AimflixNaechsteFolgeKarte(');
    expect(start, isNonNegative);
    final zweig = player.substring(start, player.indexOf('NextUpOverlay(', start));
    expect(zweig, contains('focusNode: _tvNextUpPlayFocus'));
    expect(zweig, contains('dismissFocusNode: _tvNextUpDismissFocus'));
    expect(zweig, contains('onDismiss: _handleNextUpDismiss'));
    expect(zweig, contains(
      'onTimeout: _prefs.get(UserPreferences.autoplayNextEpisode) ? _handleNextUpPlay : null',
    ));
  });
}
