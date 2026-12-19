import 'dart:convert';
import 'dart:math';

const meldeKategorien = {
  'abspielen': 'Abspielen startet nicht / bricht ab',
  'bildton': 'Bild oder Ton',
  'untertitel': 'Untertitel',
  'anzeige': 'Anzeige oder Bedienung',
  'fehlt': 'Fehlt etwas',
  'sonstiges': 'Sonstiges',
};

const maxMeldeText = 500;
const maxMeldeTitel = 200;
const maxFehler = 10;
const maxFehlerText = 300;
const _maxMeldungen = 20;
const spamZeitraum = Duration(hours: 1);

final _token = RegExp(
  r'''\b(api_key|ApiKey|X-Emby-Token|X-MediaBrowser-Token|access_token|token)(\s*[=:]\s*["']?)([^&\s"',;}\])#]+)''',
  caseSensitive: false,
);

String ohneTokens(Object? text) => (text?.toString() ?? '')
    .replaceAllMapped(_token, (m) => '${m[1]}${m[2]}<entfernt>');

String kuerzen(Object? text, [int max = maxMeldeText]) {
  if (max <= 0) return '';
  final s = (text?.toString() ?? '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'[\x00-\x09\x0b-\x1f\x7f]'), '');
  if (s.length <= max) return s;
  if (max == 1) return '…';
  var schnitt = max - 1;
  final code = s.codeUnitAt(schnitt - 1);
  if (code >= 0xd800 && code <= 0xdbff) schnitt--;
  return '${s.substring(0, schnitt)}…';
}

Map<String, String>? titelAusItem(Map<String, dynamic>? item) {
  if (item == null) return null;
  final typ = item['Type'];
  if (!const {'Movie', 'Series', 'Season', 'Episode'}.contains(typ)) return null;
  var name = item['Name']?.toString() ?? '';
  final serie = item['SeriesName']?.toString() ?? '';
  if (typ == 'Episode') {
    String zweiStellen(num n) {
      final ziffern = n == n.toInt() ? n.toInt().toString() : n.toString();
      return n < 10 ? '0$ziffern' : ziffern;
    }

    final staffel = item['ParentIndexNumber'];
    final folge = item['IndexNumber'];
    var code = '';
    if (staffel is num) code += 'S${zweiStellen(staffel)}';
    if (folge is num) code += 'E${zweiStellen(folge)}';
    name = [serie, code, name].where((s) => s.isNotEmpty).join(' – ');
  } else if (typ == 'Season' && serie.isNotEmpty && !name.startsWith(serie)) {
    name = name.isEmpty ? serie : '$serie – $name';
  }
  return {'id': item['Id']?.toString() ?? '', 'name': name, 'typ': typ as String};
}

String _zufallsZeichen() {
  const zeichen = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final zufall = Random();
  return List.generate(4, (_) => zeichen[zufall.nextInt(zeichen.length)]).join();
}

// JavaScript schreibt UTC mit genau drei Nachkommastellen.
String _iso(DateTime zeit) => DateTime.fromMillisecondsSinceEpoch(
  zeit.millisecondsSinceEpoch, isUtc: true,
).toIso8601String();

({String schluessel, Map<String, dynamic> wert}) neueMeldung(
  Map<String, dynamic> angaben,
  DateTime jetzt, [
  String? zufall,
]) {
  final z = zufall != null && RegExp(r'^[a-z0-9]{4}$').hasMatch(zufall)
      ? zufall : _zufallsZeichen();
  final fehler = <String>[];
  final quelle = angaben['fehler'];
  if (quelle is List) {
    for (final text in quelle.skip(max(0, quelle.length - maxFehler))) {
      final sauber = kuerzen(ohneTokens(text), maxFehlerText);
      if (sauber.isNotEmpty) fehler.add(sauber);
    }
  }
  final titel = angaben['titel'];
  final konto = angaben['konto'];
  final kategorie = angaben['kategorie'];
  String info(String feld) {
    final wert = angaben[feld]?.toString() ?? '';
    return wert.isEmpty ? 'unbekannt' : wert;
  }

  return (
    schluessel: 'meldung.${jetzt.millisecondsSinceEpoch}-$z',
    wert: {
      'kategorie': meldeKategorien.containsKey(kategorie) ? kategorie : 'sonstiges',
      'text': kuerzen(ohneTokens(angaben['text'])),
      'titel': titel is Map ? {
        'id': titel['id']?.toString() ?? '',
        'name': kuerzen(ohneTokens(titel['name']), maxMeldeTitel),
        'typ': titel['typ']?.toString() ?? '',
      } : null,
      'seite': ohneTokens(angaben['seite']),
      'geraet': angaben['geraet'],
      'version': info('version'),
      'design': info('design'),
      'klasse': info('klasse'),
      'agent': kuerzen(ohneTokens(angaben['agent']), 300),
      'fenster': angaben['fenster'],
      'fehler': fehler,
      'wiedergabe': angaben['wiedergabe'],
      'konto': konto is Map ? {
        'id': konto['id']?.toString() ?? '',
        'name': konto['name']?.toString() ?? '',
      } : null,
      'zeit': _iso(jetzt),
      'status': 'offen',
      'antwort': '',
      'erledigtAm': null,
    },
  );
}

List<Map<String, dynamic>> meldungenAusPrefs(Map<String, Object?>? customPrefs) {
  final meldungen = <Map<String, dynamic>>[];
  customPrefs?.forEach((key, wert) {
    if (!key.startsWith('meldung.') || wert == null || wert == '') return;
    try {
      final objekt = wert is String ? jsonDecode(wert) : wert;
      if (objekt is Map<String, dynamic>) {
        meldungen.add({...objekt, 'schluessel': key});
      }
    } on FormatException {
      // Ein einzelner kaputter Eintrag darf die anderen nicht verdecken.
    }
  });
  return meldungen;
}

int zeitMsAus(Map<String, dynamic> meldung, {bool erledigt = false}) {
  final ende = meldung['erledigtAm'];
  final zeit = erledigt && ende != null && ende != '' ? ende : meldung['zeit'];
  return DateTime.tryParse('$zeit')?.millisecondsSinceEpoch ?? 0;
}

({List<String> entfernen, bool gesperrt}) aufraeumen(
  Map<String, Object?>? customPrefs, DateTime jetzt,
) {
  var offen = 0;
  final entfernen = <String>[];
  final junge = <({String key, int zeit})>[];
  for (final m in meldungenAusPrefs(customPrefs)) {
    if (m['status'] != 'erledigt') {
      offen++;
      continue;
    }
    final key = m['schluessel'] as String;
    final zeit = zeitMsAus(m, erledigt: true);
    if (jetzt.millisecondsSinceEpoch - zeit > const Duration(days: 60).inMilliseconds) {
      entfernen.add(key);
    } else {
      junge.add((key: key, zeit: zeit));
    }
  }
  final ueber = offen + junge.length - _maxMeldungen;
  if (ueber > 0) {
    junge.sort((a, b) => a.zeit == b.zeit
        ? a.key.compareTo(b.key) : a.zeit.compareTo(b.zeit));
    entfernen.addAll(junge.take(ueber).map((m) => m.key));
  }
  return (entfernen: entfernen, gesperrt: offen >= _maxMeldungen);
}

bool darfSenden(List<Object?>? zeitstempel, DateTime jetzt) {
  final grenze = jetzt.millisecondsSinceEpoch - spamZeitraum.inMilliseconds;
  return (zeitstempel ?? const []).whereType<num>().where((t) => t > grenze).length < 5;
}

Map<String, String?> zusammenfuehren(
  Map<String, String?>? frischPrefs,
  ({String schluessel, Object? wert})? neu,
  List<String> entfernen,
) {
  final ergebnis = <String, String?>{...?frischPrefs};
  for (final key in entfernen) {
    ergebnis[key] = null;
  }
  if (neu != null && neu.schluessel.isNotEmpty) {
    final wert = neu.wert;
    ergebnis[neu.schluessel] = wert is String ? wert : jsonEncode(wert);
  }
  return ergebnis;
}

Map<String, dynamic>? wiedergabeAusSitzung(
  Map<String, dynamic>? sitzung,
  DateTime jetzt, [
  Map<String, dynamic>? bisher,
]) {
  final item = sitzung?['NowPlayingItem'];
  if (item is! Map) return null;
  final playState = sitzung?['PlayState'];
  final ps = playState is Map ? playState : const {};
  final info = sitzung?['TranscodingInfo'];
  final ti = info is Map ? info : null;
  final art = switch (ps['PlayMethod']) {
    'DirectPlay' => 'direkt',
    'DirectStream' => 'stream-kopie',
    'Transcode' => 'umwandlung',
    _ => ti == null ? 'unbekannt' : 'umwandlung',
  };
  final gruende = switch (ti?['TranscodeReasons']) {
    final List liste => List.of(liste),
    final String text => text.split(',').where((s) => s.isNotEmpty).toList(),
    _ => const [],
  };

  final streams = item['MediaStreams'];
  Map? spur({num? index, String? typ}) {
    if (streams is List) {
      for (final s in streams.whereType<Map>()) {
        if (index != null ? s['Index'] == index : s['Type'] == typ) return s;
      }
    }
    return null;
  }

  num? zahl(Object? wert) => wert is num ? wert : null;
  Object? wert(Object? v) => v == '' || v == 0 ? null : v;
  Object? sprache(Map? s) => wert(s?['Language']) ?? wert(s?['DisplayTitle']);
  final ton = zahl(ps['AudioStreamIndex']);
  final ut = zahl(ps['SubtitleStreamIndex']);
  final vs = spur(typ: 'Video');
  final audio = spur(index: ton, typ: 'Audio');
  final ticks = zahl(ps['PositionTicks']);
  final id = item['Id']?.toString() ?? '';
  final iso = _iso(jetzt);
  final vorher = bisher?['titel'];
  final seit = bisher?['seit'];
  return {
    'titel': {
      'id': id,
      'name': item['Name']?.toString() ?? '',
      'typ': item['Type']?.toString() ?? '',
      'serie': wert(item['SeriesName'])?.toString(),
      'staffel': zahl(item['ParentIndexNumber']),
      'folge': zahl(item['IndexNumber']),
    },
    'art': art,
    'gruende': gruende,
    'video': vs != null || ti != null ? {
      'codec': wert(vs?['Codec']) ?? wert(ti?['VideoCodec']),
      'breite': wert(vs?['Width']) ?? wert(ti?['Width']),
      'hoehe': wert(vs?['Height']) ?? wert(ti?['Height']),
    } : null,
    'audio': audio != null || ti != null ? {
      'codec': wert(audio?['Codec']) ?? wert(ti?['AudioCodec']),
      'kanaele': wert(audio?['Channels']) ?? wert(ti?['AudioChannels']),
    } : null,
    'bitrate': zahl(ti?['Bitrate']) ?? zahl(item['Bitrate']) ?? zahl(vs?['Bitrate']),
    'tonspur': ton == null ? null : {'index': ton, 'sprache': sprache(audio)},
    'untertitel': ut != null && ut >= 0
        ? {'index': ut, 'sprache': sprache(spur(index: ut))} : null,
    'position': ticks == null ? null : (ticks / 10000000).floor(),
    'pausiert': ps['IsPaused'] == true,
    'seit': vorher is Map && vorher['id'] == id && seit is String && seit.isNotEmpty
        ? seit : iso,
    'zuletzt': iso,
  };
}

bool wiedergabeFrisch(Map<String, dynamic>? daten, DateTime jetzt) {
  final zuletzt = DateTime.tryParse(daten?['zuletzt']?.toString() ?? '');
  return zuletzt != null && jetzt.millisecondsSinceEpoch - zuletzt.millisecondsSinceEpoch
      <= const Duration(hours: 2).inMilliseconds;
}
