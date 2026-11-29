import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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
}
