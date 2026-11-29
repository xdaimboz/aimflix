import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_anmeldung.dart';

void main() {
  testWidgets('Anmeldebox im LG-Stil: Schein, Box, Schriftzug oben links', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: AimflixAnmeldungBox(maxWidth: 600, child: Text('Anmelden')),
    ));
    final schein = tester.widget<DecoratedBox>(find.byKey(const ValueKey('aimflix-anmeldung-schein')));
    final verlauf = (schein.decoration as BoxDecoration).gradient! as RadialGradient;
    expect(verlauf.colors.first, kAimflixAnmeldungSchein);
    expect(verlauf.center, Alignment.topCenter);
    final box = tester.widget<Container>(find.byKey(const ValueKey('aimflix-anmeldung-box')));
    expect((box.decoration! as BoxDecoration).color, const Color(0xBF000000));
    expect(find.text('Anmelden'), findsOneWidget);
    final logo = find.image(const AssetImage('assets/images/logo_and_text.png'));
    expect(tester.getTopLeft(logo).dx, 64);
    expect(tester.getSize(find.byKey(const ValueKey('aimflix-anmeldung-box'))).width, lessThanOrEqualTo(600));
  });

  test('Moonfins Anmeldeseiten nutzen bei aimflix Grund und Box', () {
    final code = File('lib/ui/widgets/login_scaffold.dart').readAsStringSync();
    expect(code, contains('if (aimflixThemeAktiv) {\n      return AimflixAnmeldungBox(maxWidth: maxWidth, footer: footer, child: child);'));
    expect(code, contains('if (aimflixThemeAktiv) return AimflixAnmeldungGrund(child: child);'));
  });

  test('Profilmenü: kein Serverwechsel, Abmelden führt zur Anmeldung', () {
    final code = File('lib/ui/widgets/user_menu_dialog.dart').readAsStringSync();
    expect(code, contains('if (!PlatformDetection.isWeb && !kAimflix)'));
    expect(code, contains('if (kAimflix) return context.go(Destinations.startup);'));
  });
}
