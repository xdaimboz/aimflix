import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:server_core/server_core.dart';

class _Store extends Fake implements PreferenceStore {}

class _Session extends Fake implements SessionRepository {
  @override
  String? activeUserId = 'user-1';
}

class _Client extends Fake implements MediaServerClient {
  _Client(this.baseUrl);

  @override
  final String baseUrl;
  @override
  String? accessToken = 'token';
  @override
  final ServerType serverType = ServerType.jellyfin;
}

void main() {
  late HttpServer server;
  late _Session session;
  late _Client client;
  late SeerrRepository repo;
  bool dropConnection = false;
  Map<String, Object?> statusBody = const {'enabled': true, 'authenticated': false};

  setUp(() async {
    dropConnection = false;
    statusBody = const {'enabled': true, 'authenticated': false};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (dropConnection) {
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(statusBody));
      await request.response.close();
    });
    session = _Session();
    client = _Client('http://${server.address.host}:${server.port}');
    repo = SeerrRepository(_Store(), session, client);
  });

  tearDown(() async {
    repo.close();
    await server.close(force: true);
  });

  test('Netzfehler beim Initialisieren setzt aimflixPruefungGescheitert, unauthentifiziert nicht', () async {
    dropConnection = true;
    await repo.ensureInitialized(force: true);
    expect(repo.isAvailable, isFalse);
    expect(repo.aimflixPruefungGescheitert, isTrue);

    // Innerhalb des 30-s-Fensters bleibt der Fehlerstatus erhalten.
    await repo.ensureInitialized();
    expect(repo.isAvailable, isFalse);
    expect(repo.aimflixPruefungGescheitert, isTrue);

    dropConnection = false;
    statusBody = const {'enabled': true, 'authenticated': false};
    await repo.ensureInitialized(force: true);
    expect(repo.isAvailable, isFalse);
    expect(repo.aimflixPruefungGescheitert, isFalse);

    statusBody = const {'enabled': true, 'authenticated': true};
    await repo.ensureInitialized(force: true);
    expect(repo.isAvailable, isTrue);
    expect(repo.aimflixPruefungGescheitert, isFalse);
  });

  test('fehlender Benutzer oder fehlendes Token gelten nicht als gescheiterte Prüfung', () async {
    dropConnection = true;
    await repo.ensureInitialized(force: true);
    expect(repo.aimflixPruefungGescheitert, isTrue);

    client.accessToken = null;
    await repo.ensureInitialized(force: true);
    expect(repo.isAvailable, isFalse);
    expect(repo.aimflixPruefungGescheitert, isFalse);

    session.activeUserId = null;
    await repo.ensureInitialized(force: true);
    expect(repo.isAvailable, isFalse);
    expect(repo.aimflixPruefungGescheitert, isFalse);
  });
}
