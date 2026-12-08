// aimflix: Die App gleicht keine Einstellungen mit Moonbase ab (weder holen
// noch hochladen). Erreichbarkeit (Ping) und Seerr bleiben.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/data/services/plugin_sync_service.dart';
import 'package:moonfin/preference/seerr_preferences.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockClient extends Mock implements MediaServerClient {}

class _MockSessionRepository extends Mock implements SessionRepository {}

/// Beantwortet die Moonbase-Aufrufe und merkt sich jede Anfrage.
class _AufzeichnenderAdapter implements HttpClientAdapter {
  final List<String> anfragen = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final pfad = options.uri.path;
    anfragen.add('${options.method} $pfad');
    Map<String, dynamic>? antwort;
    if (pfad.endsWith('/Moonfin/Ping')) {
      antwort = {'installed': true, 'settingsSyncEnabled': true};
    } else if (pfad.contains('/Moonfin/Settings')) {
      antwort = {'confirmExit': false};
    }
    if (antwort == null) return ResponseBody.fromString('', 404);
    return ResponseBody.fromString(
      jsonEncode(antwort),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _AufzeichnenderAdapter adapter;
  late UserPreferences prefs;
  late PreferenceStore store;
  late Dio dio;
  late _MockClient client;

  List<String> einstellungsAnfragen() =>
      adapter.anfragen.where((a) => a.contains('/Moonfin/Settings')).toList();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'pref_last_server_id': 'srv1'});
    store = PreferenceStore();
    await store.init();
    prefs = UserPreferences(store);

    final session = _MockSessionRepository();
    when(() => session.activeUserId).thenReturn('user1');
    GetIt.instance.registerSingleton<SeerrPreferences>(
      SeerrPreferences(store, session),
    );

    client = _MockClient();
    when(() => client.baseUrl).thenReturn('http://plugin.test');
    when(() => client.accessToken).thenReturn('token');
    when(() => client.serverType).thenReturn(ServerType.jellyfin);
    when(() => client.deviceInfo).thenReturn(
      const DeviceInfo(
        id: 'dev1',
        name: 'test',
        appName: 'aimflix',
        appVersion: '0.0.0',
      ),
    );

    adapter = _AufzeichnenderAdapter();
    dio = Dio()..httpClientAdapter = adapter;
  });

  tearDown(() async {
    await GetIt.instance.reset();
  });

  group('ohne Abgleich (aimflix)', () {
    late PluginSyncService service;

    setUp(() async {
      service = PluginSyncService(
        prefs,
        store,
        dio: dio,
        settingsSyncAllowed: false,
      );
      expect(await service.refreshAvailability(client), isTrue);
      adapter.anfragen.clear();
    });

    test('Anmelden holt keine Einstellungen und schaltet den Abgleich nicht an',
        () async {
      await service.syncOnLogin(client, serverId: 'srv1');

      expect(einstellungsAnfragen(), isEmpty);
      expect(prefs.get(UserPreferences.pluginSyncEnabled), isFalse);
      expect(adapter.anfragen, contains('GET /Moonfin/Ping'));
    });

    test('auch mit eingeschaltetem Abgleich wird nichts hochgeladen', () async {
      await prefs.set(UserPreferences.pluginSyncEnabled, true);

      await service.pushSettingsForProfile(
        client,
        profile: service.syncProfile,
        force: true,
      );

      expect(einstellungsAnfragen(), isEmpty);
    });

    test('settingsUpdated übernimmt auch bei lokal aktiviertem Abgleich nichts', () async {
      await prefs.set(UserPreferences.pluginSyncEnabled, true);
      await prefs.set(UserPreferences.confirmExit, true);

      await service.handleServerEvent(client, {'Type': 'settingsUpdated'});

      expect(einstellungsAnfragen(), isEmpty);
      expect(prefs.get(UserPreferences.confirmExit), isTrue);
    });

    test('Herunterladen und Zuruecksetzen fragen den Server nicht', () async {
      await prefs.set(UserPreferences.pluginSyncEnabled, true);

      final geholt = await service.pullSettingsForProfile(
        client,
        profile: service.syncProfile,
      );
      final zurueck = await service.resetProfileToDefaults(
        client,
        profile: service.syncProfile,
      );

      expect(geholt, isFalse);
      expect(zurueck, isFalse);
      expect(einstellungsAnfragen(), isEmpty);
    });
  });

  test('Gegenprobe: ab Werk (Moonfin) wird weiterhin hochgeladen', () async {
    final service = PluginSyncService(prefs, store, dio: dio);
    await prefs.set(UserPreferences.pluginSyncEnabled, true);
    expect(await service.refreshAvailability(client), isTrue);
    adapter.anfragen.clear();

    await service.pushSettingsForProfile(
      client,
      profile: service.syncProfile,
      force: true,
    );

    expect(
      adapter.anfragen.where((a) => a.startsWith('POST') && a.contains('/Settings/Profile/')),
      isNotEmpty,
    );
  });
}
