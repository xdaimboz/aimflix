import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:server_core/server_core.dart';

import 'aimflix_featured.dart';

final _zuweisung = RegExp(r'\bwindow\.aimflixAbschied\s*=\s*(\{[^}]*\})');
final _datum = RegExp(r'^\d{4}-\d{2}-\d{2}$');

Map<String, String> aimflixAbschiedAusSkript(String js) => _leseListe(js) ?? {};

Map<String, String>? _leseListe(String js) {
  final objekt = _zuweisung.firstMatch(js)?.group(1);
  if (objekt == null) return null;
  try {
    final daten = jsonDecode(objekt) as Map<String, dynamic>;
    return {
      for (final e in daten.entries)
        if (e.value case final String tag when _datum.hasMatch(tag)) e.key: tag,
    };
  } on FormatException {
    return null;
  }
}

final _cache = <(String, String?), (DateTime, Map<String, String>)>{};
final _laufend = <(String, String?), Future<Map<String, String>>>{};

Future<Map<String, String>> aimflixAbschiedLaden(MediaServerClient client, {Dio? dio}) async {
  try {
    final basis = client.baseUrl.replaceFirst(RegExp(r'/+$'), '');
    final sitzung = (basis, client.userId);
    final jetzt = DateTime.now();
    _cache.removeWhere((_, wert) => !wert.$1.isAfter(jetzt));
    final vorhanden = _cache[sitzung];
    if (vorhanden != null) return vorhanden.$2;

    Future<Map<String, String>> abrufen() async {
      final http = dio ?? aimflixFeaturedHttp();
      try {
        final antwort = await http.get<String>('$basis/JavaScriptInjector/private.js',
          options: Options(headers: serverAuthHeaders(client), responseType: ResponseType.plain),
        ).timeout(const Duration(seconds: 10));
        if (antwort.statusCode != 200 || antwort.data == null) return {};
        final liste = _leseListe(antwort.data!);
        if (liste == null) return {};
        _cache[sitzung] = (DateTime.now().add(const Duration(minutes: 10)), liste);
        return liste;
      } finally {
        if (dio == null) http.close(force: true);
      }
    }

    return await (_laufend[sitzung] ??= abrufen().whenComplete(() { _laufend.remove(sitzung); }));
  } catch (_) {
    return {};
  }
}

class AimflixAbschiedHinweis {
  final String text;
  final bool dringend;
  const AimflixAbschiedHinweis(this.text, this.dringend);
}

AimflixAbschiedHinweis? aimflixAbschiedHinweis({
  required String loeschtag,
  required DateTime jetzt,
  UserItemData? eigene,
  required String nutzername,
}) {
  if (!_datum.hasMatch(loeschtag)) return null;
  final liste = DateTime.tryParse('${loeschtag}T00:00:00Z');
  if (liste == null || !liste.toIso8601String().startsWith(loeschtag)) return null;
  var ziel = liste;
  final zuletzt = eigene?.lastPlayedDate;
  if (eigene != null && zuletzt != null && nutzername != 'xdaimboz' && nutzername != 'jarvis-test' &&
      (eigene.played || eigene.playCount > 0 || (eigene.playbackPositionTicks ?? 0) > 0)) {
    final t = zuletzt.add(const Duration(days: 30)).toLocal();
    final grenze = DateTime(t.year, t.month, t.day, 19, 30);
    final nachLauf = t.millisecondsSinceEpoch > grenze.millisecondsSinceEpoch;
    final laufTag = DateTime.utc(t.year, t.month, t.day + (nachLauf ? 1 : 0));
    if (laufTag.isAfter(ziel)) ziel = laufTag;
  }
  final heute = jetzt.toLocal();
  final tage = ziel.difference(DateTime.utc(heute.year, heute.month, heute.day)).inDays;
  final datum = '${ziel.day.toString().padLeft(2, '0')}.${ziel.month.toString().padLeft(2, '0')}.';
  return switch (tage) {
    < 0 => null,
    0 => const AimflixAbschiedHinweis('Verlässt aimflix heute Abend', true),
    1 => const AimflixAbschiedHinweis('Verlässt aimflix morgen', true),
    <= 7 => AimflixAbschiedHinweis('Verlässt aimflix in $tage Tagen', true),
    _ => AimflixAbschiedHinweis('Verlässt aimflix am $datum', false),
  };
}
