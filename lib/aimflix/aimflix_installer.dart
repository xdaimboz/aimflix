import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../data/services/app_update_service.dart';
import 'aimflix_update.dart';

enum AimflixInstallErgebnis { gestartet, berechtigungFehlt, downloadFehler, installationFehler, abgebrochen, unklar }

class AimflixInstaller {
  AimflixInstaller({
    MethodChannel? kanal,
    HttpClient Function()? httpClient,
    Future<Directory> Function()? ordner,
  }) : _kanal = kanal ?? const MethodChannel('de.xdaimboz.aimflix/update'),
       _httpClient = httpClient ?? (() => HttpClient()),
       _ordner = ordner ?? getTemporaryDirectory;

  final MethodChannel _kanal;
  final HttpClient Function() _httpClient;
  final Future<Directory> Function() _ordner;
  static const _timeout = Duration(seconds: 30);
  // Manueller und automatischer Dialog teilen sich dieselbe temporäre Datei.
  static bool _aktiv = false;
  static Future<void>? _bereinigung;
  HttpClient? _client;
  bool _abgebrochen = false;

  Future<File> _apkDatei() async =>
      File.fromUri((await _ordner()).uri.resolve('aimflix-update.apk'));

  Future<void> aufraeumen() {
    if (_aktiv) return Future<void>.value();
    return _bereinigung ??= _alteDateiLoeschen().whenComplete(() {
      _bereinigung = null;
    });
  }

  Future<void> _alteDateiLoeschen() async {
    try {
      final apk = await _apkDatei();
      if (await apk.exists()) await apk.delete();
    } catch (e) {
      debugPrint('aimflix-update: Startbereinigung fehlgeschlagen ($e)');
    }
  }

  void abbrechen() {
    _abgebrochen = true;
    _clientSchliessen();
  }

  void _clientSchliessen() {
    _client?.close(force: true);
    _client = null;
  }

  Future<AimflixInstallErgebnis> aktualisieren(
    DesktopUpdateInfo info, {
    void Function(double)? fortschritt,
    void Function()? installationBeginnt,
  }) async {
    if (_aktiv) return AimflixInstallErgebnis.abgebrochen;
    _aktiv = true;
    _abgebrochen = false;
    File? apk;
    try {
      if (!aimflixDownloadErlaubt(info.downloadUri)) return AimflixInstallErgebnis.downloadFehler;
      await _bereinigung;
      if (await _kanal.invokeMethod<bool>('darfInstallieren') != true) {
        if (_abgebrochen) return AimflixInstallErgebnis.abgebrochen;
        try {
          await _kanal.invokeMethod<void>('berechtigungOeffnen');
        } on PlatformException catch (e) {
          debugPrint('aimflix-update: Einstellungen nicht erreichbar ($e)');
        }
        return AimflixInstallErgebnis.berechtigungFehlt;
      }
      apk = await _apkDatei();
      if (_abgebrochen) return AimflixInstallErgebnis.abgebrochen;
      final client = _httpClient()
        ..connectionTimeout = _timeout
        ..autoUncompress = false;
      _client = client;
      var laenge = -1;
      var geladen = 0;
      var prozent = -1;
      final datei = await apk.open(mode: FileMode.write);
      try {
        for (var versuch = 0;; versuch++) {
          if (_abgebrochen) return AimflixInstallErgebnis.abgebrochen;
          try {
            final antwort = await _abrufen(client, info.downloadUri, ab: laenge > 0 ? geladen : 0);
            if (antwort.statusCode == HttpStatus.partialContent) {
              final bereich = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$')
                  .firstMatch(antwort.headers.value(HttpHeaders.contentRangeHeader) ?? '');
              if (bereich == null || int.tryParse(bereich[1]!) != geladen ||
                  int.tryParse(bereich[2]!) != laenge - 1 || int.tryParse(bereich[3]!) != laenge) {
                throw const FormatException('Fortsetzung passt nicht');
              }
            } else {
              if (geladen > 0) {
                await datei.truncate(0);
                await datei.setPosition(0);
                geladen = 0;
              }
              laenge = antwort.contentLength;
              if (laenge < 0 && info.digest == null) {
                throw const FormatException('Prüfsumme und Dateilänge fehlen');
              }
            }
            await for (final block in antwort.timeout(_timeout)) {
              if (_abgebrochen) return AimflixInstallErgebnis.abgebrochen;
              if (laenge >= 0 && geladen + block.length > laenge) throw const FormatException();
              await datei.writeFrom(block);
              geladen += block.length;
              if (laenge > 0 && geladen * 100 ~/ laenge != prozent) {
                prozent = geladen * 100 ~/ laenge;
                fortschritt?.call(geladen / laenge);
              }
            }
            break;
          } catch (e) {
            if (_abgebrochen) return AimflixInstallErgebnis.abgebrochen;
            if (versuch >= 3 || (laenge >= 0 && geladen >= laenge) ||
                (e is! HttpException && e is! SocketException && e is! TimeoutException)) {
              rethrow;
            }
            debugPrint('aimflix-update: Abbruch bei $geladen von $laenge Bytes, setze fort ($e)');
          }
        }
      } finally {
        await datei.close();
      }
      _clientSchliessen();
      if (_abgebrochen) return AimflixInstallErgebnis.abgebrochen;
      if (geladen == 0 || (laenge >= 0 && geladen != laenge)) {
        debugPrint('aimflix-update: Download unvollständig ($geladen von $laenge Bytes)');
        return AimflixInstallErgebnis.downloadFehler;
      }
      if (info.digest != null) {
        final hash = await sha256.bind(apk.openRead()).first;
        if ('sha256:$hash' != info.digest!.toLowerCase()) return AimflixInstallErgebnis.downloadFehler;
      }
      if (_abgebrochen) return AimflixInstallErgebnis.abgebrochen;
      installationBeginnt?.call();
      try {
        final installiert = await _kanal.invokeMethod<bool>('installieren', {'pfad': apk.path})
            .timeout(const Duration(minutes: 5));
        return installiert == true ? AimflixInstallErgebnis.gestartet : AimflixInstallErgebnis.installationFehler;
      } on TimeoutException {
        return AimflixInstallErgebnis.unklar;
      } on PlatformException catch (e) {
        debugPrint('aimflix-update: Installation fehlgeschlagen ($e)');
        return AimflixInstallErgebnis.installationFehler;
      }
    } catch (e) {
      debugPrint('aimflix-update: $e');
      return _abgebrochen ? AimflixInstallErgebnis.abgebrochen : AimflixInstallErgebnis.downloadFehler;
    } finally {
      _clientSchliessen();
      try {
        if (apk != null && await apk.exists()) await apk.delete();
      } on FileSystemException {
        // Der nächste Versuch entfernt auch eine zurückgebliebene Datei.
      } finally {
        _aktiv = false;
      }
    }
  }

  Future<HttpClientResponse> _abrufen(HttpClient client, Uri uri, {int ab = 0}) async {
    for (var i = 0; i <= 5; i++) {
      final request = await client.getUrl(uri).timeout(_timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (ab > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$ab-');
      final antwort = await request.close().timeout(_timeout);
      if (antwort.statusCode == HttpStatus.ok ||
          (ab > 0 && antwort.statusCode == HttpStatus.partialContent)) {
        return antwort;
      }
      if (!const {301, 302, 303, 307, 308}.contains(antwort.statusCode)) {
        throw FormatException('HTTP ${antwort.statusCode}');
      }
      final ziel = antwort.headers.value(HttpHeaders.locationHeader);
      if (ziel == null) throw const FormatException('Weiterleitungsziel fehlt');
      uri = uri.resolve(ziel);
      if (!aimflixDownloadErlaubt(uri)) {
        throw const FormatException('Unzulässige Weiterleitung');
      }
      await antwort.drain<void>().timeout(_timeout);
    }
    throw const FormatException('Zu viele Weiterleitungen');
  }
}
