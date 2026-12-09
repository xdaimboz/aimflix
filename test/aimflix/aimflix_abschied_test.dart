import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/aimflix/aimflix_abschied.dart';
import 'package:server_core/server_core.dart';

class _Client extends Mock implements MediaServerClient {}
class _Http extends Mock implements Dio {}

void main() {
  const tag = '2026-12-28';
  test('liest das Objekt aus private.js', () {
    for (final gleich in ['=', ' = ']) {
      expect(aimflixAbschiedAusSkript(
        'anderes(); window.aimflixAbschied$gleich{"abc":"2026-12-28","x":2}; weiter();',
      ), {'abc': tag});
    }
  });
  test('kaputtes oder fehlendes Objekt ergibt leere Liste', () {
    for (final js in ['', 'window.aimflixAbschied={kaputt', 'anderes();',
      'window.aimflixAbschied={kaputt};']) {
      expect(aimflixAbschiedAusSkript(js), isEmpty);
    }
  });
  for (final (name, jetzt, text, dringend) in [
    ('grau mit Datum', DateTime(2026, 12, 9, 12), 'Verlässt aimflix am 28.12.', false),
    ('rote Pille in den letzten 7 Tagen', DateTime(2026, 12, 25, 12), 'Verlässt aimflix in 3 Tagen', true),
    ('morgen', DateTime(2026, 12, 27, 23, 30), 'Verlässt aimflix morgen', true),
    ('heute Abend', DateTime(2026, 12, 28, 10), 'Verlässt aimflix heute Abend', true),
    ('vorbei', DateTime(2026, 12, 29, 10), null, null),
  ]) {
    test(name, () {
      final h = aimflixAbschiedHinweis(loeschtag: tag, jetzt: jetzt, nutzername: 'elias');
      expect(h?.text, text);
      expect(h?.dringend, dringend);
    });
  }
  for (final (name, nutzer, text) in [
    ('eigene Wiedergabe verschiebt um 30 Tage', 'elias', 'Verlässt aimflix am 20.01.'),
    ('xdaimboz verschiebt nicht', 'xdaimboz', 'Verlässt aimflix in 7 Tagen'),
    ('jarvis-test verschiebt nicht', 'jarvis-test', 'Verlässt aimflix in 7 Tagen'),
  ]) {
    test(name, () {
      final h = aimflixAbschiedHinweis(loeschtag: tag, jetzt: DateTime(2026, 12, 21, 12),
        eigene: UserItemData(lastPlayedDate: DateTime(2026, 12, 20, 20).toUtc(), playbackPositionTicks: 1),
        nutzername: nutzer);
      expect(h?.text, text);
    });
  }

  test('der Lauf um genau 19:30 zählt noch für denselben Tag', () {
    for (final (millisekunde, datum) in [(0, '19.01.'), (1, '20.01.')]) {
      final h = aimflixAbschiedHinweis(
        loeschtag: tag, jetzt: DateTime(2026, 12, 21), nutzername: 'elias',
        eigene: UserItemData(played: true,
          lastPlayedDate: DateTime(2026, 12, 20, 19, 30, 0, millisekunde, 500).toUtc()),
      );
      expect(h?.text, 'Verlässt aimflix am $datum');
    }
  });

  late _Client client;
  late Dio dio;
  const url = 'https://kino.test/JavaScriptInjector/private.js';
  setUp(() {
    client = _Client();
    dio = _Http();
    when(() => client.baseUrl).thenReturn('https://kino.test/');
    when(() => client.userId).thenReturn('elias');
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => client.accessToken).thenReturn(null);
    when(() => client.deviceInfo).thenReturn(const DeviceInfo(
      id: 'tv', name: 'TV', appName: 'aimflix', appVersion: '1',
    ));
  });
  test('Ladefehler ergibt leere Liste', () async {
    when(() => client.userId).thenReturn('offline');
    when(() => dio.get<String>(url, options: any(named: 'options'))).thenThrow(StateError('offline'));
    expect(await aimflixAbschiedLaden(client, dio: dio), isEmpty);
    verify(() => dio.get<String>(url, options: any(named: 'options'))).called(1);
  });
  test('zweiter Aufruf in derselben Sitzung lädt nicht neu', () async {
    final antwort = Completer<Response<String>>();
    when(() => dio.get<String>(url, options: any(named: 'options'))).thenAnswer((_) => antwort.future);
    final erster = aimflixAbschiedLaden(client, dio: dio);
    final zweiter = aimflixAbschiedLaden(client, dio: dio);
    antwort.complete(Response(requestOptions: RequestOptions(path: url), statusCode: 200,
      data: 'window.aimflixAbschied={"abc":"2026-12-28"};'));
    for (final liste in [await erster, await zweiter, await aimflixAbschiedLaden(client, dio: dio)]) {
      expect(liste, {'abc': tag});
    }
    verify(() => dio.get<String>(url, options: any(named: 'options'))).called(1);
  });

  test('kaputte Antwort wird erneut geladen, Nutzer haben getrennte Listen', () async {
    var skript = 'window.aimflixAbschied={kaputt};';
    when(() => client.userId).thenReturn('eins');
    when(() => dio.get<String>(url, options: any(named: 'options'))).thenAnswer((_) async =>
        Response(requestOptions: RequestOptions(path: url), statusCode: 200, data: skript));
    expect(await aimflixAbschiedLaden(client, dio: dio), isEmpty);
    skript = 'window.aimflixAbschied={"a":"2026-12-28"};';
    expect(await aimflixAbschiedLaden(client, dio: dio), {'a': tag});
    when(() => client.userId).thenReturn('zwei');
    skript = 'window.aimflixAbschied={};';
    expect(await aimflixAbschiedLaden(client, dio: dio), isEmpty);
    when(() => client.userId).thenReturn('eins');
    expect(await aimflixAbschiedLaden(client, dio: dio), {'a': tag});
    verify(() => dio.get<String>(url, options: any(named: 'options'))).called(3);
  });
}
