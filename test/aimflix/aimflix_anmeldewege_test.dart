import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:moonfin/aimflix/aimflix_theme.dart';
import 'package:moonfin/auth/models/server.dart';
import 'package:moonfin/auth/models/user.dart';
import 'package:moonfin/auth/repositories/auth_repository.dart';
import 'package:moonfin/auth/repositories/plex_repository.dart';
import 'package:moonfin/auth/repositories/server_repository.dart';
import 'package:moonfin/auth/repositories/server_user_repository.dart';
import 'package:moonfin/auth/repositories/session_repository.dart';
import 'package:moonfin/auth/store/authentication_preferences.dart';
import 'package:moonfin/auth/store/authentication_store.dart';
import 'package:moonfin/data/services/media_server_client_factory.dart';
import 'package:moonfin/l10n/app_localizations.dart';
import 'package:moonfin/preference/user_preferences.dart';
import 'package:moonfin/ui/navigation/destinations.dart';
import 'package:moonfin/ui/screens/auth/server_screen.dart';
import 'package:moonfin/ui/screens/auth/server_select_screen.dart';
import 'package:moonfin/ui/theme/app_theme.dart';
import 'package:moonfin/ui/widgets/profile_carousel.dart';
import 'package:moonfin/ui/widgets/user_menu_dialog.dart';
import 'package:moonfin/util/platform_detection.dart';
import 'package:moonfin_design/moonfin_design.dart' show ThemeRegistry;
import 'package:server_core/server_core.dart' show DeviceInfo, ServerType;

class _Server extends Mock implements ServerRepository {}
class _Nutzer extends Mock implements ServerUserRepository {}
class _Sitzung extends Mock implements SessionRepository {}
class _Auth extends Mock implements AuthRepository {}
class _Plex extends Mock implements PlexRepository {}
class _Factory extends Mock implements MediaServerClientFactory {}
class _Prefs extends Mock implements AuthenticationPreferences {}
class _Store extends Mock implements AuthenticationStore {}
class _UserPrefs extends Mock implements UserPreferences {}

void main() {
  final server = Server(id: 'fest', name: 'aimflix', address: 'https://test.invalid',
      version: '10.11.0', serverType: ServerType.jellyfin, dateAdded: DateTime.utc(2026));
  late _Server repo;
  late _Nutzer nutzer;
  late _Sitzung sitzung;
  late _Store store;

  setUp(() {
    PlatformDetection.setInterfaceLayout(InterfaceLayout.tv);
    ThemeRegistry.registerStoreTheme(aimflixThemeSpec);
    ThemeRegistry.setActiveById('aimflix');
    repo = _Server();
    nutzer = _Nutzer();
    sitzung = _Sitzung();
    store = _Store();
    when(() => repo.loadStoredServers()).thenAnswer((_) async {});
    GetIt.instance
      ..registerSingleton<ServerRepository>(repo)
      ..registerSingleton<ServerUserRepository>(nutzer)
      ..registerSingleton<SessionRepository>(sitzung)
      ..registerSingleton<AuthRepository>(_Auth())
      ..registerSingleton<PlexRepository>(_Plex())
      ..registerSingleton<MediaServerClientFactory>(_Factory())
      ..registerSingleton<AuthenticationPreferences>(_Prefs())
      ..registerSingleton<AuthenticationStore>(store)
      ..registerSingleton<DeviceInfo>(const DeviceInfo(
        id: 'tv', name: 'TV', appName: 'aimflix', appVersion: '1',
      ));
  });
  tearDown(() async {
    ThemeRegistry.setActiveById(ThemeRegistry.moonfinId);
    ThemeRegistry.removeStoreTheme('aimflix');
    PlatformDetection.setInterfaceLayout(InterfaceLayout.automatic);
    await GetIt.instance.reset();
  });

  Future<void> zeigen(WidgetTester tester, Widget seite, {ThemeData? theme}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1920, 1080);
    addTearDown(tester.view.reset);
    final router = GoRouter(initialLocation: '/test', routes: [
      GoRoute(path: '/test', builder: (_, _) => seite),
      GoRoute(path: Destinations.startup, builder: (_, _) => const Text('Startfluss')),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router, locale: const Locale('de'),
      theme: theme,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    ));
    await tester.pumpAndSettle();
  }

  for (final theme in ['aimflix', ThemeRegistry.moonfinId]) {
    testWidgets('Profilauswahl mit $theme zeigt ein Logo und führt mit Zurück zum Beenden', (tester) async {
      ThemeRegistry.setActiveById(theme);
      final prefs = _UserPrefs();
      when(() => prefs.get(UserPreferences.confirmExit)).thenReturn(true);
      GetIt.instance.registerSingleton<UserPreferences>(prefs);
      when(() => repo.getServer('fest')).thenReturn(server);
      when(() => nutzer.getStoredServerUsers('fest')).thenReturn([]);
      when(() => nutzer.getPublicServerUsers(server)).thenAnswer((_) async => [
        const PublicUser(id: 'a', name: 'Anna', serverId: 'fest', hasPassword: true),
      ]);
      await zeigen(tester, const ServerScreen(serverId: 'fest'));
      expect(find.text('Anna'), findsWidgets);
      expect(find.image(const AssetImage('assets/images/logo_and_text.png')), findsOneWidget);
      final l10n = AppLocalizations.of(tester.element(find.byType(ServerScreen)));
      expect(find.text(l10n.selectServer), findsNothing);
      await Navigator.of(tester.element(find.byType(ServerScreen))).maybePop();
      await tester.pumpAndSettle();
      expect(find.text(l10n.exitApp), findsOneWidget);
      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      expect(find.byType(ServerScreen), findsOneWidget);
    });

    testWidgets('Erneut verbinden mit $theme behält nach einem Fehlversuch Fokus', (tester) async {
      ThemeRegistry.setActiveById(theme);
      when(() => repo.additionState).thenAnswer((_) => const Stream.empty());
      when(() => repo.servers).thenReturn([server]);
      final versuch = Completer<Server?>();
      when(() => repo.addServer(any())).thenAnswer((_) => versuch.future);
      await zeigen(tester, const ServerSelectScreen());
      final label = find.text('Erneut verbinden');
      final l10n = AppLocalizations.of(tester.element(label));
      expect(find.text(l10n.savedServers), findsNothing);
      expect(find.text(l10n.discoveredServers), findsNothing);
      expect(find.text(l10n.addServer), findsNothing);
      expect(Focus.of(tester.element(label)).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      versuch.complete(null);
      await tester.pumpAndSettle();
      verify(() => repo.addServer(any())).called(1);
      expect(Focus.of(tester.element(label)).hasFocus, isTrue);
    });
  }

  testWidgets('Alle abmelden führt nach dem Löschen zum Startfluss', (tester) async {
    when(() => repo.servers).thenReturn([server]);
    when(() => repo.deleteServer('fest')).thenAnswer((_) async {});
    when(() => sitzung.activeSiloSiblingCount).thenReturn(0);
    when(() => sitzung.signOutSiloAccount()).thenAnswer((_) async {});
    when(() => store.getUsers('fest')).thenAnswer((_) => [
      for (final id in ['a', 'b'])
        PrivateUser(id: id, name: id, serverId: 'fest', accessToken: '',
            lastUsed: DateTime.utc(2026)),
    ]);
    await zeigen(tester, Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () => showUserMenu(context), child: const Text('Menü')),
    )));
    await tester.tap(find.text('Menü'));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.text('Menü')));
    await tester.tap(find.text(l10n.signOutAllUsers));
    await tester.pumpAndSettle();
    expect(find.text('Startfluss'), findsOneWidget);
    verify(() => repo.deleteServer('fest')).called(1);
  });

  testWidgets('Profilmenü nutzt den weißen aimflix-Fokus statt rotem Akzent', (tester) async {
    when(() => repo.servers).thenReturn([server]);
    when(() => sitzung.activeSiloSiblingCount).thenReturn(0);
    when(() => store.getUsers('fest')).thenAnswer((_) => [
      for (final id in ['a', 'b'])
        PrivateUser(id: id, name: id, serverId: 'fest', accessToken: '',
            lastUsed: DateTime.utc(2026)),
    ]);
    await zeigen(
      tester,
      Builder(builder: (context) => Scaffold(
        body: TextButton(onPressed: () => showUserMenu(context), child: const Text('Menü')),
      )),
      theme: AppTheme.buildTheme(aimflixThemeSpec),
    );
    await tester.tap(find.text('Menü'));
    await tester.pumpAndSettle();
    expect(tester.widget<ProfileAvatar>(find.byType(ProfileAvatar).first).ringColor,
        aimflixThemeSpec.borders.focusBorder.color);
    final l10n = AppLocalizations.of(tester.element(find.text('Menü')));
    for (final label in [l10n.signOut, l10n.signOutAllUsers]) {
      Focus.of(tester.element(find.text(label))).requestFocus();
      await tester.pumpAndSettle();
      final deko = tester.widget<AnimatedContainer>(
        find.ancestor(of: find.text(label), matching: find.byType(AnimatedContainer)).first,
      ).decoration as BoxDecoration;
      expect(deko.border, aimflixFokusrahmen.border, reason: label);
      expect(deko.borderRadius, aimflixFokusrahmen.borderRadius, reason: label);
      expect(deko.boxShadow, isNull, reason: label);
    }
  });
}
