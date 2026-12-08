import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/l10n/app_localizations_de.dart';

/// Einstellungen und aimflix-Seiten sollen nirgends auf Englisch zurückfallen.
void main() {
  final en = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync()) as Map<String, dynamic>;
  final de = jsonDecode(File('lib/l10n/app_de.arb').readAsStringSync()) as Map<String, dynamic>;

  // Variablen wie {name} oder {count, plural, …}; ICU-Zweige wie =1{…} oder other{…} zählen nicht.
  Set<String> platzhalter(String text) =>
      RegExp(r'(?<![\w=])\{(\w+)[,}]').allMatches(text).map((m) => m[1]!).toSet();

  test('alle Texte der Einstellungen und von aimflix gibt es auf Deutsch', () {
    final benutzt = <String>{};
    for (final ordner in ['lib/ui/screens/settings', 'lib/aimflix']) {
      for (final datei in Directory(ordner).listSync(recursive: true).whereType<File>()) {
        if (!datei.path.endsWith('.dart')) continue;
        benutzt.addAll(RegExp(r'l10n\.(\w+)')
            .allMatches(datei.readAsStringSync())
            .map((m) => m[1]!));
      }
    }
    final fehlt = benutzt.where((k) => en.containsKey(k) && !de.containsKey(k)).toList()..sort();
    expect(fehlt, isEmpty);
  });

  test('deutsche Texte haben dieselben Platzhalter wie die englischen', () {
    for (final k in de.keys.where((k) => !k.startsWith('@') && en[k] is String)) {
      expect(platzhalter(de[k] as String), platzhalter(en[k] as String), reason: k);
    }
  });

  test('Anmeldung und Wiedergabe sprechen die Familie auf Deutsch an', () {
    final l10n = AppLocalizationsDe();
    expect(de['quickConnectInstruction'], startsWith('Gib diesen Code'));
    expect(de['secureStorageUnavailableMessage'], contains('Du kannst dich'));
    expect(de['reloadReaderPlatformHint'], contains('du '));
    expect(de['advancedPlayback'], 'Erweiterte Wiedergabe');
    expect(de['offlineBannerTitle'], 'Du bist offline');
    expect(de['continuing'], 'Wird fortgesetzt');
    expect(de['ended'], 'Beendet');
    expect(de['libraryView'], 'Bibliotheksansicht');
    expect(l10n.quickConnectInstruction, de['quickConnectInstruction']);
    expect(l10n.secureStorageUnavailableMessage, de['secureStorageUnavailableMessage']);
    expect(l10n.reloadReaderPlatformHint, de['reloadReaderPlatformHint']);
    expect(l10n.advancedPlayback, 'Erweiterte Wiedergabe');
    expect(l10n.offlineBannerTitle, 'Du bist offline');
    expect(l10n.continuing, 'Wird fortgesetzt');
    expect(l10n.ended, 'Beendet');
    expect(l10n.libraryView, 'Bibliotheksansicht');
  });

  test('app_de.arb enthält keine gesiezten Formulierungen mehr', () {
    final sie = RegExp(r'\b(Sie|Ihnen|Ihr|Ihre|Ihrem|Ihren|Ihrer|Ihres)\b');
    for (final eintrag in de.entries) {
      if (eintrag.key.startsWith('@') || eintrag.key == 'friendsBlockBody') {
        continue;
      }
      if (eintrag.value is String) {
        expect(sie.hasMatch(eintrag.value as String), isFalse, reason: eintrag.key);
      }
    }
  });
}
