import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_formate.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/ui/screens/detail/item_detail_screen.dart';
import 'package:moonfin/util/playback_time_label.dart';
import 'package:moonfin_design/moonfin_design.dart';

void main() {
  test('Laufzeiten, Dezimalstellen und Daten verwenden das deutsche Format', () {
    expect(aimflixLaufzeit(const Duration(minutes: 112)), '1 Std. 52 Min.');
    expect(aimflixLaufzeit(const Duration(minutes: 45)), '45 Min.');
    expect(aimflixLaufzeit(const Duration(hours: 2)), '2 Std.');
    expect(aimflixLaufzeit(Duration.zero), '0 Min.');
    expect(aimflixLaufzeit(const Duration(minutes: -5)), '0 Min.');
    expect(aimflixDezimal(4.25, 2), '4,25');
    expect(aimflixDezimal(7.8, 1), '7,8');
    expect(aimflixDatum(DateTime(1980, 1, 5)), '5. Januar 1980');
    expect(aimflixDatum(DateTime(2000, 3, 15)), '15. März 2000');
  });

  test('formatRuntimeShort schaltet nach Theme zwischen aimflix und Moonfin um', () {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    addTearDown(() {
      ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
      ThemeRegistry.removeStoreTheme('aimflix');
    });
    ThemeRegistry.setActiveById('aimflix');
    expect(formatRuntimeShort(const Duration(minutes: 112)), '1 Std. 52 Min.');
    expect(formatRuntimeShort(const Duration(minutes: 45)), '45 Min.');
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    expect(formatRuntimeShort(const Duration(minutes: 112)), '1h 52m');
    expect(formatRuntimeShort(const Duration(minutes: 45)), '45m');
  });

  testWidgets('PersonDates nutzt im aimflix-Theme das deutsche Datumsformat', (tester) async {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    addTearDown(() {
      ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
      ThemeRegistry.removeStoreTheme('aimflix');
    });
    final person = AggregatedItem(
      id: 'p',
      serverId: 's',
      rawData: const {'Name': 'Max', 'PremiereDate': '1980-01-05T12:00:00Z'},
    );
    for (final aimflix in [true, false]) {
      ThemeRegistry.setActiveById(aimflix ? 'aimflix' : ThemeRegistry.moonfinId);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('de'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: PersonDates(item: person)),
      ));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(aimflix ? '5. Januar 1980' : 'January 5, 1980'),
        findsOneWidget,
      );
    }
  });

  testWidgets('Endet um folgt dem 24-Stunden-Schalter der App, nicht dem Gerät', (tester) async {
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
    addTearDown(() {
      ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
      ThemeRegistry.removeStoreTheme('aimflix');
    });
    for (final tag in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('de'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MediaQuery(
          data: MediaQueryData(alwaysUse24HourFormat: !tag),
          child: Builder(builder: (context) => Text(formatPlaybackEndsAt(
            context, position: Duration.zero, duration: const Duration(hours: 1),
            use24Hour: tag,
          ))),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp(tag
          ? r'^Endet um ([01]\d|2[0-3]):[0-5]\d$'
          : r'^Endet um ([1-9]|1[0-2]):[0-5]\d [AP]M$')), findsOneWidget);
    }
  });
}
