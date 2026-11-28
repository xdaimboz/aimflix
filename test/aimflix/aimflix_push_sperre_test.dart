// aimflix: Push bleibt aus, unabhaengig davon, wie Upstream Firebase startet.
//
// PlatformDetection laesst sich in Host-Tests nicht auf "Android" stellen,
// darum heftet dieser Test die Sperren am Quelltext fest: Ein Upstream-Merge,
// der sie ueberschreibt, faellt hier auf.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final push =
      File('lib/data/services/push_messaging_service.dart').readAsStringSync();
  final start = File('lib/main.dart').readAsStringSync();

  test('Anmelden fuer Push bricht in aimflix sofort ab', () {
    expect(
      push,
      matches(RegExp(
        r'Future<void> registerWithCurrentToken\(\) async \{\s*'
        r'if \(kAimflix\) return;',
      )),
    );
  });

  test('Abmelden von Push fragt in aimflix den Server nicht', () {
    expect(
      push,
      matches(RegExp(
        r'Future<void> unregister\(\{bool deleteToken = false\}\) async \{\s*'
        r'if \(kAimflix\) return;',
      )),
    );
  });

  test('der Hintergrund-Empfang wird in aimflix nicht registriert', () {
    expect(
      start,
      matches(RegExp(
        r'if \(!kAimflix\) \{\s*try \{\s*'
        r'FirebaseMessaging\.onBackgroundMessage\(pushBackgroundHandler\);',
      )),
    );
  });
}
