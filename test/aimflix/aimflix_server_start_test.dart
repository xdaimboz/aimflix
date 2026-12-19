// aimflix: Tests fuer den festen Server beim Start.
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart' show PreferenceStore;
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/aimflix/aimflix_config.dart';
import 'package:moonfin/aimflix/aimflix_server_start.dart';
import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/store/authentication_preferences.dart';
import 'package:moonfin/auth/store/authentication_store.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/util/server_url.dart' show normalizeServerBaseUrl;
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockServerRepository extends Mock implements ServerRepository {}
class _Factory extends Mock implements MediaServerClientFactory {}

Server _server(String id, String adresse) => Server(
  id: id,
  name: 'aimflix',
  address: adresse,
  version: '12.4.0',
  serverType: ServerType.jellyfin,
  dateAdded: DateTime(2026, 11, 27),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ziel = normalizeServerBaseUrl(aimflixServerUrl());
  final altAdresse = aimflixServerAltUrl();
  late _MockServerRepository repo;

  setUpAll(() => registerFallbackValue(_server('id', 'https://example.invalid')));

  setUp(() {
    repo = _MockServerRepository();
  });

  test('Umzug behält die Id, leert die Anzeigeadresse und braucht kein Netz', () async {
    final alt = _server('fest', '$altAdresse/web/').copyWith(displayAddress: altAdresse);
    when(() => repo.servers).thenReturn([alt]);
    when(() => repo.updateServer(any<Server>())).thenAnswer((_) async {});

    expect(await aimflixEnsureServer(repo), 'fest');
    final neu = verify(() => repo.updateServer(captureAny<Server>()))
        .captured.single as Server;
    expect(neu.id, 'fest');
    expect(neu.address, ziel);
    expect(neu.displayAddress, isNull);
    expect(neu.dateAdded, alt.dateAdded);
    verifyNever(() => repo.addServer(any<String>()));
    verifyNever(() => repo.deleteServer(any<String>()));
  });

  test('Ziel gewinnt auch hinter dem alten Eintrag', () async {
    when(() => repo.servers).thenReturn([
      _server('alt', altAdresse),
      _server('ziel', '$ziel/'),
    ]);

    expect(await aimflixEnsureServer(repo), 'ziel');
    verifyNever(() => repo.updateServer(any<Server>()));
    verifyNever(() => repo.addServer(any<String>()));
    verifyNever(() => repo.deleteServer(any<String>()));
  });

  test('ein fremder Server bleibt beim Hinzufügen unberührt', () async {
    when(() => repo.servers).thenReturn([_server('fremd', 'https://example.invalid')]);
    when(() => repo.addServer(ziel)).thenAnswer((_) async => _server('neu', ziel));

    expect(await aimflixEnsureServer(repo, nurGespeicherte: true), isNull);
    verifyNever(() => repo.addServer(any<String>()));
    expect(await aimflixEnsureServer(repo), 'neu');
    verify(() => repo.addServer(ziel)).called(1);
    verifyNever(() => repo.updateServer(any<Server>()));
    verifyNever(() => repo.deleteServer(any<String>()));
  });

  test('Umzug vor der Sitzungsprüfung erhält Token, letzten Nutzer und Auto-Login', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = PreferenceStore();
    await prefs.init();
    final anmeldung = AuthenticationPreferences(prefs);
    await anmeldung.setLastServerId('fest');
    await anmeldung.setLastUserId('profil');
    await anmeldung.setAutoLogin('fest', 'profil');
    final store = AuthenticationStore();
    await store.init();
    await store.putServer(_server('fest', altAdresse));
    await store.putServer(_server('fremd', 'https://example.invalid'));
    await store.putUser(PrivateUser(
      id: 'profil', name: 'Beispiel', serverId: 'fest',
      accessToken: 'testwert', lastUsed: DateTime.utc(2026),
    ));
    final vorher = gIsOwnServerHost;
    final echt = ServerRepository(store, _Factory());
    addTearDown(() {
      echt.dispose();
      gIsOwnServerHost = vorher;
    });

    await echt.loadStoredServers();
    expect(echt.getServer('fest')?.address, ziel);
    final erneut = AuthenticationStore();
    await erneut.init();
    expect(erneut.getServers(), hasLength(2));
    expect(erneut.getServer('fremd')?.address, 'https://example.invalid');
    expect(erneut.getServer(anmeldung.savedLastServerId)?.address, ziel);
    expect(erneut.getUser(anmeldung.savedLastServerId, anmeldung.savedLastUserId)?.accessToken,
        'testwert');
    expect(erneut.getUser(anmeldung.savedAutoLoginServerId, anmeldung.savedAutoLoginUserId)?.name,
        'Beispiel');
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
    verifyNever(() => repo.addServer(any<String>()));
  });

  test('ohne gespeicherten Server wird der feste Server angelegt', () async {
    when(() => repo.servers).thenReturn(const []);
    when(
      () => repo.addServer(any<String>()),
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
    when(() => repo.addServer(any<String>())).thenAnswer((_) async => null);

    await aimflixEnsureServer(repo);

    verify(() => repo.addServer(ziel)).called(1);
  });

  test('nicht erreichbarer Server ergibt null', () async {
    when(() => repo.servers).thenReturn(const []);
    when(() => repo.addServer(any<String>())).thenAnswer((_) async => null);

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'http://192.0.2.10:8096',
    );

    expect(id, isNull);
  });

  test('https-Server darf nicht auf http heruntergestuft werden', () async {
    when(() => repo.servers).thenReturn(const []);
    when(
      () => repo.addServer(any<String>()),
    ).thenAnswer((_) async => _server('unsicher', 'http://watch.xdaimboz.de'));
    when(() => repo.deleteServer(any<String>())).thenAnswer((_) async {});

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'https://watch.xdaimboz.de',
    );

    expect(id, isNull);
    verify(() => repo.deleteServer('unsicher')).called(1);
  });

  test('gespeicherter http-Eintrag wird nicht genutzt und nicht gelöscht', () async {
    final alt = _server('alt', 'http://watch.xdaimboz.de');
    when(() => repo.servers).thenReturn([alt]);
    when(() => repo.addServer(any<String>())).thenAnswer((_) async => alt);

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'https://watch.xdaimboz.de',
    );

    expect(id, isNull);
    verifyNever(() => repo.deleteServer(any<String>()));
  });

  test('https-Server mit https-Adresse bleibt erhalten', () async {
    when(() => repo.servers).thenReturn(const []);
    when(
      () => repo.addServer(any<String>()),
    ).thenAnswer((_) async => _server('sicher', 'https://watch.xdaimboz.de'));

    final id = await aimflixEnsureServer(
      repo,
      adresse: 'https://watch.xdaimboz.de',
    );

    expect(id, 'sicher');
    verifyNever(() => repo.deleteServer(any<String>()));
  });
}
