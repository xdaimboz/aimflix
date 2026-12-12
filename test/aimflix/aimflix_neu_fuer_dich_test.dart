import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/aimflix/aimflix_neu_fuer_dich.dart';
import 'package:moonfin/aimflix/aimflix_reihen_lader.dart';
import 'package:moonfin/data/models/aggregated_item.dart';
import 'package:moonfin/data/repositories/seerr_repository.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/data/services/seerr/seerr_api_models.dart';
import 'package:moonfin/data/services/user_data_sync.dart';
import 'package:server_core/server_core.dart';

class _Repo extends Mock implements SeerrRepository {}
class _Client extends Mock implements MediaServerClient {}
class _Items extends Mock implements ItemsApi {}
class _Factory extends Mock implements MediaServerClientFactory {}

void main() {
  late _Repo repo;
  setUp(() {
    repo = _Repo();
    when(() => repo.ensureInitialized()).thenAnswer((_) async {});
    when(() => repo.isAvailable).thenReturn(true);
    when(() => repo.aimflixPruefungGescheitert).thenReturn(false);
    when(() => repo.getCurrentUser()).thenAnswer((_) async => const SeerrUser(id: 7));
  });

  void anfragen(List<String?> ids, {bool is4k = false, String? id4k}) {
    final antwort = SeerrRequestListResponse.fromJson({
      'results': [
        for (final (i, id) in ids.indexed)
          {
            'id': i + 1, 'status': 2, 'type': 'movie', 'is4k': is4k,
            'media': {'id': i + 1, 'jellyfinMediaId': ?id, 'jellyfinMediaId4k': ?id4k},
          },
      ],
    });
    when(() => repo.getRequests(filter: 'available', requestedBy: 7, sort: 'modified', limit: 20))
        .thenAnswer((_) async => antwort);
  }

  test('ohne Seerr keine Reihe', () async {
    when(() => repo.isAvailable).thenReturn(false);
    expect(await aimflixVerfuegbareAnfragen(repo), isEmpty);
    verify(() => repo.ensureInitialized()).called(1);
    verifyNever(() => repo.getCurrentUser());
  });
  test('gescheiterte Seerr-Prüfung wirft, echte Nichtverfügbarkeit liefert leere Liste', () async {
    when(() => repo.isAvailable).thenReturn(false);
    when(() => repo.aimflixPruefungGescheitert).thenReturn(true);
    await expectLater(aimflixVerfuegbareAnfragen(repo), throwsStateError);
    verifyNever(() => repo.getCurrentUser());

    when(() => repo.aimflixPruefungGescheitert).thenReturn(false);
    expect(await aimflixVerfuegbareAnfragen(repo), isEmpty);
  });
  test('Seerr-Fehler und Zeitlimit werden gemeldet und blockieren nicht', () async {
    when(() => repo.getCurrentUser()).thenThrow(StateError('offline'));
    await expectLater(aimflixVerfuegbareAnfragen(repo), throwsStateError);
    fakeAsync((zeit) {
      when(() => repo.ensureInitialized()).thenAnswer((_) => Completer<void>().future);
      Object? ergebnis;
      aimflixVerfuegbareAnfragen(repo).then<void>((ids) => ergebnis = ids, onError: (Object e) => ergebnis = e);
      zeit.elapse(const Duration(seconds: 4));
      expect(ergebnis, isNull);
      zeit.elapse(const Duration(seconds: 1));
      expect(ergebnis, isA<TimeoutException>());
    });
  });
  test('ein Seerr-Aussetzer lässt die vorhandene Reihe stehen, eine leere Antwort entfernt sie', () async {
    final start = AimflixStartSpeicher((_) {}, () {})..wechsleSitzung('server|user');
    addTearDown(start.dispose);
    Future<void> laden(Future<List<AggregatedItem>> Function() anfragen) async {
      await start.laden(erzwingen: true, ladeBanner: () async => null, nochAktuell: () => true,
        ladeReihen: () async => const AimflixStartDaten(reihen: [], kacheln: []), ladeNeuFuerDich: anfragen);
      await pumpEventQueue();
    }
    await laden(() async => [const AggregatedItem(id: 'a', serverId: 's', rawData: {})]);
    expect(start.neuFuerDich!.items.single.id, 'a');
    await laden(() async => throw TimeoutException('seerr'));
    expect(start.neuFuerDich?.items.single.id, 'a');
    await laden(() async => []);
    expect(start.neuFuerDich, isNull);
  });
  test('nur verfügbare Anfragen des eigenen Nutzers, in Antwort-Reihenfolge, ohne Dubletten', () async {
    anfragen(['c', 'a', 'c', 'b']);
    expect(await aimflixVerfuegbareAnfragen(repo), ['c', 'a', 'b']);
    verify(() => repo.getRequests(filter: 'available', requestedBy: 7, sort: 'modified', limit: 20)).called(1);
  });
  test('Anfragen ohne jellyfinMediaId werden übersprungen', () async {
    anfragen([null, ' ', '', 'film']);
    expect(await aimflixVerfuegbareAnfragen(repo), ['film']);
  });
  test('4K-Anfragen bevorzugen die 4K-Id und verwenden ersatzweise die normale Id', () async {
    for (final (is4k, id4k, erwartet) in [
      (true, 'uhd', 'uhd'),
      (true, null, 'hd'),
      (true, '  ', 'hd'),
      (false, 'uhd', 'hd'),
    ]) {
      anfragen(['hd'], is4k: is4k, id4k: id4k);
      expect(await aimflixVerfuegbareAnfragen(repo), [erwartet]);
    }
    anfragen([null], is4k: true, id4k: 'uhd');
    expect(await aimflixVerfuegbareAnfragen(repo), ['uhd']);
  });
  test('gesehene Titel fehlen, höchstens 12', () {
    final items = [
      for (var i = 0; i <= 14; i++)
        AggregatedItem(id: '$i', serverId: 's', rawData: {'UserData': {'Played': i == 1}}),
    ];
    final reihe = aimflixNeuFuerDichReihe(items)!;
    expect(reihe.title, 'Neu für dich');
    expect(reihe.items.map((i) => i.id), ['0', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12']);
    expect(aimflixNeuFuerDichReihe([items[1]]), isNull);
  });
  test('nach userDataSync played=true verschwindet der Titel aus der Reihe', () async {
    final client = _Client();
    final api = _Items();
    final factory = _Factory();
    when(() => factory.serverIdOf(client)).thenReturn('server');
    when(() => client.itemsApi).thenReturn(api);
    GetIt.I.registerSingleton<MediaServerClient>(client);
    GetIt.I.registerSingleton<MediaServerClientFactory>(factory);
    GetIt.I.registerLazySingletonAsync<SeerrRepository>(() async => repo);
    addTearDown(() => GetIt.I.reset());
    addTearDown(userDataSync.reset);
    anfragen(['b', 'a']);
    final antwort = Completer<Map<String, dynamic>>();
    when(() => api.getItems(ids: ['b', 'a'], fields: 'ProviderIds,ProductionYear,SortName',
        enableUserData: true, enableTotalRecordCount: false, recursive: true)).thenAnswer((_) => antwort.future);
    final start = AimflixStartSpeicher((_) {}, () {})..wechsleSitzung('server|user');
    addTearDown(start.dispose);
    await start.laden(ladeBanner: () async => null, nochAktuell: () => true,
      ladeReihen: () async => const AimflixStartDaten(reihen: [], kacheln: []));
    expect(start.laedt, isFalse);
    antwort.complete({'Items': [{'Id': 'a'}, {'Id': 'b'}]});
    await pumpEventQueue();
    expect(start.neuFuerDich!.items.map((i) => i.id), ['b', 'a']);
    userDataSync.publish('b', {'Played': true});
    expect(start.neuFuerDich!.items.single.id, 'a');
    start.wechsleSitzung('server|anderer');
    expect(start.neuFuerDich, isNull);
    verify(() => repo.getCurrentUser()).called(1);
  });
}
