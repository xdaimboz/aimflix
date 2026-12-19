import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_melden_regeln.dart';

void main() {
  final jetzt = DateTime.utc(2026, 1, 1, 0, 0, 0, 123, 456);
  const iso = '2026-01-01T00:00:00.123Z';
  const ms = 1767225600123;

  test('Token-Filter erkennt Namen, Schreibweisen und Trennzeichen des Webs', () {
    expect(ohneTokens(null), '');
    expect(
      ohneTokens('/film?api_key=a&x=3&APIKEY=b#stelle'),
      '/film?api_key=<entfernt>&x=3&APIKEY=<entfernt>#stelle',
    );
    expect(
      ohneTokens('X-Emby-Token : "a", X-MediaBrowser-Token=\'b\'; access_token=c] token:d)'),
      'X-Emby-Token : "<entfernt>", X-MediaBrowser-Token=\'<entfernt>\'; '
      'access_token=<entfernt>] token:<entfernt>)',
    );
    expect(ohneTokens('meinToken=test token= '), 'meinToken=test token= ');
  });

  test('Kürzen bereinigt Steuerzeichen, lässt Zeilen und ganze Emojis stehen', () {
    expect(kuerzen(null), '');
    expect(kuerzen('a\r\nb\rc\t\x00\x0b\x1f\x7f'), 'a\nb\nc');
    expect(kuerzen('ab', 0), '');
    expect(kuerzen('ab', 1), '…');
    expect(kuerzen('a😀', 3), 'a😀');
    expect(kuerzen('a😀bc', 3), 'a…');
    expect(kuerzen('a😀bc', 4), 'a😀…');
    expect(kuerzen('a' * 501), '${'a' * 499}…');
  });

  test('Meldung entspricht dem Web-Objekt, Zeit hat Millisekunden in UTC', () {
    final neu = neueMeldung({
      'kategorie': 'bildton',
      'text': 'Ton\rweg token=abc',
      'titel': {'id': '42', 'name': 'Film api_key=a', 'typ': 'Movie'},
      'konto': {'id': 'user', 'name': 'Test', 'intern': 'weglassen'},
      'seite': '/film?ApiKey=abc',
      'geraet': {'id': 'tv', 'name': 'Sofa', 'app': 'aimflix for Android TV 1.4.0'},
      'version': '1.4.0', 'design': 'app', 'klasse': 'android-tv',
      'agent': 'Android token=a',
      'fenster': {'breite': 960, 'hoehe': 540},
      'fehler': ['', 'X-Emby-Token=b'],
      'wiedergabe': {'art': 'direkt'},
    }, jetzt.toLocal(), 'ab42');

    expect(neu.schluessel, 'meldung.1767225600123-ab42');
    expect(neu.wert, {
      'kategorie': 'bildton',
      'text': 'Ton\nweg token=<entfernt>',
      'titel': {'id': '42', 'name': 'Film api_key=<entfernt>', 'typ': 'Movie'},
      'seite': '/film?ApiKey=<entfernt>',
      'geraet': {'id': 'tv', 'name': 'Sofa', 'app': 'aimflix for Android TV 1.4.0'},
      'version': '1.4.0', 'design': 'app', 'klasse': 'android-tv',
      'agent': 'Android token=<entfernt>',
      'fenster': {'breite': 960, 'hoehe': 540},
      'fehler': ['X-Emby-Token=<entfernt>'],
      'wiedergabe': {'art': 'direkt'},
      'konto': {'id': 'user', 'name': 'Test'},
      'zeit': iso, 'status': 'offen', 'antwort': '', 'erledigtAm': null,
    });
  });

  test('unbekannte Kategorie, fehlende Felder und ungültiger Zufall', () {
    final neu = neueMeldung({'kategorie': 'xyz'}, jetzt, 'A?');
    expect(neu.schluessel, matches(RegExp(r'^meldung\.1767225600123-[a-z0-9]{4}$')));
    expect(neu.wert, {
      'kategorie': 'sonstiges', 'text': '', 'titel': null, 'seite': '',
      'geraet': null, 'version': 'unbekannt', 'design': 'unbekannt',
      'klasse': 'unbekannt', 'agent': '', 'fenster': null, 'fehler': [],
      'wiedergabe': null, 'konto': null, 'zeit': iso, 'status': 'offen',
      'antwort': '', 'erledigtAm': null,
    });
  });

  test('nur die letzten zehn Fehler und die erlaubten Textlängen gelangen ins JSON', () {
    final lang = 'a' * 600;
    final wert = neueMeldung({
      'text': lang, 'titel': {'name': lang}, 'agent': lang,
      'fehler': [for (var i = 0; i < 11; i++) '$i', lang],
    }, jetzt).wert;
    expect(wert['text'], hasLength(500));
    expect(wert['titel']['name'], hasLength(200));
    expect(wert['agent'], hasLength(300));
    expect(wert['fehler'], [for (var i = 2; i < 11; i++) '$i', '${'a' * 299}…']);
  });

  test('Titel für Film, Serie, Staffel und Folge, keine fremden Typen', () {
    for (final typ in ['Movie', 'Series']) {
      expect(titelAusItem({'Id': '1', 'Name': 'A', 'Type': typ}),
          {'id': '1', 'name': 'A', 'typ': typ});
    }
    const staffel = {'Type': 'Season', 'SeriesName': 'Serie', 'Name': 'Staffel 1'};
    expect(titelAusItem(staffel)?['name'], 'Serie – Staffel 1');
    expect(titelAusItem({...staffel, 'Name': 'Serie 1'})?['name'], 'Serie 1');
    expect(titelAusItem({
      'Type': 'Episode', 'Id': '2', 'SeriesName': 'Serie',
      'ParentIndexNumber': 1, 'IndexNumber': 2, 'Name': 'Pilot',
    }), {'id': '2', 'name': 'Serie – S01E02 – Pilot', 'typ': 'Episode'});
    expect(titelAusItem({'Type': 'Episode', 'ParentIndexNumber': 0.0, 'IndexNumber': 3.0})?['name'],
        'S00E03');
    expect(titelAusItem({'Type': 'Episode', 'IndexNumber': 10})?['name'], 'E10');
    expect(titelAusItem({'Type': 'Video'}), isNull);
    expect(titelAusItem(null), isNull);
  });

  test('nur Meldungsobjekte lesen, kaputtes JSON und Löschmarken überspringen', () {
    expect(meldungenAusPrefs(null), isEmpty);
    expect(meldungenAusPrefs({
      'fremd': '{}', 'meldung.1': null, 'meldung.2': '', 'meldung.3': '{',
      'meldung.4': '42', 'meldung.5': '[]', 'meldung.6': 'null',
      'meldung.7': '{"text":"A"}', 'meldung.8': {'text': 'B'},
    }), [
      {'schluessel': 'meldung.7', 'text': 'A'},
      {'schluessel': 'meldung.8', 'text': 'B'},
    ]);
  });

  test('erst über 60 Tage entfernen, erledigtAm hat Vorrang vor zeit', () {
    const grenze = '2025-11-02T00:00:00.123Z';
    const alt = '2025-11-02T00:00:00.122Z';
    final plan = aufraeumen({
      'meldung.a': {'status': 'erledigt', 'erledigtAm': grenze, 'zeit': alt},
      'meldung.b': {'status': 'erledigt', 'erledigtAm': alt, 'zeit': iso},
      'meldung.c': {'status': 'erledigt', 'zeit': alt},
      'meldung.d': {'status': 'offen', 'zeit': alt},
      'meldung.e': {'status': 'erledigt', 'zeit': 'kaputt'},
    }, jetzt);
    expect(plan.entfernen, ['meldung.b', 'meldung.c', 'meldung.e']);
    expect(plan.gesperrt, isFalse);
  });

  Map<String, String> offene(int anzahl) => {
    for (var i = 0; i < anzahl; i++) 'meldung.$i': '{"status":"offen"}',
  };

  test('bei Überhang zuerst ältere erledigte, dann nach Schlüssel', () {
    final prefs = {
      ...offene(19),
      'meldung.z': '{"status":"erledigt","zeit":"2025-12-01T00:00:00Z"}',
      'meldung.b': '{"status":"erledigt","zeit":"$iso"}',
      'meldung.a': '{"status":"erledigt","zeit":"$iso"}',
    };
    final plan = aufraeumen(prefs, jetzt);
    expect(plan.entfernen, ['meldung.z', 'meldung.a']);
    expect(plan.gesperrt, isFalse);
    expect(aufraeumen({...offene(19), 'meldung.b': prefs['meldung.b']}, jetzt).entfernen, isEmpty);
  });

  test('ab 20 offenen gesperrt, niemals offene entfernen', () {
    expect(aufraeumen(offene(19), jetzt).gesperrt, isFalse);
    expect(aufraeumen(offene(20), jetzt).gesperrt, isTrue);
    final plan = aufraeumen(offene(21), jetzt);
    expect(plan.gesperrt, isTrue);
    expect(plan.entfernen, isEmpty);
  });

  test('fünf pro Stunde, genau eine Stunde zählt nicht mehr', () {
    expect(darfSenden(null, jetzt), isTrue);
    expect(darfSenden([ms, ms, ms, ms, 'ungültig', ms - 3600000], jetzt), isTrue);
    expect(darfSenden([ms, ms, ms, ms, ms - 3599999], jetzt), isFalse);
  });

  test('Zusammenführen erhält Antwort und fremde Werte, sendet null und JSON-String', () {
    const frisch = {'fremd': 'ja', 'meldung.a': '{"antwort":"OK"}', 'meldung.b': '{}'};
    final neu = neueMeldung({'kategorie': 'fehlt'}, jetzt, '1234');
    final merged = zusammenfuehren(frisch, neu, ['meldung.b']);
    expect(merged, {
      'fremd': 'ja', 'meldung.a': '{"antwort":"OK"}', 'meldung.b': null,
      'meldung.1767225600123-1234': jsonEncode(neu.wert),
    });
    expect(frisch['meldung.b'], '{}');
    expect(zusammenfuehren(null, (schluessel: 'meldung.c', wert: '{}'), []),
        {'meldung.c': '{}'});
  });

  const episode = {
    'Id': '1', 'Name': 'Pilot', 'Type': 'Episode', 'SeriesName': 'Serie',
    'ParentIndexNumber': 1, 'IndexNumber': 2,
    'MediaStreams': [
      {'Type': 'Video', 'Codec': 'hevc', 'Width': 1920, 'Height': 1080, 'Bitrate': 5000},
      {'Type': 'Audio', 'Index': 1, 'Codec': 'aac'},
      {'Type': 'Audio', 'Index': 2, 'Language': 'deu', 'Codec': 'ac3', 'Channels': 6},
      {'Type': 'Subtitle', 'Index': 3, 'DisplayTitle': 'Deutsch'},
    ],
  };

  test('DirectPlay verwendet die gewählten Spuren und ganze Sekunden', () {
    expect(wiedergabeAusSitzung(null, jetzt), isNull);
    expect(wiedergabeAusSitzung({}, jetzt), isNull);
    final daten = wiedergabeAusSitzung({
      'NowPlayingItem': episode,
      'PlayState': {
        'PlayMethod': 'DirectPlay', 'PositionTicks': 25999999,
        'IsPaused': true, 'AudioStreamIndex': 2, 'SubtitleStreamIndex': 3,
      },
    }, jetzt);
    expect(daten, {
      'titel': {'id': '1', 'name': 'Pilot', 'typ': 'Episode', 'serie': 'Serie',
        'staffel': 1, 'folge': 2},
      'art': 'direkt', 'gruende': [],
      'video': {'codec': 'hevc', 'breite': 1920, 'hoehe': 1080},
      'audio': {'codec': 'ac3', 'kanaele': 6},
      'bitrate': 5000,
      'tonspur': {'index': 2, 'sprache': 'deu'},
      'untertitel': {'index': 3, 'sprache': 'Deutsch'},
      'position': 2, 'pausiert': true, 'seit': iso, 'zuletzt': iso,
    });
  });

  test('DirectStream ohne gewählte Spur verwendet erstes Audio und Item-Bitrate', () {
    final daten = wiedergabeAusSitzung({
      'NowPlayingItem': {...episode, 'Bitrate': 4000},
      'PlayState': {'PlayMethod': 'DirectStream', 'SubtitleStreamIndex': -1},
    }, jetzt)!;
    expect(daten['art'], 'stream-kopie');
    expect(daten['audio'], {'codec': 'aac', 'kanaele': null});
    expect(daten['bitrate'], 4000);
    expect(daten['tonspur'], isNull);
    expect(daten['untertitel'], isNull);
    expect(daten['position'], isNull);
    expect(daten['pausiert'], isFalse);
  });

  test('Transcode mit Gründen als String oder Liste, Daten auch ohne Streams', () {
    for (final gruende in <Object>['Audio,,Video,', ['Audio', 'Video']]) {
      final daten = wiedergabeAusSitzung({
        'NowPlayingItem': {'Id': 'film', 'Bitrate': 5000},
        'PlayState': {if (gruende is String) 'PlayMethod': 'Transcode'},
        'TranscodingInfo': {
          'TranscodeReasons': gruende, 'Bitrate': 1000, 'VideoCodec': 'h264',
          'Width': 800, 'Height': 450, 'AudioCodec': 'aac', 'AudioChannels': 2,
        },
      }, jetzt)!;
      expect(daten['art'], 'umwandlung');
      expect(daten['gruende'], ['Audio', 'Video']);
      expect(daten['video'], {'codec': 'h264', 'breite': 800, 'hoehe': 450});
      expect(daten['audio'], {'codec': 'aac', 'kanaele': 2});
      expect(daten['bitrate'], 1000);
    }
  });

  test('seit bleibt nur beim selben Titel, zuletzt wird aktualisiert', () {
    const sitzung = {'NowPlayingItem': episode};
    final alt = wiedergabeAusSitzung(sitzung, jetzt);
    final spaeter = DateTime.utc(2026, 1, 1, 0, 1);
    final gleich = wiedergabeAusSitzung(sitzung, spaeter, alt)!;
    expect(gleich['seit'], iso);
    expect(gleich['zuletzt'], '2026-01-01T00:01:00.000Z');
    final neu = wiedergabeAusSitzung({'NowPlayingItem': {'Id': '2'}}, spaeter, alt)!;
    expect(neu['seit'], '2026-01-01T00:01:00.000Z');
    expect(neu['art'], 'unbekannt');
    expect(neu['audio'], isNull);
    expect(neu['video'], isNull);
  });

  test('Wiedergabe bleibt einschließlich zwei Stunden frisch', () {
    const daten = {'zuletzt': iso};
    expect(wiedergabeFrisch(null, jetzt), isFalse);
    expect(wiedergabeFrisch({'zuletzt': 'kaputt'}, jetzt), isFalse);
    expect(wiedergabeFrisch(daten, jetzt.add(const Duration(hours: 2))), isTrue);
    expect(wiedergabeFrisch(daten, jetzt.add(const Duration(hours: 2, milliseconds: 1))), isFalse);
  });
}
