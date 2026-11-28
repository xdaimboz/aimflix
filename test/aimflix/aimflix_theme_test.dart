import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/ui/theme/focus_foreground.dart';
import 'package:moonfin_design/moonfin_design.dart';

void main() {
  tearDown(() {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    ThemeRegistry.removeStoreTheme('aimflix');
  });

  test('Web-Farben und weißer TV-Fokus ohne Leuchten', () {
    expect(aimflixThemeSpec.id, 'aimflix');
    expect(aimflixThemeSpec.displayName, 'aimflix');
    expect(aimflixThemeSpec.transparentNavbarSurface, isTrue);
    final colors = aimflixThemeSpec.colors;
    expect(colors.background, const Color(0xFF141414));
    expect(colors.surface, const Color(0xFF181818));
    expect(colors.card, const Color(0xFF181818));
    expect(colors.accent, const Color(0xFFE50914));
    expect(colors.buttonActive, const Color(0xFFB20710));
    expect(colors.buttonFocused, Colors.white);
    expect(colors.onButtonFocused, Colors.black);
    final borders = aimflixThemeSpec.borders;
    expect(borders.focusBorder.color, Colors.white);
    expect(borders.focusBorder.width, 3);
    expect(borders.focusGlow, isEmpty);
  });

  test('nur das aktive aimflix-Theme schaltet die Widget-Anpassungen ein', () {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    expect(aimflixThemeAktiv, isFalse);
    ThemeRegistry.setActiveById('aimflix');
    expect(aimflixThemeAktiv, isTrue);
  });

  test('Text auf der Fokusfläche erreicht mindestens 4,5:1 Kontrast', () {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
    final fill = ThemeRegistry.active.colors.buttonFocused;
    final background = fill.computeLuminance();
    final foreground = readableOnFocusFill(fill).computeLuminance();
    expect((background + 0.05) / (foreground + 0.05), greaterThanOrEqualTo(4.5));
  });
}
