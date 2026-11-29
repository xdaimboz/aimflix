import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_config.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/settings/settings_side_panel.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin_design/moonfin_design.dart';
import 'package:server_core/server_core.dart' show DeviceInfo;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Android TV meldet den eigenen Client-Namen', () {
    final code = File('lib/di/injection.dart').readAsStringSync();
    expect(kAimflixClientName, 'aimflix for Android TV');
    expect(code, matches(RegExp(
      r'if \(PlatformDetection.isAndroid && PlatformDetection.isTV\) \{\s*'
      r'(?:\/\/ aimflix:[^\n]*\s*)?if \(kAimflix\) return kAimflixClientName;',
    )));
  });

  for (final aimflix in [true, false]) {
    testWidgets('Über mit ${aimflix ? "aimflix" : "Moonfin"}-Theme', (tester) async {
      const upstream = 'https://github.com/Moonfin-Client/Moonfin-Core';
      PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
      ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
      ThemeRegistry.setActiveById(aimflix ? 'aimflix' : ThemeRegistry.moonfinId);
      SharedPreferences.setMockInitialValues({});
      final store = PreferenceStore();
      await store.init();
      GetIt.instance.registerSingleton<UserPreferences>(UserPreferences(store));
      GetIt.instance.registerSingleton<DeviceInfo>(const DeviceInfo(
        id: 'tv', name: 'TV', appName: 'aimflix', appVersion: '1.0.0',
      ));
      addTearDown(() async {
        await GetIt.instance.reset();
        PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
        ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
        ThemeRegistry.removeStoreTheme('aimflix');
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1600, 1600);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        locale: aimflixLocale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: aboutSettingsScreenForTesting(),
      ));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      final repo = aimflix ? aimflixRepoUrl() : upstream;
      expect(find.text(repo), findsOneWidget);
      for (final label in [l10n.settingsJoinDiscord, l10n.settingsPrivacyPolicy]) {
        expect(find.text(label), aimflix ? findsNothing : findsOneWidget);
      }
      expect(find.text('Basiert auf Moonfin'), aimflix ? findsOneWidget : findsNothing);
      for (final (titel, url) in [
        (l10n.sourceCode, repo),
        (l10n.settingsReportAnIssue, '$repo/issues'),
        (l10n.settingsLicenses, '$repo/blob/main/LICENSE'),
        if (aimflix) ('Basiert auf Moonfin', upstream),
      ]) {
        await tester.tap(find.text(titel));
        await tester.pumpAndSettle();
        // Der TV-Dialog zeigt die Adresse seines QR-Codes im Klartext an.
        expect(find.text(url).hitTestable(), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });
  }
}
