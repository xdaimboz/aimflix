import 'package:get_it/get_it.dart';

import '../data/models/aggregated_item.dart';
import '../data/services/background_service.dart';
import '../data/services/media_server_client_factory.dart';
import '../data/utils/blocked_ratings.dart';

AggregatedItem? aimflixErsterBildtitel(Iterable<AggregatedItem> titel) =>
    titel.where((i) => i.backdropImageTags.isNotEmpty).firstOrNull;

/// Der Speicher gehört zur geöffneten Bibliothek. Auch eine laufende Anfrage
/// oder eine Sammlung ohne passenden Titel wird nur einmal nachgeschlagen.
class AimflixSammlungBild {
  final _treffer = <(String, String), Future<AggregatedItem?>>{};

  Future<void> waehle(
    AggregatedItem item, {
    required bool Function(AggregatedItem) hatBild,
    required Future<AggregatedItem?> Function(AggregatedItem) laden,
    required bool Function() aktuell,
    required void Function(AggregatedItem?) anzeigen,
  }) async {
    AggregatedItem? titel = item;
    if (item.type == 'BoxSet' && !hatBild(item)) {
      final key = (item.serverId, item.id);
      titel = await _treffer.putIfAbsent(key, () =>
          Future<AggregatedItem?>.sync(() => laden(item)).catchError((Object _) {
            _treffer.remove(key);
            return null;
          }));
    }
    if (aktuell()) anzeigen(titel);
  }

  Future<void> zeige(
    AggregatedItem item, {
    required BackgroundService hintergrund,
    required bool Function() aktuell,
    void Function(String?)? vorschau,
  }) => waehle(
    item,
    hatBild: (titel) => hintergrund.backdropUrlsFor(titel).isNotEmpty,
    laden: _ladeTitel,
    aktuell: aktuell,
    anzeigen: (titel) {
      if (vorschau != null) {
        vorschau(titel == null ? null : hintergrund.backdropUrlsFor(titel).firstOrNull);
      } else {
        hintergrund.setBackground(titel, context: BlurContext.browsing);
      }
    },
  );

  Future<AggregatedItem?> _ladeTitel(AggregatedItem box) async {
    final client = GetIt.instance<MediaServerClientFactory>()
        .clientForServerOrActive(box.serverId);
    // shortcut: Acht Mitglieder prüfen, bis die API nach vorhandenen Backdrops filtern kann.
    final daten = await client.itemsApi.getItems(
      parentId: box.id, limit: 8, fields: '',
      enableImageTypes: 'Backdrop', imageTypeLimit: 1,
      enableTotalRecordCount: false, enableUserData: false,
    );
    final liste = daten['Items'] as List? ?? const [];
    final kandidaten = liste.whereType<Map<String, dynamic>>()
        .where((raw) => raw['Id']?.toString().isNotEmpty == true)
        .map((raw) => AggregatedItem(id: raw['Id'].toString(), serverId: box.serverId, rawData: raw))
        .where((titel) => !isRatingBlocked(titel.officialRating));
    return aimflixErsterBildtitel(kandidaten);
  }
}
