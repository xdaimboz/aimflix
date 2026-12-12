import '../data/models/aggregated_item.dart';
import '../data/models/home_row.dart';
import '../data/repositories/seerr_repository.dart';

/// Wirft bei Fehler und Zeitlimit. Eine leere Liste heißt, dass es nichts gibt.
Future<List<String>> aimflixVerfuegbareAnfragen(SeerrRepository repo) async {
  Future<List<String>> laden() async {
    await repo.ensureInitialized();
    if (!repo.isAvailable) {
      if (repo.aimflixPruefungGescheitert) {
        throw StateError('Seerr-Prüfung fehlgeschlagen');
      }
      return [];
    }
    final user = await repo.getCurrentUser();
    final antwort = await repo.getRequests(
      filter: 'available', requestedBy: user.id, sort: 'modified', limit: 20,
    );
    final ids = <String>{};
    for (final anfrage in antwort.results) {
      final media = anfrage.media;
      final id4k = anfrage.is4k ? media?.jellyfinMediaId4k?.trim() : null;
      final id = id4k != null && id4k.isNotEmpty ? id4k : media?.jellyfinMediaId?.trim();
      if (id != null && id.isNotEmpty) ids.add(id);
    }
    return ids.toList();
  }

  return laden().timeout(const Duration(seconds: 5));
}

HomeRow? aimflixNeuFuerDichReihe(List<AggregatedItem> items) {
  final offen = items.where((i) => !i.isPlayed).take(12).toList();
  if (offen.isEmpty) return null;
  return HomeRow(id: 'aimflix-neu-fuer-dich', title: 'Neu für dich', items: offen,
    rowType: HomeRowType.collections, totalCount: offen.length);
}
