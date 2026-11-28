import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Hoch aus dem Bibliotheks-Suchfeld fuehrt in die aimflix-Leiste', () {
    final quelle = File(
      'lib/ui/screens/browse/library_browse_screen.dart',
    ).readAsStringSync();
    final start = quelle.indexOf('KeyEventResult _onTvSearchKey(');
    expect(start, isNonNegative);
    final rumpf = quelle.substring(start, quelle.indexOf('switch (', start));
    // Vor Moonfins Sperre (Hoch wird dort geschluckt) muss die Weitergabe stehen.
    expect(
      rumpf.replaceAll(RegExp(r'\s+'), ' '),
      contains(
        'if (aimflixThemeAktiv && event.logicalKey.isUpKey && '
        'NavigationLayout.focusNavbar()) { return KeyEventResult.handled; }',
      ),
    );
  });
}
