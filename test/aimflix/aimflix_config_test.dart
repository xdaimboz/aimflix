// aimflix: Tests der Grundeinstellungen (fester Server, Sprache).
import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_config.dart';

void main() {
  group('aimflixServerUrl', () {
    test('ohne Override gilt der feste aimflix-Server', () {
      expect(aimflixServerUrl(override: ''), 'https://jellyfin.xdaimboz.de');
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
        'https://jellyfin.xdaimboz.de',
      );
    });

    test('Leerzeichen um den Override werden ignoriert', () {
      expect(
        aimflixServerUrl(override: '  https://192.0.2.10:8920  '),
        'https://192.0.2.10:8920',
      );
    });
  });

  test('die aimflix-Sprache ist Deutsch', () {
    expect(aimflixLocale.languageCode, 'de');
  });

  test('kAimflix ist in dieser Fassung gesetzt', () {
    expect(kAimflix, isTrue);
  });
}
