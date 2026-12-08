import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart' show Mock, verify, when;
import 'package:moonfin/aimflix/aimflix_installer.dart';
import 'package:moonfin/data/services/app_update_service.dart';

class _Headers extends Mock implements HttpHeaders {}

class _Request extends Mock implements HttpClientRequest {}

class UpdateTestAntwort extends Stream<List<int>> implements HttpClientResponse {
  UpdateTestAntwort(this.daten, {this.statusCode = 200, int? laenge, String? ziel,
      String? bereich, String? kodierung, this.abbruch = false})
      : contentLength = laenge ?? daten.length {
    when(() => headers.value(HttpHeaders.locationHeader)).thenReturn(ziel);
    when(() => headers.value(HttpHeaders.contentRangeHeader)).thenReturn(bereich);
    when(() => headers.value(HttpHeaders.contentEncodingHeader)).thenReturn(kodierung);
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
  UpdateTestClient(this.antwort, {this.verbindungsfehlerBei});
  final HttpClientResponse Function(Uri) antwort;
  final int? verbindungsfehlerBei;
  final List<Uri> aufrufe = [];
  final List<HttpClientRequest> anfragen = [];
  final List<HttpHeaders> kopfzeilen = [];

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    aufrufe.add(url);
    if (aufrufe.length == verbindungsfehlerBei) throw const SocketException('offline');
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
  final installierteBytes = <int>[];
  Completer<bool>? kanalAntwort;
  var einstellungenFehlen = false;
  final aufrufe = <MethodCall>[];
  final fortschritt = <double>[];
  final uri = Uri.https('github.com', '/release/aimflix.apk');

  Future<AimflixInstallErgebnis> start({Uri? quelle, String? digest, void Function(double)? melden}) =>
      installer.aktualisieren(DesktopUpdateInfo(
        version: 'v1.1.0', downloadUri: quelle ?? uri, releaseNotesUrl: '', digest: digest,
      ), fortschritt: melden ?? fortschritt.add);

  setUp(() async {
    ordner = await Directory.systemTemp.createTemp('aimflix-update-');
    datei = File.fromUri(ordner.uri.resolve('aimflix-update.apk'));
    client = UpdateTestClient((_) => UpdateTestAntwort([1, 2, 3]));
    installer = AimflixInstaller(kanal: kanal, httpClient: () => client, ordner: () async => ordner);
    aufrufe.clear();
    fortschritt.clear();
    erlaubt = true;
    uebergeben = true;
    installierteBytes.clear();
    kanalAntwort = null;
    einstellungenFehlen = false;
    messenger.setMockMethodCallHandler(kanal, (MethodCall call) async {
      aufrufe.add(call);
      if (call.method == 'installieren') {
        installierteBytes.addAll(datei.readAsBytesSync());
        return kanalAntwort?.future ?? Future.value(uebergeben);
      }
      if (call.method == 'berechtigungOeffnen' && einstellungenFehlen) {
        throw PlatformException(code: 'einstellungen');
      }
      return switch (call.method) {
        'darfInstallieren' => erlaubt,
        'berechtigungOeffnen' => null,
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
    expect(installierteBytes, [1, 2, 3]);
    expect(await datei.exists(), isFalse);
    expect(fortschritt.last, 1.0);
  });

  test('Abbruch mitten im Download wird per Range fortgesetzt', () async {
    var abruf = 0;
    client = UpdateTestClient((_) => ++abruf == 1
        ? UpdateTestAntwort([1, 2], laenge: 4, abbruch: true)
        : UpdateTestAntwort([3, 4], statusCode: 206, laenge: 2, bereich: 'bytes 2-3/4'));
    expect(await start(), AimflixInstallErgebnis.gestartet);
    expect(installierteBytes, [1, 2, 3, 4]);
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

  test('200 nach Teilbytes ersetzt den bisherigen Inhalt', () async {
    var abruf = 0;
    client = UpdateTestClient((_) => ++abruf == 1
        ? UpdateTestAntwort([8, 9], laenge: 4, abbruch: true)
        : UpdateTestAntwort([1]));
    expect(await start(), AimflixInstallErgebnis.gestartet);
    expect(installierteBytes, [1]);
  });

  test('Verbindungsfehler beim Fortsetzen behält den Offset', () async {
    var abruf = 0;
    client = UpdateTestClient((_) => ++abruf == 1
        ? UpdateTestAntwort([1], laenge: 2, abbruch: true)
        : UpdateTestAntwort([2], statusCode: 206, bereich: 'bytes 1-1/2'),
        verbindungsfehlerBei: 2);
    expect(await start(), AimflixInstallErgebnis.gestartet);
    expect(installierteBytes, [1, 2]);
    expect(client.aufrufe, [uri, uri, uri]);
    verify(() => client.kopfzeilen.last.set(HttpHeaders.rangeHeader, 'bytes=1-')).called(1);
  });

  test('gzip-Header verändert die übertragenen APK-Bytes nicht', () async {
    client = UpdateTestClient((_) => UpdateTestAntwort([1, 2], kodierung: 'gzip'));
    expect(await start(), AimflixInstallErgebnis.gestartet);
    verify(() => client.autoUncompress = false).called(1);
    verify(() => client.kopfzeilen.single.set(HttpHeaders.acceptEncodingHeader, 'identity')).called(1);
    expect(installierteBytes, [1, 2]);
  });

  test('SHA-256 sichert auch eine APK ohne Content-Length ab', () async {
    client = UpdateTestClient((_) => UpdateTestAntwort([1, 2], laenge: -1));
    expect(await start(digest: 'sha256:${sha256.convert([1, 2])}'), AimflixInstallErgebnis.gestartet);
  });

  test('falscher SHA-256 verwirft auch eine APK mit passender Länge', () async {
    expect(await start(digest: 'sha256:${sha256.convert([9])}'), AimflixInstallErgebnis.downloadFehler);
    expect(await datei.exists(), isFalse);
    expect(installierteBytes, isEmpty);
  });

  test('ohne SHA-256 und Länge wird die APK verworfen', () async {
    client = UpdateTestClient((_) => UpdateTestAntwort([1], laenge: -1));
    expect(await start(), AimflixInstallErgebnis.downloadFehler);
    expect(await datei.exists(), isFalse);
    expect(installierteBytes, isEmpty);
  });

  test('Startbereinigung entfernt die alte APK', () async {
    await datei.writeAsBytes([9]);
    await installer.aufraeumen();
    expect(await datei.exists(), isFalse);
  });

  test('Startbereinigung lässt einen laufenden Versuch in Ruhe', () async {
    late Future<void> bereinigung;
    expect(await start(melden: (_) {
      bereinigung = installer.aufraeumen();
    }), AimflixInstallErgebnis.gestartet);
    await bereinigung;
    expect(installierteBytes, [1, 2, 3]);
    expect(await datei.exists(), isFalse);
  });

  test('fehlende Einstellungsseite bleibt ein Berechtigungsfehler', () async {
    erlaubt = false;
    einstellungenFehlen = true;
    expect(await start(), AimflixInstallErgebnis.berechtigungFehlt);
    expect(client.aufrufe, isEmpty);
  });

  test('Abbrechen schließt den Client und löscht den Teildownload', () async {
    client = UpdateTestClient((_) => UpdateTestAntwort([1], laenge: 2, abbruch: true));
    expect(await start(melden: (_) => installer.abbrechen()), AimflixInstallErgebnis.abgebrochen);
    expect(client.aufrufe, [uri]);
    verify(() => client.close(force: true)).called(1);
    expect(await datei.exists(), isFalse);
    expect(installierteBytes, isEmpty);
  });

  test('nach fünf Minuten ohne Android-Ergebnis wird aufgeräumt', () async {
    kanalAntwort = Completer<bool>();
    final ergebnis = await runZoned(() => start(), zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, dauer, callback) => parent.createTimer(
        zone, dauer == const Duration(minutes: 5) ? Duration.zero : dauer, callback,
      ),
    ));
    expect(ergebnis, AimflixInstallErgebnis.abgebrochen);
    expect(await datei.exists(), isFalse);
    kanalAntwort!.complete(true);
  });

  test('verkürzter Download wird gelöscht', () async {
    client = UpdateTestClient((_) => UpdateTestAntwort([1], laenge: 2));
    expect(await start(), AimflixInstallErgebnis.downloadFehler);
    expect(await datei.exists(), isFalse);
    expect(aufrufe.map((c) => c.method), ['darfInstallieren']);
  });

  test('abgelehnte Installation meldet Fehler und räumt auf', () async {
    uebergeben = false;
    expect(await start(), AimflixInstallErgebnis.installationFehler);
    expect(await datei.exists(), isFalse);
  });

  test('fremder Host löst weder Abruf noch Kanalaufruf aus', () async {
    expect(await start(quelle: Uri.https('evil.example', '/aimflix.apk')), AimflixInstallErgebnis.downloadFehler);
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
      expect(await datei.exists(), isFalse);
      expect(aufrufe.any((c) => c.method == 'installieren'), erlaubt);
    });
  }
}
