import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_reihen.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test('Nach Lesefehler teilen Start und Sammlung den nächsten Asset-Abruf', () async {
    var abrufe = 0;
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (nachricht) async {
      expect(utf8.decode(nachricht!.buffer.asUint8List(
        nachricht.offsetInBytes, nachricht.lengthInBytes,
      )), 'assets/aimflix/reihen.json');
      abrufe++;
      if (abrufe == 1) return null;
      return ByteData.sublistView(utf8.encode(
        '{"timelines":{},"sammlungen":[],"kacheln":[],"grenzen":{}}',
      ));
    });
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    await expectLater(AimflixReihenKonfig.ausSpeicher(), throwsA(isA<FlutterError>()));
    final gemeinsam = await Future.wait([
      AimflixReihenKonfig.laden(), AimflixReihenKonfig.ausSpeicher(),
    ]);
    expect(gemeinsam.last, same(gemeinsam.first));
    fakeAsync((zeit) {
      AimflixReihenKonfig? erhalten;
      AimflixReihenKonfig.ausSpeicher().then((wert) => erhalten = wert);
      zeit.flushMicrotasks();
      expect(erhalten, same(gemeinsam.first));
    });
    expect(abrufe, 2);
  });
}
