part of '../settings_side_panel.dart';

// aimflix: Beide Themes mit der echten Über-Seite testen.
@visibleForTesting
Widget aboutSettingsScreenForTesting() => const _AboutCategoryScreen();

class _AboutCategoryScreen extends StatelessWidget {
  const _AboutCategoryScreen();

  @override
  Widget build(BuildContext context) {
    final appVersion = AppBeta.label(GetIt.instance<DeviceInfo>().appVersion);
    final l10n = AppLocalizations.of(context);
    // aimflix: Repository und Herkunft mit derselben TV- und QR-Bedienung öffnen.
    Widget aimflixLink(IconData icon, String titel, String untertitel, String url) =>
        _TvSettingsListTile(
          leading: Icon(icon),
          title: Text(titel),
          subtitle: Text(untertitel),
          onTap: () => showQrOrLaunch(context, url: url, title: titel),
        );
    return Scaffold(
      appBar: buildSettingsAppBar(context, Text(l10n.aboutTitle)),
      body: ListView(
        children: [
          const SizedBox(height: 24),
          Center(
            child: Image.asset('assets/images/logo_and_text.png', height: 72),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              l10n.versionValue(appVersion),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 16),
          const Divider(),
          _SectionHeader(l10n.settingsAppInfo),
          adaptiveListSection(
            children: [
              _TvSettingsListTile(
                autofocus: true,
                leading: const Icon(Icons.info_outline),
                title: Text(l10n.version),
                subtitle: Text(appVersion),
                trailing: const SizedBox.shrink(),
                onTap: () => AfterHoursTrigger.press(context),
              ),
              if (AppDistribution.supportsInAppUpdates)
                const _CheckForUpdatesTile(),
              // aimflix: Meldungen an die gemeinsame Ablage mit dem Web schicken.
              if (aimflixThemeAktiv)
                _TvSettingsListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: const Text(aimflixMeldenTitel),
                  onTap: () => zeigeAimflixMeldenDialog(context),
                ),
              // aimflix: Quellcode und Issue-Tracker gehören zum Fork.
              if (kAimflix) ...[
                aimflixLink(Icons.code, l10n.sourceCode, aimflixRepoUrl(), aimflixRepoUrl()),
                aimflixLink(Icons.bug_report, l10n.settingsReportAnIssue,
                    l10n.settingsReportAnIssueSubtitle, aimflixRepoUrl('/issues')),
              ] else ...[
              _TvSettingsListTile(
                leading: const Icon(Icons.code),
                title: Text(l10n.sourceCode),
                subtitle: Text(l10n.sourceCodeUrl),
                onTap: () => showQrOrLaunch(
                  context,
                  url: 'https://github.com/Moonfin-Client/Moonfin-Core',
                  title: l10n.sourceCode,
                ),
              ),
              _TvSettingsListTile(
                leading: const Icon(Icons.bug_report),
                title: Text(l10n.settingsReportAnIssue),
                subtitle: Text(l10n.settingsReportAnIssueSubtitle),
                onTap: () => showQrOrLaunch(
                  context,
                  url: 'https://github.com/Moonfin-Client/Moonfin-Core/issues',
                  title: l10n.settingsReportAnIssue,
                ),
              ),
              ], // aimflix: Ende der ursprünglichen Repository-Einträge.
              _TvSettingsListTile(
                leading: const Icon(Icons.troubleshoot),
                title: const Text(kAimflix ? 'Diagnose & Protokolle' : 'Diagnostics & Logging'), // aimflix: Deutsche Bezeichnung.
                subtitle: const Text(
                  kAimflix // aimflix: Deutsche Beschreibung.
                      ? 'Medien-, Anmelde- und Netzwerkprotokolle erfassen und als Bericht an den Server senden'
                      : 'Capture media, login and network logs and send them to the '
                  'server as a report',
                ),
                onTap: () => context.pushSettingsScreen(
                  const DiagnosticsSettingsScreen(),
                ),
              ),
              if (PlatformDetection.useDesktopUi)
                _TvSettingsListTile(
                  leading: const Icon(Icons.keyboard_outlined),
                  title: Text(l10n.keyboardShortcutsTitle),
                  subtitle: Text(l10n.keyboardShortcutsSubtitle),
                  onTap: () => context.pushSettingsScreen(
                    const _KeyboardShortcutsScreen(),
                  ),
                ),
              // aimflix: Die TV-Vorgaben ersetzen den Einrichtungsassistenten.
              if (!kAimflix)
                _TvSettingsListTile(
                  leading: const Icon(Icons.auto_awesome),
                  title: Text(l10n.runSetupAgain),
                  // Asking again on purpose says more than the stored answers do,
                  // so a deliberate re-run offers every question back.
                  onTap: () {
                    GetIt.instance<SetupWizardGate>().beginRerun();
                    context.navigateTopLevel(Destinations.setup);
                  },
                ),
              // aimflix: Herkunft ausweisen und Moonfins Discord ausblenden.
              if (kAimflix)
                aimflixLink(Icons.info_outline, 'Basiert auf Moonfin', 'Moonfin-Client/Moonfin-Core',
                    'https://github.com/Moonfin-Client/Moonfin-Core')
              else
              _TvSettingsListTile(
                leading: const Icon(Icons.forum),
                title: Text(l10n.settingsJoinDiscord),
                subtitle: Text(l10n.settingsJoinDiscordSubtitle),
                onTap: () => showQrOrLaunch(
                  context,
                  url: 'https://discord.gg/moonfin',
                  title: l10n.settingsJoinTheDiscord,
                ),
              ),
              _TvSettingsListTile(
                leading: const Icon(Icons.favorite),
                title: Text(l10n.settingsSupportMoonfin),
                subtitle: Text(l10n.settingsSupportMoonfinSubtitle),
                onTap: () => showSupportDialog(context),
              ),
            ],
          ),
          _SectionHeader(l10n.settingsLegal),
          adaptiveListSection(
            children: [
              _TvSettingsListTile(
                leading: const Icon(Icons.description),
                title: Text(l10n.settingsLicenses),
                subtitle: Text(l10n.settingsOpenSourceLicenseNotices),
                onTap: () => showQrOrLaunch(
                  context,
                  url:
                      kAimflix ? aimflixRepoUrl('/blob/main/LICENSE') : // aimflix: Lizenz des Forks
                      'https://github.com/Moonfin-Client/Moonfin-Core/blob/main/LICENSE',
                  title: l10n.settingsLicenses,
                ),
              ),
              if (!kAimflix) // aimflix: Moonfins Datenschutzhinweis ausblenden.
              _TvSettingsListTile(
                leading: const Icon(Icons.privacy_tip),
                title: Text(l10n.settingsPrivacyPolicy),
                subtitle: Text(l10n.settingsPrivacyPolicySubtitle),
                onTap: () => showQrOrLaunch(
                  context,
                  url: 'https://moonfin.io/privacy',
                  title: l10n.settingsPrivacyPolicy,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CheckForUpdatesTile extends StatefulWidget {
  const _CheckForUpdatesTile();

  @override
  State<_CheckForUpdatesTile> createState() => _CheckForUpdatesTileState();
}

class _CheckForUpdatesTileState extends State<_CheckForUpdatesTile> {
  bool _checking = false;

  Future<void> _check() async {
    setState(() => _checking = true);
    if (kAimflix) { // aimflix: Auch manuell gefundene APKs in der App installieren.
      await pruefeAimflixUpdateManuell(context);
    } else {
    await checkAndShowUpdateResult(context);
    } // aimflix: Ende der manuellen Update-Auswahl.
    if (!mounted) return;
    setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _TvSettingsListTile(
      leading: _checking
          ? const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.system_update_alt),
      title: Text(l10n.settingsCheckForUpdates),
      subtitle: Text(l10n.settingsCheckForUpdatesSubtitle),
      onTap: _checking ? null : _check,
    );
  }
}
