import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueNotifier, VoidCallback;
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../data/models/home_row.dart';
import '../data/utils/blocked_ratings.dart';
import '../data/utils/bounded_concurrency.dart';
import 'aimflix_featured.dart';
import 'aimflix_reihen.dart';

class AimflixKachel {
  final String marke;
  final String sammlungId;
  final String? logoUrl;
  final List<Color> farben;
  final bool weiss;

  const AimflixKachel({
    required this.marke,
    required this.sammlungId,
    required this.logoUrl,
    required this.farben,
    required this.weiss,
  });
}

class AimflixStartDaten {
  final List<HomeRow> reihen;
  final List<AimflixKachel> kacheln;
  final bool vollstaendig;

  const AimflixStartDaten({
    required this.reihen,
    required this.kacheln,
    this.vollstaendig = true,
  });
}

/// Hält den Kopf so lange wie die zugehörigen Reihen im HomeViewModel.
class AimflixStartSpeicher {
  final banner = ValueNotifier<AimflixBanner?>(null);
  final kacheln = ValueNotifier<List<AimflixKachel>>(const []);
  final void Function(List<HomeRow>) _setReihen;
  final VoidCallback _ladestandGeaendert;
  final DateTime Function() _jetzt;
  String? _sitzung;
  int _generation = 0;
  DateTime? _letzterErfolg;
  bool _hatReihendaten = false;
  bool _laedt = false;
  bool get laedt => _laedt;
  String? get sitzung => _sitzung;

  AimflixStartSpeicher(this._setReihen, this._ladestandGeaendert, {
    DateTime Function() jetzt = DateTime.now,
  }) : _jetzt = jetzt;

  void wechsleSitzung(String? schluessel) {
    if (_sitzung == schluessel) return;
    _sitzung = schluessel;
    _generation++;
    _letzterErfolg = null;
    _hatReihendaten = false;
    _laedt = false;
    banner.value = null;
    kacheln.value = const [];
    _setReihen(const []);
    _ladestandGeaendert();
  }

  Future<void> laden({
    required Future<AimflixBanner?> Function() ladeBanner,
    required Future<AimflixStartDaten?> Function() ladeReihen,
    required bool Function() nochAktuell,
  }) async {
    final erfolg = _letzterErfolg;
    if (_sitzung == null || _laedt ||
        (erfolg != null && _jetzt().difference(erfolg) <= const Duration(minutes: 10))) {
      return;
    }
    final generation = _generation;
    bool aktuell() => generation == _generation && nochAktuell();
    _laedt = true;
    _ladestandGeaendert();
    try {
      await Future.wait<void>([
        ladeBanner().then((neu) {
          if (neu != null && aktuell()) banner.value = neu;
        }),
        ladeReihen().then((daten) {
          if (daten == null || !aktuell()) return;
          if (!daten.vollstaendig && _hatReihendaten) return;
          if (daten.vollstaendig) _letzterErfolg = _jetzt();
          _hatReihendaten = daten.reihen.isNotEmpty || daten.kacheln.isNotEmpty;
          kacheln.value = daten.kacheln;
          _setReihen(daten.reihen);
        }),
      ]);
    } catch (_) {
      // Jede Quelle veröffentlicht nur ihre erfolgreiche Antwort.
    } finally {
      if (generation == _generation) {
        _laedt = false;
        _ladestandGeaendert();
      }
    }
  }

  void dispose() {
    _generation++;
    banner.dispose();
    kacheln.dispose();
  }
}

typedef _Eintrag = ({HomeRow reihe, String gruppe});

class AimflixReihenLader {
  final MediaServerClient _client;
  final String _serverId;
  final AimflixReihenKonfig _konfig;

  const AimflixReihenLader(this._client, this._serverId, this._konfig);

  List<AggregatedItem> _items(Map<String, dynamic> antwort) {
    final liste = antwort['Items'] as List? ?? const [];
    return withoutBlockedItems([
      for (final raw in liste.whereType<Map<String, dynamic>>())
        if (raw['Id'] != null)
          AggregatedItem(
            id: raw['Id'].toString(),
            serverId: _serverId,
            rawData: raw,
          ),
    ]);
  }

  Future<AimflixStartDaten> laden() async {
    final api = _client.itemsApi;
    final boxen = _items(await api.getItems(
      recursive: true,
      includeItemTypes: ['BoxSet'],
      fields: 'ProviderIds',
      limit: 500,
    ));
    final nachName = {for (final box in boxen) box.name: box};
    var vollstaendig = true;

    Future<_Eintrag?> ladeSammlung(Map<String, dynamic> sammlung) async {
      final name = sammlung['name'] as String;
      final box = nachName[name];
      if (box == null) return null;
      try {
        final antwort = await api.getItems(
          parentId: box.id,
          fields: 'ProviderIds,ProductionYear,SortName',
          limit: 300,
        );
        final items = aimflixOrdne(
          _items(antwort),
          sammlung,
          _konfig.timelines,
          aimflixFolgeAus(box.rawData),
        );
        return (
          reihe: HomeRow(
            id: 'aimflix-$name',
            title: name,
            items: items,
            rowType: HomeRowType.collections,
            totalCount: items.length,
            subtitle: sammlung['sort'] == 'timeline'
                ? 'in Reihenfolge der Handlung'
                : null,
          ),
          gruppe: sammlung['gruppe'] as String,
        );
      } catch (_) {
        vollstaendig = false;
        nachName.remove(name);
        return null;
      }
    }

    Future<List<_Eintrag>> ladeGefuellte(Iterable<Map<String, dynamic>> sammlungen) async {
      final geladen = await mapBounded<Map<String, dynamic>, _Eintrag>(
        sammlungen.toList(), 4, ladeSammlung,
      );
      return geladen.whereType<_Eintrag>().where((e) => e.reihe.items.isNotEmpty).toList();
    }

    final tvReihen = _konfig.grenzen['tvReihen']!;
    final genreReihen = _konfig.grenzen['genreReihen']!;
    final vorhanden = await ladeGefuellte(_konfig.sammlungen.where((s) => s['gruppe'] == 'marke'));
    var frei = math.min(genreReihen, tvReihen - vorhanden.length);
    final genres = _konfig.sammlungen.where((s) => s['gruppe'] == 'genre').toList();
    for (var i = 0; frei > 0 && i < genres.length;) {
      final ende = math.min(i + frei, genres.length);
      final ersatz = await ladeGefuellte(genres.sublist(i, ende));
      vorhanden.addAll(ersatz);
      frei -= ersatz.length;
      i = ende;
    }
    final ausgewaehlt = aimflixWaehleReihen(
      vorhanden,
      gruppe: (e) => e.gruppe,
      leer: (e) => e.reihe.items.isEmpty,
      tvReihen: tvReihen,
      genreReihen: genreReihen,
    );
    return AimflixStartDaten(
      vollstaendig: vollstaendig,
      reihen: [for (final e in ausgewaehlt) e.reihe],
      kacheln: [
        for (final kachel in _konfig.kacheln)
          if (nachName[kachel['sammlung']] case final box?)
            _kachel(kachel, box),
      ],
    );
  }

  AimflixKachel _kachel(Map<String, dynamic> kachel, AggregatedItem box) {
    final tag = box.logoImageTag;
    return AimflixKachel(
      marke: kachel['marke'] as String,
      sammlungId: box.id,
      logoUrl: tag == null || tag.isEmpty
          ? null
          : _client.imageApi.getLogoImageUrl(box.id, tag: tag),
      farben: [
        for (final hex in (kachel['farben'] as List).cast<String>())
          Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
      ],
      weiss: kachel['weiss'] as bool,
    );
  }
}
