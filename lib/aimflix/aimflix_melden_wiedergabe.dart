import 'dart:async';

import 'package:dio/dio.dart';
import 'package:server_core/server_core.dart';

import 'aimflix_featured.dart';
import 'aimflix_melden_regeln.dart';

final aimflixMeldeWiedergabe = AimflixMeldeWiedergabe();

class AimflixMeldeWiedergabe {
  AimflixMeldeWiedergabe({this.httpErzeugen = aimflixFeaturedHttp});

  final Dio Function() httpErzeugen;
  Timer? _timer;
  Dio? _http;
  (String, String?, String)? _konto;
  Map<String, dynamic>? _letzte;
  final _fehler = <String>[];

  (String, String?, String) _kennung(MediaServerClient client) =>
      (client.baseUrl, client.userId, client.deviceInfo.id);

  void spielstatus(MediaServerClient client, bool spielt) {
    final konto = _kennung(client);
    if (_konto != konto) {
      stoppen();
      _konto = konto;
      _fehler.clear();
      _letzte = null;
    }
    final (server, nutzer, geraet) = konto;
    if (!spielt || nutzer == null || nutzer.isEmpty || geraet.isEmpty) {
      stoppen();
      return;
    }
    if (_timer != null) return;

    final basis = server.replaceFirst(RegExp(r'/+$'), '');
    var laedt = false;
    Future<void> abrufen(Timer timer) async {
      if (_kennung(client) != konto) {
        stoppen();
        return;
      }
      if (laedt) return;
      laedt = true;
      try {
        final http = _http ??= httpErzeugen();
        final antwort = await http.get<List<dynamic>>(
          '$basis/Sessions',
          queryParameters: {'deviceId': geraet},
          options: Options(headers: serverAuthHeaders(client), followRedirects: false),
        );
        if (!timer.isActive || _kennung(client) != konto || antwort.statusCode != 200) return;
        for (final s in antwort.data ?? const []) {
          if (s is! Map<String, dynamic> || s['DeviceId'] != geraet ||
              (s['UserId'] != null && s['UserId'] != nutzer)) {
            continue;
          }
          final daten = wiedergabeAusSitzung(s, DateTime.now(), _letzte);
          if (daten == null) continue;
          _letzte = daten;
          break;
        }
      } catch (_) {
        // Fehlende Sitzungsrechte und Netzaussetzer dürfen den Player nicht stören.
      } finally {
        laedt = false;
      }
    }

    _timer = Timer(const Duration(seconds: 3), () {
      final timer = Timer.periodic(const Duration(seconds: 15), abrufen);
      _timer = timer;
      unawaited(abrufen(timer));
    });
  }

  void stoppen() {
    _timer?.cancel();
    _timer = null;
    _http?.close(force: true);
    _http = null;
  }

  void merkeFehler(String text) {
    final sauber = kuerzen(ohneTokens(text), maxFehlerText);
    if (sauber.isEmpty) return;
    _fehler.add(sauber);
    if (_fehler.length > maxFehler) _fehler.removeAt(0);
  }

  Map<String, dynamic> fuerMeldung(MediaServerClient client, DateTime jetzt) {
    if (_konto != _kennung(client)) return {};
    return {
      'fehler': List.of(_fehler),
      'wiedergabe': wiedergabeFrisch(_letzte, jetzt) ? _letzte : null,
    };
  }
}
