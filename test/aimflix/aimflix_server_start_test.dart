// aimflix: Tests fuer den festen Server beim Start.
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/aimflix/aimflix_server_start.dart';
import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:server_core/server_core.dart';

class _MockServerRepository extends Mock implements ServerRepository {}

Server _server(String id, String adresse) => Server(
  id: id,
  name: 'aimflix',
  address: adresse,
  version: '12.4.0',
  serverType: ServerType.jellyfin,
  dateAdded: DateTime(2026, 11, 27),
);

void main() {
  late _MockServerRepository repo;

  setUp(() {
    repo = _MockServerRepository();
  });

  test('bekannter Server wird wiederverwendet, ohne neu zu verbinden', () async {
    when(() => repo.servers).thenReturn([
      _server('andere', 'https://example.invalid'),
      _server('aimflix-id', 'http://192.0.2.10:8096'),
    ]);

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'http://192.0.2.10:8096/',
    );

    expect(id, 'aimflix-id');
    verifyNever(() => repo.addServer(any()));
  });

  test('ohne gespeicherten Server wird der feste Server angelegt', () async {
    when(() => repo.servers).thenReturn(const []);
    when(
      () => repo.addServer(any()),
    ).thenAnswer((_) async => _server('neu', 'http://192.0.2.10:8096'));

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'http://192.0.2.10:8096',
    );

    expect(id, 'neu');
    verify(() => repo.addServer('http://192.0.2.10:8096')).called(1);
  });

  test('ohne Adresse gilt der feste aimflix-Server', () async {
    when(() => repo.servers).thenReturn(const []);
    when(() => repo.addServer(any())).thenAnswer((_) async => null);

    await aimflixEnsureServer(repo);

    verify(() => repo.addServer('https://jellyfin.xdaimboz.de')).called(1);
  });

  test('nicht erreichbarer Server ergibt null', () async {
    when(() => repo.servers).thenReturn(const []);
    when(() => repo.addServer(any())).thenAnswer((_) async => null);

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'http://192.0.2.10:8096',
    );

    expect(id, isNull);
  });

  test('https-Server darf nicht auf http heruntergestuft werden', () async {
    when(() => repo.servers).thenReturn(const []);
    when(
      () => repo.addServer(any()),
    ).thenAnswer((_) async => _server('unsicher', 'http://jellyfin.xdaimboz.de'));
    when(() => repo.deleteServer(any())).thenAnswer((_) async {});

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'https://jellyfin.xdaimboz.de',
    );

    expect(id, isNull);
    verify(() => repo.deleteServer('unsicher')).called(1);
  });

  test('gespeicherter http-Eintrag wird nicht genutzt und nicht gelöscht', () async {
    final alt = _server('alt', 'http://jellyfin.xdaimboz.de');
    when(() => repo.servers).thenReturn([alt]);
    when(() => repo.addServer(any())).thenAnswer((_) async => alt);

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'https://jellyfin.xdaimboz.de',
    );

    expect(id, isNull);
    verifyNever(() => repo.deleteServer(any()));
  });

  test('https-Server mit https-Adresse bleibt erhalten', () async {
    when(() => repo.servers).thenReturn(const []);
    when(
      () => repo.addServer(any()),
    ).thenAnswer((_) async => _server('sicher', 'https://jellyfin.xdaimboz.de'));

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'https://jellyfin.xdaimboz.de',
    );

    expect(id, 'sicher');
    verifyNever(() => repo.deleteServer(any()));
  });
}
