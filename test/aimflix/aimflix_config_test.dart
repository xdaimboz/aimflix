// aimflix: Tests der Grundeinstellungen (fester Server, Sprache).
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_config.dart';

void main() {
  group('aimflixServerUrl', () {
    test('ohne Override gilt der feste aimflix-Server', () {
      expect(aimflixServerUrl(override: ''), 'https://watch.xdaimboz.de');
    });

    test('Override wird ohne Schraegstrich am Ende uebernommen', () {
      expect(
        aimflixServerUrl(override: 'http://192.0.2.10:8096/'),
        'http://192.0.2.10:8096',
      );
    });

    test('Override ohne http(s) faellt auf den festen Server zurueck', () {
      expect(
        aimflixServerUrl(override: 'kaputt'),
        'https://watch.xdaimboz.de',
      );
    });

    test('Leerzeichen um den Override werden ignoriert', () {
      expect(
        aimflixServerUrl(override: '  https://192.0.2.10:8920  '),
        'https://192.0.2.10:8920',
      );
    });
  });

  test('Umzug erkennt den alten Server auch bei ungültigem Override', () {
    for (final wert in ['', 'kaputt']) {
      expect(aimflixServerAltUrl(override: wert), 'https://jellyfin.xdaimboz.de');
    }
  });

  test('AIMFLIX_SERVER_ALT akzeptiert eine eigene Testadresse', () {
    expect(
      aimflixServerAltUrl(override: '  http://192.0.2.9:8096/test///  '),
      'http://192.0.2.9:8096/test',
    );
  });

  test('die aimflix-Sprache ist Deutsch', () {
    expect(aimflixLocale.languageCode, 'de');
  });

  test('kAimflix ist in dieser Fassung gesetzt', () {
    expect(kAimflix, isTrue);
  });
}
