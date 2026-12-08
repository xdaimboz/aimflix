import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';

import '../auth/repositories/session_repository.dart';
import '../data/offline/connectivity_aware_media_server_client.dart';

class AimflixSitzungspruefung {
  AimflixSitzungspruefung({this.jetzt = DateTime.now});

  final DateTime Function() jetzt;
  DateTime? _imHintergrundSeit;

  Future<void> beiZustand(AppLifecycleState zustand, VoidCallback zurAnmeldung) async {
    if (zustand == AppLifecycleState.hidden || zustand == AppLifecycleState.paused) {
      _imHintergrundSeit ??= jetzt();
      return;
    }
    if (zustand != AppLifecycleState.resumed) return;
    final beginn = _imHintergrundSeit;
    _imHintergrundSeit = null;
    if (beginn == null || jetzt().difference(beginn) < const Duration(minutes: 30)) return;

    final di = GetIt.instance;
    if (!di.isRegistered<SessionRepository>() || !di.isRegistered<MediaServerClient>()) return;
    final sitzung = di<SessionRepository>();
    final nutzer = sitzung.activeUserId;
    final server = sitzung.activeServerId;
    if (nutzer == null || server == null || sitzung.state != SessionState.ready) return;
    final client = di<MediaServerClient>();
    final token = client.accessToken;
    if (client.userId != nutzer || token == null || token.isEmpty) return;
    final online = client is ConnectivityAwareMediaServerClient ? client.onlineClient : client;
    try {
      await online.usersApi.getCurrentUser();
    } on DioException catch (e) {
      if (e.response?.statusCode != 401) return;
      // Während der Anfrage kann ein anderes Profil oder ein neuer Token aktiv werden.
      if (sitzung.state != SessionState.ready || sitzung.activeServerId != server ||
          sitzung.activeUserId != nutzer || client.accessToken != token ||
          !di.isRegistered<MediaServerClient>() || !identical(client, di<MediaServerClient>())) return;
      await sitzung.destroyCurrentSession(tokenKnownInvalid: true);
      zurAnmeldung();
    } catch (_) {
      // Auch eine unlesbare Serverantwort belegt keinen abgelaufenen Token.
    }
  }
}
