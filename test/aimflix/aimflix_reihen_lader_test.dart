import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_reihen.dart';
import 'package:moonfin/aimflix/aimflix_reihen_lader.dart';
import 'package:moonfin/data/models/home_row.dart';
import 'package:server_core/server_core.dart' as server;

class _Items extends Fake implements server.ItemsApi {
  final boxen = <Map<String, dynamic>>[];
  final inhalte = <String, List<Map<String, dynamic>>>{};
  final abfragen = <Map<Symbol, dynamic>>[];
  String? defekt;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #getItems) {
      return super.noSuchMethod(invocation);
    }
    final argumente = invocation.namedArguments;
    abfragen.add(argumente);
    final parent = argumente[#parentId];
    if (parent != null && parent == defekt) {
      return Future<Map<String, dynamic>>.error(StateError('Sammlung offline'));
    }
    return Future.value(<String, dynamic>{
      'Items': parent == null ? boxen : inhalte[parent]!,
    });
  }
}

class _Bilder extends Fake implements server.ImageApi {
  @override
  String getLogoImageUrl(String itemId, {int? maxWidth, String? tag}) =>
      '/Items/$itemId/Images/Logo?tag=$tag';
}

class _Client extends Fake implements server.MediaServerClient {
  @override
  final _Items itemsApi = _Items();
  @override
  final _Bilder imageApi = _Bilder();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AimflixReihenKonfig konfig;
  late _Client client;
  late AimflixReihenLader lader;
  const mcu = 'Marvel Cinematic Universe';

  setUpAll(() async {
    konfig = await AimflixReihenKonfig.laden();
  });
  setUp(() {
    client = _Client();
    final api = client.itemsApi;
    for (final sammlung in konfig.sammlungen.reversed) {
      final name = sammlung['name'] as String;
      final id = 'box-$name';
      api.boxen.add({
        'Name': name,
        'Id': id,
        if (name == 'Disney') 'ImageTags': {'Logo': 'tag1'},
        if (name == 'xdaimboz empfiehlt')
          'ProviderIds': {'AimflixFolge': 'b,a'},
      });
      api.inhalte[id] = [
        {'Id': 'a', 'Type': 'Movie', 'ProviderIds': {'Tmdb': '447365'}},
        {'Id': 'b', 'Type': 'Movie', 'ProviderIds': {'tmdb': '118340'}},
        {'Id': 'c', 'Type': 'Movie'},
      ];
    }
    lader = AimflixReihenLader(client, 'server', konfig);
  });

  test('Bei acht gefüllten Marken werden nur deren Inhalte abgefragt', () async {
    await lader.laden();
    final abfragen = client.itemsApi.abfragen;
    final boxen = abfragen.singleWhere((q) => q[#parentId] == null);
    expect(boxen[#includeItemTypes], ['BoxSet']);
    expect(boxen[#recursive], isTrue);
    expect(boxen[#fields], 'ProviderIds');
    expect(boxen[#limit], 500);
    final inhalte = abfragen.where((q) => q[#parentId] != null);
    final marken = konfig.sammlungen.where((s) => s['gruppe'] == 'marke');
    expect(marken.length, 8);
    expect(inhalte.map((q) => q[#parentId]),
        unorderedEquals(marken.map((s) => 'box-${s['name']}')));
    for (final q in inhalte) {
      expect(q[#limit], 300);
      expect((q[#fields] as String).split(','),
          unorderedEquals(['ProviderIds', 'ProductionYear', 'SortName']));
    }
  });

  test('Reihen, Inhalte und Kacheln folgen ihrer jeweiligen Vorgabe', () async {
    final daten = await lader.laden();
    expect(daten.reihen.map((r) => r.title), [
      'xdaimboz empfiehlt', mcu, 'Spider-Man', 'Star Wars',
      'Pixar', 'Disney', 'Studio Ghibli', 'James Bond 007',
    ]);
    final marvel = daten.reihen[1];
    expect(marvel.id, 'aimflix-$mcu');
    expect(marvel.rowType, HomeRowType.collections);
    expect(marvel.totalCount, 3);
    expect(marvel.subtitle, 'in Reihenfolge der Handlung');
    expect(marvel.items.map((i) => i.id), ['b', 'a', 'c']);
    expect(marvel.items.map((i) => i.serverId), everyElement('server'));
    expect(daten.reihen.first.items.map((i) => i.id), ['b', 'a', 'c']);
    expect(daten.reihen[4].subtitle, isNull);
    expect(daten.kacheln.map((k) => k.marke),
        ['Disney', 'Pixar', 'Marvel', 'Star Wars', 'Studio Ghibli', '007']);
    final disney = daten.kacheln.first;
    expect(disney.sammlungId, 'box-Disney');
    expect(disney.logoUrl, '/Items/box-Disney/Images/Logo?tag=tag1');
    expect(disney.farben, [const Color(0xFF050F33), const Color(0xFF1B4AA8)]);
    expect(disney.weiss, isTrue);
    expect(daten.kacheln[1].logoUrl, isNull);
    expect(daten.kacheln[2].weiss, isFalse);
  });

  test('Fehlende und fehlerhafte Sammlungen fallen einzeln aus', () async {
    client.itemsApi.boxen.removeWhere((box) => box['Name'] == 'Disney');
    client.itemsApi.defekt = 'box-Pixar';
    final daten = await lader.laden();
    expect(daten.vollstaendig, isFalse);
    expect(daten.reihen.map((r) => r.title), [
      'xdaimboz empfiehlt', mcu, 'Spider-Man', 'Star Wars',
      'Studio Ghibli', 'James Bond 007', 'Abenteuer', 'Action',
    ]);
    expect(daten.kacheln.map((k) => k.marke),
        ['Marvel', 'Star Wars', 'Studio Ghibli', '007']);
  });

  test('Eine vorhandene leere Sammlung hat weiterhin eine Kachel', () async {
    client.itemsApi.inhalte['box-Disney'] = [];
    final daten = await lader.laden();
    expect(daten.reihen.map((r) => r.title), isNot(contains('Disney')));
    expect(daten.kacheln.first.marke, 'Disney');
    final genres = konfig.sammlungen.where((s) => s['gruppe'] == 'genre');
    final genreIds = genres.map((s) => 'box-${s['name']}').toSet();
    final geladen = client.itemsApi.abfragen.map((q) => q[#parentId]).where(genreIds.contains);
    expect(geladen, ['box-Abenteuer']);
  });
}
