import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/data/models/home_row.dart';
import 'package:moonfin/data/models/media_bar_state.dart';
import 'package:moonfin/data/repositories/mdblist_repository.dart';
import 'package:moonfin/data/repositories/media_bar_repository.dart';
import 'package:moonfin/data/repositories/multi_server_repository.dart';
import 'package:moonfin/data/services/home_row_cache_store.dart';
import 'package:moonfin/data/services/row_data_source.dart';
import 'package:moonfin/data/viewmodels/media_bar_view_model.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/screens/home/home_view_model.dart';
import 'package:server_core/server_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Cache extends Mock implements HomeRowCacheStore {}
class _Medien extends Mock implements MediaBarRepository {}
class _Bewertungen extends Mock implements MdbListRepository {}
class _Client extends Mock implements MediaServerClient {}
class _Reihen extends Mock implements RowDataSource {}
class _Server extends Mock implements MultiServerRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Nutzerwechsel während des Ladens verwirft Antworten und vorgemerkte Abrufe', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferenceStore();
    await store.init();
    final prefs = UserPreferences(store);
    await prefs.set(UserPreferences.lastExternalRowsRefreshTime, DateTime.now().millisecondsSinceEpoch);
    final client = _Client();
    when(() => client.userId).thenReturn('alt');
    when(() => client.baseUrl).thenReturn('https://test.invalid');
    final cache = _Cache();
    final reihen = Completer<List<HomeRow>?>();
    when(() => cache.read(any())).thenAnswer((_) => reihen.future);
    final repo = _Medien();
    final medien = Completer<MediaBarState>();
    when(() => repo.loadItems()).thenAnswer((_) => medien.future);
    final leiste = MediaBarViewModel(repo, _Bewertungen(), prefs, client);
    final start = HomeViewModel(dataSource: _Reihen(), prefs: prefs, client: client,
        mediaBarViewModel: leiste, multiServerRepo: _Server(), cacheStore: cache);

    final geladen = start.load();
    await start.load(forceRefresh: true);
    await leiste.load(force: true);
    start.dispose();
    leiste.dispose();
    reihen.complete(const [HomeRow(id: 'alt', title: 'Altes Profil', rowType: HomeRowType.resume)]);
    medien.complete(const MediaBarDisabled());
    await geladen;
    await pumpEventQueue();

    verify(() => cache.read(any())).called(1);
    verify(() => repo.loadItems()).called(1);
    expect(start.rows, isEmpty);
    expect(leiste.state, isA<MediaBarLoading>());
  });
}
