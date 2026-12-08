import 'dart:convert';

import 'package:collection/collection.dart' show mergeSort;
import 'package:flutter/services.dart' show rootBundle;

import '../data/models/aggregated_item.dart';

class AimflixReihenKonfig {
  final Map<String, dynamic> timelines;
  final List<Map<String, dynamic>> sammlungen;
  final List<Map<String, dynamic>> kacheln;
  final Map<String, int> grenzen;

  const AimflixReihenKonfig._(
    this.timelines,
    this.sammlungen,
    this.kacheln,
    this.grenzen,
  );

  factory AimflixReihenKonfig.fromJson(Map<String, dynamic> json) =>
      AimflixReihenKonfig._(
        json['timelines'] as Map<String, dynamic>,
        (json['sammlungen'] as List).cast<Map<String, dynamic>>(),
        (json['kacheln'] as List).cast<Map<String, dynamic>>(),
        Map<String, int>.from(json['grenzen'] as Map),
      );

  static Future<AimflixReihenKonfig>? _ladung;
  // Spätere Aufrufer erhalten den Wert in ihrer eigenen Zone.
  static AimflixReihenKonfig? _gespeichert;
  static Future<AimflixReihenKonfig> laden() async => _gespeichert ?? (_ladung ??= _lesen());

  static Future<AimflixReihenKonfig> _lesen() async {
    try {
      final text = await rootBundle.loadString('assets/aimflix/reihen.json', cache: false);
      return _gespeichert = AimflixReihenKonfig.fromJson(jsonDecode(text) as Map<String, dynamic>);
    } finally {
      _ladung = null;
    }
  }

  static Future<AimflixReihenKonfig> ausSpeicher() => laden();
}

List<String> aimflixFolgeAus(Map<String, dynamic>? boxSetRaw) {
  final ids = boxSetRaw?['ProviderIds'] as Map?;
  final String folge = ids?['AimflixFolge']?.toString() ?? '';
  return folge.split(',').where((id) => id.isNotEmpty).toList();
}

String _sortName(AggregatedItem item) {
  final name = item.sortName;
  return (name == null || name.isEmpty ? item.name : name).toLowerCase();
}

List<AggregatedItem> aimflixOrdne(
  List<AggregatedItem> items,
  Map<String, dynamic> sammlung,
  Map<String, dynamic> timelines,
  List<String> folge,
) {
  final sort = sammlung['sort'];
  if (sort == 'zuletzt') {
    final platz = <String, int>{};
    for (final (index, id) in folge.indexed) {
      platz.putIfAbsent(id, () => index);
    }
    // Unbekannte IDs folgen rückwärts in der ursprünglichen Serverreihenfolge.
    final mitRang = [
      for (final (index, item) in items.indexed)
        (platz[item.id] ?? (folge.length + items.length - index), item),
    ];
    mergeSort(mitRang, compare: (a, b) => a.$1.compareTo(b.$1));
    return [for (final eintrag in mitRang) eintrag.$2];
  }

  final positionen = <String, int>{};
  if (sort == 'timeline') {
    final timeline = timelines[sammlung['wert']] as List? ?? const [];
    for (final eintrag in timeline.cast<Map<String, dynamic>>()) {
      positionen['${eintrag['art']}:${eintrag['tmdb']}'] = eintrag['pos'] as int;
    }
  }
  int position(AggregatedItem item) {
    final art = item.type == 'Series' ? 'tv' : 'movie';
    final ids = item.rawData['ProviderIds'] as Map?;
    final String tmdb = ids?['Tmdb']?.toString() ?? '';
    final id = tmdb.isNotEmpty ? tmdb : (ids?['tmdb']?.toString() ?? '');
    return positionen['$art:$id'] ?? 1000000000;
  }

  final liste = items.toList();
  mergeSort(liste, compare: (a, b) {
    if (positionen.isNotEmpty) {
      final nachPosition = position(a).compareTo(position(b));
      if (nachPosition != 0) return nachPosition;
    }
    final nachJahr = (a.productionYear ?? 0).compareTo(b.productionYear ?? 0);
    if (nachJahr != 0) return sort == 'neu' ? -nachJahr : nachJahr;
    return _sortName(a).compareTo(_sortName(b));
  });
  return liste;
}

List<T> aimflixWaehleReihen<T>(
  List<T> eintraege, {
  required String Function(T) gruppe,
  required bool Function(T) leer,
  required int tvReihen,
  required int genreReihen,
}) {
  final marken = <T>[];
  final genres = <T>[];
  for (final eintrag in eintraege) {
    if (leer(eintrag)) continue;
    final art = gruppe(eintrag);
    if (art == 'marke') {
      marken.add(eintrag);
    } else if (art == 'genre' && genres.length < genreReihen) {
      genres.add(eintrag);
    }
  }
  return marken.followedBy(genres).take(tvReihen).toList();
}
