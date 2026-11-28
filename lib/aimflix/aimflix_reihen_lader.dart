import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../data/models/home_row.dart';
import '../data/utils/blocked_ratings.dart';
import '../data/utils/bounded_concurrency.dart';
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

final aimflixKacheln = ValueNotifier<List<AimflixKachel>>(const []);

class AimflixStartDaten {
  final List<HomeRow> reihen;
  final List<AimflixKachel> kacheln;

  const AimflixStartDaten({required this.reihen, required this.kacheln});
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
    final geladen = await mapBounded<Map<String, dynamic>, _Eintrag>(
      _konfig.sammlungen,
      4,
      (sammlung) async {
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
          // Nur ein fehlgeschlagener Abruf schließt auch die Kachel aus.
          nachName.remove(name);
          return null;
        }
      },
    );
    final vorhanden = geladen.whereType<_Eintrag>().toList();
    final ausgewaehlt = aimflixWaehleReihen(
      vorhanden,
      gruppe: (e) => e.gruppe,
      leer: (e) => e.reihe.items.isEmpty,
      tvReihen: _konfig.grenzen['tvReihen']!,
      genreReihen: _konfig.grenzen['genreReihen']!,
    );
    return AimflixStartDaten(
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
