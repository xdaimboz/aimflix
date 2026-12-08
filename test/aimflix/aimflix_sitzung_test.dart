import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/aimflix/aimflix_sitzung.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:server_core/server_core.dart';

class _Sitzung extends Mock implements SessionRepository {}
class _Client extends Mock implements MediaServerClient {}
class _Users extends Mock implements UsersApi {}

void main() {
  final anfang = DateTime.utc(2026);
  late DateTime jetzt;
  late AimflixSitzungspruefung pruefung;
  late _Sitzung sitzung;
  late _Client client;
  late _Users users;
  late int anmeldungen;

  Future<void> zustand(AppLifecycleState state) =>
      pruefung.beiZustand(state, () { anmeldungen++; });

  final request = RequestOptions(path: '/Users/Me');
  final abgelaufen = DioException(requestOptions: request,
      response: Response<void>(requestOptions: request, statusCode: 401));

  setUp(() {
    jetzt = anfang;
    anmeldungen = 0;
    pruefung = AimflixSitzungspruefung(jetzt: () => jetzt);
    sitzung = _Sitzung();
    client = _Client();
    users = _Users();
    GetIt.instance.registerSingleton<SessionRepository>(sitzung);
    GetIt.instance.registerSingleton<MediaServerClient>(client);
    when(() => sitzung.state).thenReturn(SessionState.ready);
    when(() => sitzung.activeUserId).thenReturn('eins');
    when(() => sitzung.activeServerId).thenReturn('server');
    when(() => client.userId).thenReturn('eins');
    when(() => client.accessToken).thenReturn('alt');
    when(() => client.usersApi).thenReturn(users);
    when(() => sitzung.destroyCurrentSession(tokenKnownInvalid: true))
        .thenAnswer((_) async {});
  });
  tearDown(() => GetIt.instance.reset());

  test('Ab Minute 30 führt ein 401 genau einmal zur Anmeldung', () async {
    when(() => users.getCurrentUser()).thenThrow(abgelaufen);
    await zustand(AppLifecycleState.hidden);
    jetzt = anfang.add(const Duration(seconds: 1));
    await zustand(AppLifecycleState.paused);
    jetzt = anfang.add(const Duration(minutes: 30));
    await zustand(AppLifecycleState.resumed);
    await zustand(AppLifecycleState.resumed);
    verify(() => users.getCurrentUser()).called(1);
    verify(() => sitzung.destroyCurrentSession(tokenKnownInvalid: true)).called(1);
    expect(anmeldungen, 1);
  });

  test('Ohne Netzwerk bleibt die Sitzung erhalten', () async {
    when(() => users.getCurrentUser()).thenThrow(DioException(
      requestOptions: request, type: DioExceptionType.connectionError,
    ));
    await zustand(AppLifecycleState.paused);
    jetzt = anfang.add(const Duration(hours: 1));
    await zustand(AppLifecycleState.resumed);
    verify(() => users.getCurrentUser()).called(1);
    verifyNever(() => sitzung.destroyCurrentSession(tokenKnownInvalid: true));
    expect(anmeldungen, 0);
  });

  test('Eine kurze Pause löst keine Anfrage aus', () async {
    await zustand(AppLifecycleState.paused);
    jetzt = anfang.add(const Duration(minutes: 29, seconds: 59));
    await zustand(AppLifecycleState.resumed);
    verifyNever(() => users.getCurrentUser());
    expect(anmeldungen, 0);
  });

  test('Eine späte 401 gilt nur für den geprüften Token', () async {
    final antwort = Completer<ServerUser>();
    when(() => users.getCurrentUser()).thenAnswer((_) => antwort.future);
    await zustand(AppLifecycleState.paused);
    jetzt = anfang.add(const Duration(hours: 1));
    final lauf = zustand(AppLifecycleState.resumed);
    when(() => client.accessToken).thenReturn('neu');
    antwort.completeError(abgelaufen);
    await lauf;
    verifyNever(() => sitzung.destroyCurrentSession(tokenKnownInvalid: true));
    expect(anmeldungen, 0);
  });
}
