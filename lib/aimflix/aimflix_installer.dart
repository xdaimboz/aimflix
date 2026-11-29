import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../data/services/app_update_service.dart';
import 'aimflix_update.dart';

enum AimflixInstallErgebnis { gestartet, berechtigungFehlt, downloadFehler, abgebrochen }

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

  Future<AimflixInstallErgebnis> aktualisieren(
    DesktopUpdateInfo info, {void Function(double)? fortschritt}
  ) async {
    if (_aktiv) return AimflixInstallErgebnis.abgebrochen;
    _aktiv = true;
    File? apk;
    HttpClient? client;
    var uebergeben = false;
    try {
      if (!aimflixDownloadErlaubt(info.downloadUri)) return AimflixInstallErgebnis.downloadFehler;
      if (await _kanal.invokeMethod<bool>('darfInstallieren') != true) {
        await _kanal.invokeMethod<void>('berechtigungOeffnen');
        return AimflixInstallErgebnis.berechtigungFehlt;
      }
      final ordner = await _ordner();
      apk = File.fromUri(ordner.uri.resolve('aimflix-update.apk'));
      if (await apk.exists()) await apk.delete();
      client = _httpClient()..connectionTimeout = _timeout;
      var laenge = -1;
      var geladen = 0;
      var prozent = -1;
      // Gepuffert schreiben und den Balken nur je volles Prozent melden.
      var datei = apk.openWrite();
      try {
        for (var versuch = 0;; versuch++) {
          final antwort = await _abrufen(client, info.downloadUri, ab: geladen);
          if (antwort.statusCode == HttpStatus.partialContent) {
            // Fortsetzung nur, wenn der Server genau ab hier und dieselbe Datei liefert.
            final bereich = RegExp(r'^bytes (\d+)-\d+/(\d+)$')
                .firstMatch(antwort.headers.value(HttpHeaders.contentRangeHeader) ?? '');
            if (bereich == null || int.parse(bereich[1]!) != geladen ||
                int.parse(bereich[2]!) != laenge) {
              throw const HttpException('Fortsetzung passt nicht');
            }
          } else {
            // Erster Abruf oder Server ohne Range-Unterstützung: von vorn.
            if (geladen > 0) {
              await datei.close();
              datei = apk.openWrite();
              geladen = 0;
            }
            laenge = antwort.contentLength;
          }
          try {
            await for (final block in antwort.timeout(_timeout)) {
              geladen += block.length;
              if (laenge >= 0 && geladen > laenge) throw const FormatException();
              datei.add(block);
              if (laenge > 0 && geladen * 100 ~/ laenge != prozent) {
                prozent = geladen * 100 ~/ laenge;
                fortschritt?.call(geladen / laenge);
              }
            }
            break;
          } on FormatException {
            rethrow;
          } catch (e) {
            // Abbruch mitten im Download (WLAN, Gegenstelle): bis zu 3-mal fortsetzen.
            if (versuch >= 3 || laenge <= 0 || geladen >= laenge) rethrow;
            debugPrint('aimflix-update: Abbruch bei $geladen von $laenge Bytes, setze fort ($e)');
          }
        }
      } finally {
        await datei.close();
      }
      if (geladen == 0 || (laenge >= 0 && geladen != laenge)) {
        debugPrint('aimflix-update: Download unvollständig ($geladen von $laenge Bytes)');
        return AimflixInstallErgebnis.downloadFehler;
      }
      uebergeben = await _kanal.invokeMethod<bool>('installieren', {'pfad': apk.path}) == true;
      if (!uebergeben) debugPrint('aimflix-update: Android hat die Installation nicht angenommen');
      return uebergeben ? AimflixInstallErgebnis.gestartet : AimflixInstallErgebnis.downloadFehler;
    } catch (e) {
      debugPrint('aimflix-update: $e');
      return AimflixInstallErgebnis.downloadFehler;
    } finally {
      client?.close(force: true);
      try {
        if (!uebergeben && apk != null && await apk.exists()) await apk.delete();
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
      if (ab > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$ab-');
      final antwort = await request.close().timeout(_timeout);
      if (antwort.statusCode == HttpStatus.ok ||
          (ab > 0 && antwort.statusCode == HttpStatus.partialContent)) {
        return antwort;
      }
      if (!const {301, 302, 303, 307, 308}.contains(antwort.statusCode)) {
        throw HttpException('HTTP ${antwort.statusCode}', uri: uri);
      }
      final ziel = antwort.headers.value(HttpHeaders.locationHeader);
      if (ziel == null) throw const HttpException('Weiterleitungsziel fehlt');
      uri = uri.resolve(ziel);
      if (!aimflixDownloadErlaubt(uri)) {
        throw const HttpException('Unzulässige Weiterleitung');
      }
      await antwort.drain<void>().timeout(_timeout);
    }
    throw const HttpException('Zu viele Weiterleitungen');
  }
}
