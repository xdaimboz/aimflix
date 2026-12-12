import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:moonfin/aimflix/aimflix_featured.dart';
import 'package:moonfin/data/utils/blocked_ratings.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends Fake implements MediaServerClient {
  @override
  String baseUrl = 'https://kino.test/jellyfin/';
  @override
  final ServerType serverType = ServerType.jellyfin;
  @override
  String? accessToken = 'testwert';
  @override
  final DeviceInfo deviceInfo = const DeviceInfo(
    id: 'tv', name: 'Fernseher', appName: 'aimflix', appVersion: '1',
  );
}

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> anfragen = [];
  int status = 200;
  bool offline = false;
  bool zeitlimit = false;
  Map<String, dynamic> antwort = {
    'items': [
      {'id': 'a', 'name': 'Erster Film'},
    ],
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    anfragen.add(options);
    if (zeitlimit) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
      );
    }
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options, reason: 'Verbindung getrennt',
      );
    }
    return ResponseBody.fromString(
      jsonEncode(antwort),
      status,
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
  final client = _Client();
  late Dio dio;
  late _Adapter adapter;
  Future<AimflixBanner?> laden() => aimflixBannerLaden(client, dio: dio);

  setUp(() {
    adapter = _Adapter();
    dio = aimflixFeaturedHttp()..httpClientAdapter = adapter;
  });
  tearDown(() => dio.close());

  test('liest die Plugin-Antwort über einen authentifizierten GET', () async {
    adapter.antwort = {
      'items': [
        {
          'id': 'a', 'name': 'Erster Film', 'mediaType': 'Movie',
          'imageType': 'Backdrop', 'hasImage': true, 'hasLogo': true,
          'isFavorite': true, 'isPlayed': true, 'tagline': 'Im Kino',
          'official_rating': 'FSK-16', 'critic_rating': 94.0,
          'community_rating': 8.1, 'productionYear': 2026,
          'runtimeMinutes': 110, 'overview': 'Beschreibung',
        },
        {'id': 'b', 'name': 'Zweiter Film'},
      ],
      'autoplay': true,
      'autoplayInterval': 3500,
      'hasMore': false,
    };
    final banner = (await laden())!;
    final anfrage = adapter.anfragen.single;
    expect(anfrage.method, 'GET');
    expect(anfrage.uri.toString(), 'https://kino.test/jellyfin/featured/items');
    for (final h in serverAuthHeaders(client).entries) {
      expect(anfrage.headers[h.key], h.value);
    }
    expect(banner.autoplay, isTrue);
    expect(banner.intervall, const Duration(milliseconds: 3500));
    expect(banner.titel.map((t) => t.id), ['a', 'b']);
    final titel = banner.titel.first;
    expect(titel.name, 'Erster Film');
    expect(titel.hasLogo, isTrue);
    expect(titel.isFavorite, isTrue);
    expect(titel.isPlayed, isTrue);
    expect(titel.tagline, 'Im Kino');
    expect(titel.fsk, 'FSK-16');
    expect(titel.kritik, 94.0);
    expect(titel.bewertung, 8.1);
    expect(titel.jahr, 2026);
    expect(titel.minuten, 110);
  });

  test('fehlende Angaben bleiben leer, Standardintervall ist sieben Sekunden', () async {
    final banner = (await laden())!;
    final titel = banner.titel.single;
    expect(titel.hasLogo, isFalse);
    expect(titel.isFavorite, isFalse);
    expect(titel.isPlayed, isFalse);
    expect(titel.tagline, isNull);
    expect(titel.fsk, isNull);
    expect(titel.kritik, isNull);
    expect(titel.bewertung, isNull);
    expect(titel.jahr, isNull);
    expect(titel.minuten, isNull);
    expect(banner.intervall, const Duration(seconds: 7));
    adapter.antwort['autoplayInterval'] = 0;
    expect((await laden())!.intervall, const Duration(seconds: 7));
  });

  for (final status in [404, 201]) {
    test('HTTP $status ergibt kein Banner', () async {
      adapter.status = status;
      expect(await laden(), isNull);
    });
  }
  test('Netzfehler ergibt kein Banner', () async {
    adapter.offline = true;
    expect(await laden(), isNull);
  });
  test('Featured begrenzt Verbindung und Empfang auf zehn Sekunden', () async {
    adapter.zeitlimit = true;
    expect(await laden(), isNull);
    final anfrage = adapter.anfragen.single;
    expect(anfrage.connectTimeout, const Duration(seconds: 10));
    expect(anfrage.receiveTimeout, const Duration(seconds: 10));
  });
  test('Intervalle als Dezimalzahl, drei bis sieben Sekunden', () async {
    adapter.antwort['autoplayInterval'] = 6000.0;
    expect((await laden())!.intervall, const Duration(seconds: 6));
    adapter.antwort['autoplayInterval'] = 10000;
    expect((await laden())!.intervall, const Duration(seconds: 7));
    adapter.antwort['autoplayInterval'] = 500;
    expect((await laden())!.intervall, const Duration(seconds: 3));
  });
  test('leere Titelliste ergibt kein Banner', () async {
    adapter.antwort['items'] = [];
    expect(await laden(), isNull);
  });

  test('Ein defekter Eintrag lässt die beiden gültigen Titel stehen', () async {
    adapter.antwort['items'] = [
      {'id': 'a', 'name': 'Erster Film'},
      {'id': 'kaputt', 'name': 7},
      {'id': 'b', 'name': 'Zweiter Film'},
    ];
    expect((await laden())!.titel.map((t) => t.id), ['a', 'b']);
    adapter.antwort['items'] = [null];
    expect(await laden(), isNull);
  });

  test('Alterssperre filtert gesperrte Titel und liefert bei Vollsperre leere Liste', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    GetIt.instance.registerSingleton<UserPreferences>(prefs);
    addTearDown(() async {
      resetParentalFilterCache();
      await GetIt.instance.reset();
    });
    await prefs.set(UserPreferences.blockedParentalRatings, 'FSK-16');
    resetParentalFilterCache();

    adapter.antwort['items'] = [
      {'id': 'a', 'name': 'Frei', 'official_rating': 'FSK-6'},
      {'id': 'b', 'name': 'Gesperrt', 'official_rating': 'FSK-16'},
    ];
    final gemischt = (await laden())!;
    expect(gemischt.titel.map((t) => t.id), ['a']);

    adapter.antwort['items'] = [
      {'id': 'b', 'name': 'Gesperrt', 'official_rating': 'FSK-16'},
    ];
    final gesperrt = await laden();
    expect(gesperrt, isNotNull);
    expect(gesperrt!.titel, isEmpty);
  });
}
