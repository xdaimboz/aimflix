import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueNotifier, VoidCallback;
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../data/models/home_row.dart';
import '../data/repositories/seerr_repository.dart';
import '../data/services/media_server_client_factory.dart';
import '../data/services/user_data_sync.dart';
import '../data/utils/blocked_ratings.dart';
import '../data/utils/bounded_concurrency.dart';
import 'aimflix_featured.dart';
import 'aimflix_neu_fuer_dich.dart';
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
  List<HomeRow> _reihen = const [];
  List<AggregatedItem> _anfragen = const [];
  HomeRow? neuFuerDich;
  bool _laedt = false;
  bool get laedt => _laedt;
  String? get sitzung => _sitzung;

  AimflixStartSpeicher(this._setReihen, this._ladestandGeaendert, {
    this._jetzt = DateTime.now,
  }) {
    userDataSync.addListener(_nutzerdatenAbgleichen);
  }

  List<HomeRow> _mitNutzerdaten(List<HomeRow> reihen) {
    List<HomeRow>? neu;
    for (final (i, reihe) in reihen.indexed) {
      final items = userDataSync.applyAll(reihe.items);
      if (identical(items, reihe.items)) continue;
      neu ??= reihen.toList();
      neu[i] = reihe.copyWith(items: items);
    }
    return neu ?? reihen;
  }

  void _nutzerdatenAbgleichen() {
    final anfragen = userDataSync.applyAll(_anfragen);
    if (!identical(anfragen, _anfragen)) _setAnfragen(anfragen);
    final neu = _mitNutzerdaten(_reihen);
    if (identical(neu, _reihen)) return;
    _reihen = neu;
    _setReihen(neu);
  }

  void wechsleSitzung(String? schluessel) {
    if (_sitzung == schluessel) return;
    _sitzung = schluessel;
    _generation++;
    _letzterErfolg = null;
    _reihen = const [];
    _anfragen = const [];
    neuFuerDich = null;
    _laedt = false;
    banner.value = null;
    kacheln.value = const [];
    _setReihen(const []);
    _ladestandGeaendert();
  }

  void _setAnfragen(List<AggregatedItem> items) {
    _anfragen = items;
    final neu = aimflixNeuFuerDichReihe(items);
    if (neu == null && neuFuerDich == null) return;
    neuFuerDich = neu;
    _ladestandGeaendert();
  }

  Future<void> _anfragenLaden(bool Function() aktuell,
      Future<List<AggregatedItem>> Function()? ladeNeuFuerDich) async {
    try {
      final items = await (ladeNeuFuerDich?.call() ?? AimflixReihenLader._anfragenLaden(aktuell));
      if (aktuell()) _setAnfragen(userDataSync.applyAll(items));
    } catch (_) {
      // Bei einem Aussetzer bleibt die Reihe stehen wie Banner und Sammlungen.
    }
  }

  Future<void> laden({
    bool erzwingen = false,
    required Future<AimflixBanner?> Function() ladeBanner,
    required Future<AimflixStartDaten?> Function() ladeReihen,
    Future<List<AggregatedItem>> Function()? ladeNeuFuerDich,
    required bool Function() nochAktuell,
  }) async {
    final erfolg = _letzterErfolg;
    final frisch = erfolg != null && _jetzt().difference(erfolg) <= const Duration(minutes: 10);
    if (_sitzung == null || (!erzwingen && (_laedt || frisch))) return;
    final generation = ++_generation;
    bool aktuell() => generation == _generation && nochAktuell();
    _letzterErfolg = null;
    _laedt = true;
    _ladestandGeaendert();
    unawaited(_anfragenLaden(aktuell, ladeNeuFuerDich));
    try {
      final geladen = await Future.wait<bool>([
        ladeBanner().then((neu) {
          if (neu == null || !aktuell()) return false;
          banner.value = neu.titel.isEmpty ? null : neu;
          return true;
        }),
        ladeReihen().then((daten) {
          if (daten == null || !aktuell()) return false;
          if (!daten.vollstaendig && (_reihen.isNotEmpty || kacheln.value.isNotEmpty)) return false;
          _reihen = _mitNutzerdaten(daten.reihen);
          kacheln.value = daten.kacheln;
          _setReihen(_reihen);
          return daten.vollstaendig;
        }),
      ]);
      if (aktuell() && !geladen.contains(false)) _letzterErfolg = _jetzt();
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
    userDataSync.removeListener(_nutzerdatenAbgleichen);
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

  static Future<List<AggregatedItem>> _anfragenLaden(bool Function() aktuell) async {
    final di = GetIt.instance;
    if (!di.isRegistered<SeerrRepository>()) return [];
    final client = di<MediaServerClient>();
    final serverId = di<MediaServerClientFactory>().serverIdOf(client);
    final ids = await di.getAsync<SeerrRepository>().then(aimflixVerfuegbareAnfragen)
        .timeout(const Duration(seconds: 5));
    if (ids.isEmpty || !aktuell()) return [];
    final antwort = await client.itemsApi.getItems(
      ids: ids, fields: 'ProviderIds,ProductionYear,SortName', recursive: true,
      enableUserData: true, enableTotalRecordCount: false,
    );
    String normal(String id) => id.replaceAll('-', '').toLowerCase();
    final nachId = {for (final item in _items(antwort, serverId)) normal(item.id): item};
    return [for (final id in ids) ?nachId.remove(normal(id))];
  }

  static List<AggregatedItem> _items(Map<String, dynamic> antwort, String serverId) {
    final liste = antwort['Items'] as List? ?? const [];
    return withoutBlockedItems([
      for (final raw in liste.whereType<Map<String, dynamic>>())
        if (raw['Id'] != null)
          AggregatedItem(
            id: raw['Id'].toString(),
            serverId: serverId,
            rawData: raw,
          ),
    ]);
  }

  Future<AimflixStartDaten> laden() async {
    final api = _client.itemsApi;
    final gesucht = {
      for (final s in _konfig.sammlungen) s['name'] as String,
      for (final k in _konfig.kacheln) k['sammlung'] as String,
    };
    final nachId = <String, AggregatedItem>{};
    const seite = 40;
    for (var start = 0; gesucht.isNotEmpty; start += seite) {
      final antwort = await api.getItems(
        recursive: true, includeItemTypes: ['BoxSet'], fields: 'ProviderIds',
        enableImageTypes: 'Logo', enableUserData: false, enableTotalRecordCount: false,
        startIndex: start, limit: seite,
      );
      for (final box in _items(antwort, _serverId)) {
        if (gesucht.contains(box.name)) nachId[box.id] = box;
      }
      if (((antwort['Items'] as List?)?.length ?? 0) < seite) break;
    }
    var vollstaendig = true;

    Future<_Eintrag?> ladeSammlung((Map<String, dynamic>, AggregatedItem) auftrag) async {
      final (sammlung, box) = auftrag;
      try {
        final sortierung = sammlung['sort'];
        final nachJahr = sortierung == 'neu' || sortierung == 'jahr';
        final antwort = await api.getItems(
          parentId: box.id,
          fields: 'ProviderIds,ProductionYear,SortName',
          sortBy: nachJahr ? 'ProductionYear,SortName' : null,
          sortOrder: sortierung == 'neu' ? 'Descending,Ascending' : null,
          enableTotalRecordCount: false,
          // shortcut: Lokale Sortierung erfasst 300 Titel, bei größeren Sammlungen vor dem Sortieren nachladen.
          limit: nachJahr ? 40 : 300,
        );
        final items = aimflixOrdne(
          _items(antwort, _serverId),
          sammlung,
          _konfig.timelines,
          aimflixFolgeAus(box.rawData),
        );
        return (
          reihe: HomeRow(
            id: 'aimflix-${box.id}',
            title: box.name,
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
        nachId.remove(box.id);
        return null;
      }
    }

    Future<List<_Eintrag>> ladeGefuellte(Iterable<Map<String, dynamic>> sammlungen) async {
      final auftraege = [
        for (final sammlung in sammlungen)
          for (final box in nachId.values)
            if (box.name == sammlung['name']) (sammlung, box),
      ];
      final geladen = await mapBounded(auftraege, 4, ladeSammlung);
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
          for (final box in nachId.values)
            if (box.name == kachel['sammlung']) _kachel(kachel, box),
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
          : _client.imageApi.getLogoImageUrl(box.id, maxWidth: 240, tag: tag),
      farben: [
        for (final hex in (kachel['farben'] as List).cast<String>())
          Color(0xFF000000 | int.parse(hex.substring(1), radix: 16)),
      ],
      weiss: kachel['weiss'] as bool,
    );
  }
}
