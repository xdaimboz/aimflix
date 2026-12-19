import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/aimflix/aimflix_melden_wiedergabe.dart';
import 'package:server_core/server_core.dart';

class _Client extends Mock implements MediaServerClient {}
class _Http extends Mock implements Dio {}

void main() {
  const url = 'https://kino.test/Sessions';
  const eigene = {
    'DeviceId': 'tv', 'UserId': 'eins', 'NowPlayingItem': {'Id': 'film'},
    'PlayState': {'PlayMethod': 'DirectPlay'},
  };
  late _Client client;
  late _Http http;
  late AimflixMeldeWiedergabe daten;
  late List<Map<String, dynamic>> anfragen;
  late Future<List<dynamic>> Function() antwort;

  setUpAll(() {
    registerFallbackValue(Options());
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() {
    client = _Client();
    http = _Http();
    daten = AimflixMeldeWiedergabe(httpErzeugen: () => http);
    anfragen = [];
    antwort = () async => <dynamic>[
      {...eigene, 'DeviceId': 'anderes', 'NowPlayingItem': {'Id': 'fremd'}},
      {...eigene, 'UserId': 'zwei', 'NowPlayingItem': {'Id': 'anderesProfil'}},
      {'DeviceId': 'tv'},
      eigene,
    ];
    when(() => client.baseUrl).thenReturn('https://kino.test/');
    when(() => client.userId).thenReturn('eins');
    when(() => client.deviceInfo).thenReturn(const DeviceInfo(
      id: 'tv', name: 'TV', appName: 'aimflix', appVersion: '1.4.0',
    ));
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => client.accessToken).thenReturn('testwert');
    when(() => http.get<List<dynamic>>(
      url,
      queryParameters: any<Map<String, dynamic>>(named: 'queryParameters'),
      options: any<Options>(named: 'options'),
    )).thenAnswer((aufruf) async {
      anfragen.add(aufruf.namedArguments[#queryParameters] as Map<String, dynamic>);
      return Response<List<dynamic>>(
        requestOptions: RequestOptions(path: url), statusCode: 200, data: await antwort(),
      );
    });
  });

  tearDown(() => daten.stoppen());

  testWidgets('nur eigene Sitzung, erste Abfrage nach 3 s, danach alle 15 s bis Pause', (tester) async {
    daten.spielstatus(client, false);
    await tester.pump(const Duration(seconds: 20));
    expect(anfragen, isEmpty);
    daten.spielstatus(client, true);
    await tester.pump(const Duration(seconds: 2));
    expect(anfragen, isEmpty);
    daten.spielstatus(client, true);
    await tester.pump(const Duration(seconds: 1));
    expect(anfragen, [{'deviceId': 'tv'}]);
    final w = daten.fuerMeldung(client, DateTime.now())['wiedergabe'];
    expect(w['titel']['id'], 'film');
    expect(w['art'], 'direkt');
    await tester.pump(const Duration(seconds: 14));
    expect(anfragen, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(anfragen, hasLength(2));
    daten.spielstatus(client, false);
    await tester.pump(const Duration(seconds: 30));
    expect(anfragen, hasLength(2));
    expect(daten.fuerMeldung(client, DateTime.now())['wiedergabe'], isNotNull);
    expect(daten.fuerMeldung(client, DateTime.now().add(const Duration(hours: 3)))['wiedergabe'], isNull);
  });

  testWidgets('Abbruch vor dem ersten Abruf und verspätete Antwort nach Stopp', (tester) async {
    daten.spielstatus(client, true);
    daten.stoppen();
    await tester.pump(const Duration(seconds: 3));
    expect(anfragen, isEmpty);
    final spaet = Completer<List<dynamic>>();
    antwort = () => spaet.future;
    daten.spielstatus(client, true);
    await tester.pump(const Duration(seconds: 3));
    expect(anfragen, hasLength(1));
    daten.stoppen();
    spaet.complete([eigene]);
    await tester.pump();
    expect(daten.fuerMeldung(client, DateTime.now())['wiedergabe'], isNull);
  });

  testWidgets('Aussetzer wird erneut versucht, Profilwechsel übernimmt keine Daten', (tester) async {
    antwort = () async => throw StateError('offline');
    daten.spielstatus(client, true);
    daten.merkeFehler('Testfehler');
    await tester.pump(const Duration(seconds: 3));
    expect(daten.fuerMeldung(client, DateTime.now())['wiedergabe'], isNull);
    antwort = () async => [eigene];
    await tester.pump(const Duration(seconds: 15));
    expect(daten.fuerMeldung(client, DateTime.now())['wiedergabe'], isNotNull);
    when(() => client.userId).thenReturn('zwei');
    expect(daten.fuerMeldung(client, DateTime.now()), isEmpty);
    await tester.pump(const Duration(seconds: 15));
    expect(anfragen, hasLength(2));
    daten.stoppen();
  });

  test('Fehlerpuffer bereinigt sofort und behält höchstens zehn Einträge', () {
    daten.spielstatus(client, false);
    for (var i = 0; i < 11; i++) {
      daten.merkeFehler('Fehler $i token=x');
    }
    daten.merkeFehler('\t');
    expect(daten.fuerMeldung(client, DateTime.now())['fehler'],
        [for (var i = 1; i < 11; i++) 'Fehler $i token=<entfernt>']);
    when(() => client.baseUrl).thenReturn('https://andere.test');
    expect(daten.fuerMeldung(client, DateTime.now()), isEmpty);
  });
}
