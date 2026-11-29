import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart' show Mock, verify, when;
import 'package:moonfin/aimflix/aimflix_installer.dart';
import 'package:moonfin/data/services/app_update_service.dart';

class _Headers extends Mock implements HttpHeaders {}

class _Request extends Mock implements HttpClientRequest {}

class UpdateTestAntwort extends Stream<List<int>> implements HttpClientResponse {
  UpdateTestAntwort(this.daten, {this.statusCode = 200, int? laenge, String? ziel,
      String? bereich, this.abbruch = false})
      : contentLength = laenge ?? daten.length {
    when(() => headers.value(HttpHeaders.locationHeader)).thenReturn(ziel);
    when(() => headers.value(HttpHeaders.contentRangeHeader)).thenReturn(bereich);
  }

  final List<int> daten;
  /// Nach den Daten bricht die Verbindung ab (wie ein WLAN-Aussetzer).
  final bool abbruch;
  @override
  final int statusCode;
  @override
  final int contentLength;
  @override
  final HttpHeaders headers = _Headers();
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData, {
    Function? onError, void Function()? onDone, bool? cancelOnError,
  }) => (abbruch
      ? Stream<List<int>>.fromFutures([
          Future.value(daten),
          Future<List<int>>.error(const HttpException('Connection closed while receiving data')),
        ])
      : Stream<List<int>>.value(daten)).listen(
    onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class UpdateTestClient extends Mock implements HttpClient {
  UpdateTestClient(this.antwort);
  final HttpClientResponse Function(Uri) antwort;
  final aufrufe = <Uri>[];
  final anfragen = <HttpClientRequest>[];
  final kopfzeilen = <HttpHeaders>[];

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    aufrufe.add(url);
    final request = _Request();
    final kopf = _Headers();
    kopfzeilen.add(kopf);
    when(() => request.headers).thenReturn(kopf);
    when(() => request.close()).thenAnswer((_) async => antwort(url));
    anfragen.add(request);
    return request;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const kanal = MethodChannel('test/aimflix/update');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory ordner;
  late File datei;
  late UpdateTestClient client;
  late AimflixInstaller installer;
  var erlaubt = true;
  var uebergeben = true;
  final aufrufe = <MethodCall>[];
  final fortschritt = <double>[];
  final uri = Uri.https('github.com', '/release/aimflix.apk');

  Future<AimflixInstallErgebnis> start([Uri? quelle]) =>
      installer.aktualisieren(DesktopUpdateInfo(
        version: 'v1.1.0', downloadUri: quelle ?? uri, releaseNotesUrl: '',
      ), fortschritt: fortschritt.add);

  setUp(() async {
    ordner = await Directory.systemTemp.createTemp('aimflix-update-');
    datei = File.fromUri(ordner.uri.resolve('aimflix-update.apk'));
    client = UpdateTestClient((_) => UpdateTestAntwort([1, 2, 3]));
    installer = AimflixInstaller(kanal: kanal, httpClient: () => client, ordner: () async => ordner);
    aufrufe.clear();
    fortschritt.clear();
    erlaubt = true;
    uebergeben = true;
    messenger.setMockMethodCallHandler(kanal, (MethodCall call) async {
      aufrufe.add(call);
      return switch (call.method) {
        'darfInstallieren' => erlaubt,
        'berechtigungOeffnen' => null,
        'installieren' => uebergeben,
        _ => throw UnsupportedError(call.method),
      };
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(kanal, null);
    await ordner.delete(recursive: true);
  });

  test('fehlende Berechtigung öffnet Einstellungen vor dem Download', () async {
    erlaubt = false;
    expect(await start(), AimflixInstallErgebnis.berechtigungFehlt);
    expect(aufrufe.map((c) => c.method), ['darfInstallieren', 'berechtigungOeffnen']);
    expect(client.aufrufe, isEmpty);
  });

  test('vollständige APK ersetzt alte Datei und geht an Android', () async {
    await datei.writeAsBytes([9, 9, 9, 9]);
    expect(await start(), AimflixInstallErgebnis.gestartet);
    expect(aufrufe.last.method, 'installieren');
    expect(aufrufe.last.arguments, {'pfad': datei.path});
    expect(await datei.readAsBytes(), [1, 2, 3]);
    expect(fortschritt.last, 1.0);
  });

  test('Abbruch mitten im Download wird per Range fortgesetzt', () async {
    var abruf = 0;
    client = UpdateTestClient((_) => ++abruf == 1
        ? UpdateTestAntwort([1, 2], laenge: 4, abbruch: true)
        : UpdateTestAntwort([3, 4], statusCode: 206, laenge: 2, bereich: 'bytes 2-3/4'));
    expect(await start(), AimflixInstallErgebnis.gestartet);
    expect(await datei.readAsBytes(), [1, 2, 3, 4]);
    verify(() => client.kopfzeilen[1].set(HttpHeaders.rangeHeader, 'bytes=2-')).called(1);
    expect(fortschritt.last, 1.0);
  });

  test('unpassende Fortsetzung wird nicht angehängt', () async {
    var abruf = 0;
    client = UpdateTestClient((_) => ++abruf == 1
        ? UpdateTestAntwort([1, 2], laenge: 4, abbruch: true)
        : UpdateTestAntwort([9, 9], statusCode: 206, laenge: 2, bereich: 'bytes 0-1/4'));
    expect(await start(), AimflixInstallErgebnis.downloadFehler);
    expect(await datei.exists(), isFalse);
  });

  test('verkürzter Download wird gelöscht', () async {
    client = UpdateTestClient((_) => UpdateTestAntwort([1], laenge: 2));
    expect(await start(), AimflixInstallErgebnis.downloadFehler);
    expect(await datei.exists(), isFalse);
    expect(aufrufe.map((c) => c.method), ['darfInstallieren']);
  });

  test('abgelehnte Installation meldet Fehler und räumt auf', () async {
    uebergeben = false;
    expect(await start(), AimflixInstallErgebnis.downloadFehler);
    expect(await datei.exists(), isFalse);
  });

  test('fremder Host löst weder Abruf noch Kanalaufruf aus', () async {
    expect(await start(Uri.https('evil.example', '/aimflix.apk')), AimflixInstallErgebnis.downloadFehler);
    expect(client.aufrufe, isEmpty);
    expect(aufrufe, isEmpty);
  });

  for (final erlaubt in [true, false]) {
    test('Weiterleitung auf ${erlaubt ? "erlaubten" : "fremden"} Host', () async {
      final ziel = Uri.https(erlaubt ? 'release-assets.githubusercontent.com' : 'evil.example', '/asset');
      client = UpdateTestClient((url) => url == uri
          ? UpdateTestAntwort([], statusCode: 302, ziel: ziel.toString())
          : UpdateTestAntwort([1]));
      expect(await start(), erlaubt ? AimflixInstallErgebnis.gestartet : AimflixInstallErgebnis.downloadFehler);
      expect(client.aufrufe, [uri, if (erlaubt) ziel]);
      for (final request in client.anfragen) {
        verify(() => request.followRedirects = false).called(1);
      }
      expect(await datei.exists(), erlaubt);
      expect(aufrufe.any((c) => c.method == 'installieren'), erlaubt);
    });
  }
}
