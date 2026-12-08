part of '../ui/screens/settings/settings_side_panel.dart';

class _AimflixExtras extends StatelessWidget {
  const _AimflixExtras();

  BuildContext? _panelKontext(BuildContext context) {
    BuildContext? panel;
    context.visitAncestorElements((element) {
      if (element.widget is SettingsPanel) {
        panel = element;
        return false;
      }
      return true;
    });
    return panel;
  }

  // Das schwebende Panel vor dem Wechsel schließen. Von der eigenständigen
  // Einstellungsroute aus führt Zurück wie gewohnt wieder zu den Einstellungen.
  void _schliessePanel(BuildContext context) {
    if (_panelKontext(context) == null) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = GetIt.instance<UserPreferences>();
    final sync = GetIt.instance<PluginSyncService>();
    return ListenableBuilder(
      listenable: Listenable.merge([prefs, sync]),
      builder: (context, _) {
        final showCalendar =
            !prefs.get(UserPreferences.kidsModeEnabled) &&
            prefs.get(UserPreferences.showCalendarButton) &&
            sync.calendarAvailable;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionHeader('Extras'),
            adaptiveListSection(
              children: [
                if (showCalendar)
                  _TvSettingsListTile(
                    leading: const Icon(Icons.calendar_month_rounded),
                    title: const Text('Kalender'),
                    onTap: () {
                      _schliessePanel(context);
                      context.navigateTopLevel(Destinations.calendar);
                    },
                  ),
                _TvSettingsListTile(
                  leading: const Icon(Icons.category_outlined),
                  title: const Text('Genres'),
                  onTap: () {
                    _schliessePanel(context);
                    context.navigateTopLevel(Destinations.allGenres);
                  },
                ),
                _TvSettingsListTile(
                  leading: const Icon(Icons.shuffle_rounded),
                  title: const Text('Zufall'),
                  onTap: () {
                    final panel = _panelKontext(context);
                    if (panel == null) {
                      unawaited(showShuffleOverlay(context));
                      return;
                    }
                    final route = ModalRoute.of(panel);
                    if (route != null && !route.isActive) return;
                    final navigator = Navigator.of(context, rootNavigator: true);
                    if (navigator.canPop()) navigator.pop();
                    final geschlossen = route?.completed ?? Future<void>.value();
                    unawaited(geschlossen.whenComplete(() async {
                      if (!navigator.mounted) return;
                      await showShuffleOverlay(navigator.context);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!navigator.mounted) return;
                        final fokus = FocusManager.instance.primaryFocus;
                        if (fokus == null || fokus is FocusScopeNode || fokus.context == null) {
                          NavigationLayout.focusNavbar();
                        }
                      });
                    }));
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
