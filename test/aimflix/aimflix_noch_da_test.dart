import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_noch_da.dart';

void main() {
  late Future<bool?> antwort;

  Future<void> zeigen(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    antwort = aimflixNochDaZeigen(tester.element(find.byType(Scaffold)));
    await tester.pumpAndSettle();
  }

  testWidgets('Weiter ansehen liefert true', (tester) async {
    await zeigen(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(await antwort, isTrue);
  });

  testWidgets('Aufhören liefert false', (tester) async {
    await zeigen(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(await antwort, isFalse);
  });

  testWidgets('Texte', (tester) async {
    await zeigen(tester);
    expect(find.text('Schaust du noch?'), findsOneWidget);
    expect(find.text('Die Wiedergabe ist angehalten.'), findsOneWidget);
    expect(find.text('Weiter ansehen'), findsOneWidget);
    expect(find.text('Aufhören'), findsOneWidget);
  });

  test('Einhängepunkt', () {
    final player = File('lib/ui/screens/playback/video_player_screen.dart')
        .readAsStringSync();
    expect(player, contains(
      'aimflixThemeAktiv ? aimflixNochDaZeigen(context) : StillWatchingDialog.show(context)',
    ));
  });
}
