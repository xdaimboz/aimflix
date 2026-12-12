// aimflix: fester Server beim Start (keine Server-Auswahl wie in Moonfin).
import '../auth/repositories/server_repository.dart';
import '../util/server_url.dart';
import 'aimflix_config.dart';

/// Sorgt dafuer, dass der aimflix-Server gespeichert ist, und gibt seine Id
/// zurueck. Ein schon gespeicherter Server wird ohne neue Verbindung
/// wiederverwendet. `null`, wenn der Server nicht erreichbar ist.
Future<String?> aimflixEnsureServer(
  ServerRepository repo, {
  String? adresse,
}) async {
  final ziel = normalizeServerBaseUrl(adresse ?? aimflixServerUrl());
  for (final server in repo.servers) {
    if (normalizeServerBaseUrl(server.address) == ziel) return server.id;
  }
  final bekannt = {for (final server in repo.servers) server.id};
  final neu = await repo.addServer(ziel);
  if (neu == null) return null;
  if (ziel.startsWith('https://') &&
      !normalizeServerBaseUrl(neu.address).startsWith('https://')) {
    // Nur einen eben angelegten Eintrag entfernen; ein gespeicherter behält seine Anmeldung.
    if (!bekannt.contains(neu.id)) await repo.deleteServer(neu.id);
    return null;
  }
  return neu.id;
}
