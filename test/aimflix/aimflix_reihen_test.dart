import 'package:flutter_test/flutter_test.dart';
import 'package:moonfin/aimflix/aimflix_reihen.dart';
import 'package:moonfin/data/models/aggregated_item.dart';

AggregatedItem film(
  String id,
  String name,
  int tmdb,
  int jahr, {
  String typ = 'Movie',
  String? sortName,
}) => AggregatedItem(
  id: id,
  serverId: 'server',
  rawData: {
    'Id': id,
    'Name': name,
    'ProviderIds': {'Tmdb': '$tmdb'},
    'ProductionYear': jahr,
    'Type': typ,
    'SortName': sortName,
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AimflixReihenKonfig konfig;
  setUpAll(() async {
    konfig = await AimflixReihenKonfig.laden();
  });

  Iterable<String> sortiert(
    String name,
    List<AggregatedItem> items, [
    List<String> folge = const [],
  ]) => aimflixOrdne(
    items,
    konfig.sammlungen.singleWhere((s) => s['name'] == name),
    konfig.timelines,
    folge,
  ).map((item) => item.id);

  test('Das Asset enthält sechs Kacheln und acht TV-Reihen', () {
    expect(konfig.kacheln, hasLength(6));
    expect(konfig.grenzen['tvReihen'], 8);
  });

  test('MCU folgt der Handlung und hängt unbekannte Titel an', () {
    expect(sortiert('Marvel Cinematic Universe', [
      film('c', 'GotG Vol. 3', 447365, 2023),
      film('x', 'Unbekannt', 999999999, 2030),
      film('b', 'Spider-Man: Homecoming', 315635, 2017),
      film('a', 'GotG', 118340, 2014),
    ]), ['a', 'b', 'c', 'x']);
  });

  test('Star Wars unterscheidet Film und Serie bei derselben TMDb-ID', () {
    final items = [
      film('m', 'Film', 1228710, 2026),
      film('s', 'Maul', 289219, 2026, typ: 'Series'),
      film('e', 'Episode III', 1895, 2005),
    ];
    expect(sortiert('Star Wars', items), ['e', 's', 'm']);
    expect(sortiert('Star Wars', [...items, film('x', 'Maul', 289219, 2000)]),
        ['e', 's', 'm', 'x']);
  });

  test('Pixar und Action sortieren nach Jahr, bei Gleichstand nach Namen', () {
    final items = [
      film('a', 'z', 1, 2015, sortName: 'alpha'),
      film('b', 'Alt', 2, 2008),
      film('c', 'Neu', 3, 2023),
      film('d', 'Beta', 4, 2015, sortName: ''),
    ];
    expect(sortiert('Pixar', items), ['b', 'a', 'd', 'c']);
    expect(sortiert('Action', items), ['c', 'a', 'd', 'b']);
  });

  test('Zuletzt übernimmt die Folge und dreht die übrigen Items um', () {
    final items = [for (final id in ['a', 'b', 'c', 'd']) film(id, id, 0, 0)];
    expect(sortiert('xdaimboz empfiehlt', items, ['b', 'x', 'a']),
        ['b', 'a', 'd', 'c']);
    expect(sortiert('xdaimboz empfiehlt', items, ['b', 'a', 'b']),
        ['b', 'a', 'd', 'c']);
    expect(sortiert('xdaimboz empfiehlt', items.sublist(0, 3)), ['c', 'b', 'a']);
    expect(items.map((item) => item.id), ['a', 'b', 'c', 'd']);
  });

  test('AimflixFolge liest die nichtleeren IDs aus den ProviderIds', () {
    List<String> aus(String wert) =>
        aimflixFolgeAus({'ProviderIds': {'AimflixFolge': wert}});
    expect(aus('b,x,a'), ['b', 'x', 'a']);
    expect(aus('b,,a,'), ['b', 'a']);
    expect(aus(''), isEmpty);
    expect(aimflixFolgeAus({'ProviderIds': {}}), isEmpty);
    expect(aimflixFolgeAus({}), isEmpty);
    expect(aimflixFolgeAus(null), isEmpty);
  });

  test('TV zeigt volle Marken zuerst und füllt freie Plätze mit Genres', () {
    List<Map<String, dynamic>> auswahl({String? leereSammlung}) =>
        aimflixWaehleReihen(
          konfig.sammlungen,
          gruppe: (s) => s['gruppe'] as String,
          leer: (s) => s['name'] == leereSammlung,
          tvReihen: konfig.grenzen['tvReihen']!,
          genreReihen: konfig.grenzen['genreReihen']!,
        );
    final alle = auswahl();
    expect(alle, hasLength(8));
    expect(alle.first['name'], 'xdaimboz empfiehlt');
    expect(alle.map((s) => s['gruppe']), everyElement('marke'));
    final ohneErste = auswahl(leereSammlung: 'xdaimboz empfiehlt');
    expect(ohneErste, hasLength(8));
    expect(ohneErste, isNot(contains(alle.first)));
    expect(ohneErste.last['gruppe'], 'genre');
  });

  test('Das Genre-Limit gilt auch bei freien TV-Plätzen', () {
    final auswahl = aimflixWaehleReihen(
      ['genre', 'marke', 'genre', 'genre'],
      gruppe: (s) => s,
      leer: (_) => false,
      tvReihen: 8,
      genreReihen: 2,
    );
    expect(auswahl, ['marke', 'genre', 'genre']);
  });
}
