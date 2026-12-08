import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_player.dart';

void main() {
  testWidgets('OSD-Verläufe bedecken die oberen 30 % und unteren 40 %', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
            ),
            const AimflixPlayerVerlauf(),
          ],
        ),
      ),
    );

    final flaeche = tester.getRect(find.byType(Stack));
    final boxen = find.descendant(
      of: find.byType(AimflixPlayerVerlauf),
      matching: find.byType(DecoratedBox),
    );
    expect(boxen, findsNWidgets(2));

    final oben = tester.getRect(boxen.first);
    final unten = tester.getRect(boxen.last);
    expect(oben.topLeft, flaeche.topLeft);
    expect(unten.bottomRight, flaeche.bottomRight);
    expect(oben.size, Size(flaeche.width, flaeche.height * 0.3));
    expect(unten.size, Size(flaeche.width, flaeche.height * 0.4));

    LinearGradient verlauf(Finder box) {
      final deko = tester.widget<DecoratedBox>(box).decoration as BoxDecoration;
      return deko.gradient as LinearGradient;
    }

    final obenVerlauf = verlauf(boxen.first);
    final untenVerlauf = verlauf(boxen.last);
    expect(obenVerlauf.colors, const [Color(0xCC000000), Color(0x00000000)]);
    expect(untenVerlauf.colors, const [Color(0x00000000), Color(0xE6000000)]);
    for (final gradient in [obenVerlauf, untenVerlauf]) {
      expect(gradient.begin, Alignment.topCenter);
      expect(gradient.end, Alignment.bottomCenter);
    }

    await tester.tapAt(oben.center);
    await tester.tapAt(unten.center);
    expect(taps, 2);
  });

  test('Theme-Weiche sitzt hinter den Bedienelementen im OSD-Stack', () {
    final player = File('lib/ui/screens/playback/video_player_screen.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'//[^\n]*'), '');
    expect(player, matches(RegExp(
      r'child:\s*Stack\(\s*children:\s*\[\s*'
      r'if\s*\(aimflixThemeAktiv\)\s*const AimflixPlayerVerlauf\(\)\s*'
      r'else\s+const Positioned\.fill\(\s*child:\s*IgnorePointer\(\s*'
      r'child:\s*ColoredBox\(\s*color:\s*Color\(0x4D000000\),\s*'
      r'\),\s*\),\s*\),\s*_buildTopOverlay\(context\)',
    )));
  });

  test('OSD-Randverläufe entfallen im aimflix-Theme oben und unten (inkl. TV)', () {
    final player = File('lib/ui/screens/playback/video_player_screen.dart')
        .readAsStringSync()
        .replaceAll(RegExp(r'//[^\n]*'), '');
    for (final methode in ['Widget _buildTopOverlay(', 'Widget _buildStandardBottomOverlay(', 'Widget _buildTvBottomOverlay(']) {
      final start = player.indexOf(methode);
      expect(start, isNonNegative, reason: methode);
      final ausschnitt = player.substring(start, start + 900);
      expect(ausschnitt, contains('decoration: aimflixThemeAktiv ? null : const BoxDecoration('), reason: methode);
    }
  });
}
