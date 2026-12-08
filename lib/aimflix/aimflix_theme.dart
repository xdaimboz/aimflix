import 'package:flutter/material.dart';
import 'package:moonfin_design/moonfin_design.dart';

const _rot = Color(0xFFE50914);
const _flaeche = Color(0xFF181818);

const ThemeSpec aimflixThemeSpec = ThemeSpec(
  id: 'aimflix',
  displayName: 'aimflix',
  transparentNavbarSurface: true,
  colors: ThemeColorTokens(
    background: Color(0xFF141414),
    onBackground: AppColors.white,
    surface: _flaeche,
    card: _flaeche,
    onSurface: AppColors.white,
    surfaceVariant: Color(0xFF252525),
    scrim: Color(0xCC000000),
    accent: _rot,
    onAccent: AppColors.white,
    buttonNormal: Color(0xFF2A2A2A),
    buttonFocused: AppColors.white,
    buttonDisabled: Color(0xFF1E1E1E),
    buttonActive: Color(0xFFB20710),
    onButtonNormal: AppColors.white,
    onButtonFocused: AppColors.black,
    onButtonDisabled: Color(0xFF666666),
    inputBackground: Color(0xFF2A2A2A),
    inputFocused: Color(0xFF3A3A3A),
    inputBorder: Color(0xFF404040),
    inputBorderFocused: AppColors.white,
    rangeTrack: Color(0xFF404040),
    rangeProgress: _rot,
    rangeThumb: _rot,
    seekbarBuffered: Color(0x80FFFFFF),
    badgeBackground: _rot,
    onBadge: AppColors.white,
    badgeUnplayed: _rot,
    badgeWatched: AppColors.green500,
    recordingActive: AppColors.red500,
    recordingScheduled: AppColors.orange500,
  ),
  borders: ThemeBorderTokens(
    cardBorder: BorderSide(color: Colors.transparent),
    chipBorder: BorderSide(color: Color(0x55E50914)),
    focusBorder: BorderSide(color: AppColors.white, width: 3),
    cardRadius: BorderRadius.all(Radius.circular(8)),
    chipRadius: BorderRadius.all(Radius.circular(999)),
    chipBackground: Color(0x1FE50914),
    focusGlow: [],
  ),
);

bool get aimflixThemeAktiv => ThemeRegistry.active.id == aimflixThemeSpec.id;

Color get aimflixNebenText => aimflixThemeSpec.colors.onSurface.withValues(alpha: 0.7);

BoxDecoration get aimflixFokusrahmen => BoxDecoration(
  borderRadius: aimflixThemeSpec.borders.cardRadius,
  border: Border.fromBorderSide(aimflixThemeSpec.borders.focusBorder),
);
