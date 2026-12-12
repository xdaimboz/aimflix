import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/services/app_update_service.dart';
import '../l10n/app_localizations.dart';
import '../ui/navigation/app_router.dart' show appRouter;
import '../ui/widgets/overlay_sheet.dart' show OverlaySheetController;
import 'aimflix_installer.dart';
import 'aimflix_neu.dart';
import 'aimflix_theme.dart';

class AimflixUpdateWaechter extends StatefulWidget {
  const AimflixUpdateWaechter({super.key, this.router, this.checkForUpdate, this.ladeNeu = aimflixNeuLaden});

  final GoRouter? router;
  final Future<DesktopUpdateInfo?> Function()? checkForUpdate;
  final Future<Map<String, List<String>>> Function() ladeNeu;

  @override
  State<AimflixUpdateWaechter> createState() => _WaechterState();
}

class _WaechterState extends State<AimflixUpdateWaechter> {
  late final _router = widget.router ?? appRouter;
  Future<void> Function(BuildContext)? _anzeigen;
  Route<dynamic>? _verdecktDurch;
  bool _beobachtet = false;

  @override
  void initState() {
    super.initState();
    if (widget.checkForUpdate == null && !GetIt.instance.isRegistered<AppUpdateService>()) return;
    unawaited(AimflixInstaller().aufraeumen());
    _beobachtet = true;
    _router.routerDelegate.addListener(_nachFramePruefen);
    unawaited(_pruefen());
  }

  Future<void> _pruefen() async {
    try {
      final pruefen =
          widget.checkForUpdate ??
          GetIt.instance<AppUpdateService>().checkForUpdateIfDue;
      final angebot = await pruefen();
      if (!mounted) return;
      if (angebot != null) {
        _anzeigen = (context) => zeigeAimflixUpdateDialog(context, angebot);
      } else if (aimflixThemeAktiv) {
        final info = await PackageInfo.fromPlatform();
        final prefs = await SharedPreferences.getInstance();
        final punkte = await aimflixNeuFaellig(prefs: prefs, info: info, neu: await widget.ladeNeu());
        if (punkte != null) {
          _anzeigen = (context) => zeigeAimflixNeuDialog(context, prefs, info.version, punkte);
        }
      }
    } catch (_) {
      // Ein Fehler bei der automatischen Prüfung darf den Start nicht unterbrechen.
      return;
    }
    if (mounted) _nachFramePruefen();
  }

  void _nachFramePruefen() {
    if (_anzeigen == null) return;
    void pruefen(Duration _) {
      if (!mounted) return;
      final anzeigen = _anzeigen;
      final delegate = _router.routerDelegate;
      final matches = delegate.currentConfiguration;
      final nav = delegate.navigatorKey.currentState;
      if (anzeigen == null ||
          nav == null ||
          matches.isEmpty ||
          matches.last.matchedLocation != '/home') {
        return;
      }
      if (OverlaySheetController.hasOpenSheet) {
        // Beim nächsten Frame (spätestens beim Schließen des Sheets) erneut prüfen.
        WidgetsBinding.instance.addPostFrameCallback(pruefen);
        return;
      }

      // Auch ein über /home geöffnetes Einstellungspanel hat eine eigene Route.
      Route<dynamic>? oben;
      nav.popUntil((route) {
        oben = route;
        return true;
      });
      final route = oben;
      if (route == null) return;
      final seite = route.settings;
      if (seite is! Page || seite.key != matches.last.pageKey) {
        if (_verdecktDurch != route) {
          _verdecktDurch = route;
          route.popped.then((_) {
            if (mounted) _nachFramePruefen();
          });
        }
        return;
      }
      _anzeigen = null;
      unawaited(anzeigen(nav.context));
    }
    WidgetsBinding.instance.addPostFrameCallback(pruefen);
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    if (_beobachtet) _router.routerDelegate.removeListener(_nachFramePruefen);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Future<void> pruefeAimflixUpdateManuell(BuildContext context) async {
  final result = await GetIt.instance<AppUpdateService>()
      .checkForUpdateNowDetailed();
  if (!context.mounted) return;
  final update = result.update;
  if (update != null) return zeigeAimflixUpdateDialog(context, update);
  final l10n = AppLocalizations.of(context);
  final text = switch (result.status) {
    DesktopUpdateCheckStatus.upToDate => l10n.youAreUpToDate,
    DesktopUpdateCheckStatus.managedByStore ||
    DesktopUpdateCheckStatus.unsupportedPlatform =>
      l10n.updateChecksNotSupported,
    _ => l10n.couldNotCheckForUpdates,
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

Future<void> zeigeAimflixUpdateDialog(
  BuildContext context,
  DesktopUpdateInfo info, {
  AimflixInstaller? installer,
}) {
  final dialog = _UpdateDialog(info: info, installer: installer ?? AimflixInstaller());
  return showDialog<void>(context: context, barrierDismissible: false, builder: (_) => dialog);
}

Future<void> zeigeAimflixNeuDialog(
  BuildContext context, SharedPreferences prefs, String version, List<String> punkte,
) async {
  if (!aimflixThemeAktiv) return;
  await showDialog<void>(
    context: context, barrierDismissible: false,
    builder: (_) => _NeuDialog(version: version, punkte: punkte),
  );
  try {
    await aimflixNeuGesehen(prefs, version);
  } catch (_) {
    // Falls der Merker nicht gespeichert werden kann, bleibt der Hinweis fällig.
  }
}

class _NeuDialog extends StatefulWidget {
  const _NeuDialog({required this.version, required this.punkte});
  final String version;
  final List<String> punkte;

  @override
  State<_NeuDialog> createState() => _NeuDialogState();
}

class _NeuDialogState extends State<_NeuDialog> {
  final _los = FocusNode();

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_halten);
    WidgetsBinding.instance.addPostFrameCallback((_) => _halten());
  }

  void _halten() {
    if (!mounted || _los.hasFocus || ModalRoute.isCurrentOf(context) != true) return;
    _los.requestFocus();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_halten);
    _los.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {SingleActivator(LogicalKeyboardKey.select): ActivateIntent()},
    child: AlertDialog(
      backgroundColor: aimflixThemeSpec.colors.background,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: aimflixThemeSpec.borders.cardRadius),
      title: Text('Neu in aimflix ${widget.version.replaceFirst(RegExp(r'\.0$'), '')}',
        style: TextStyle(color: aimflixThemeSpec.colors.onSurface)),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final punkt in widget.punkte)
            Padding(padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('•  $punkt', style: TextStyle(color: aimflixNebenText))),
        ],
      ),
      actions: [
        FilledButton(autofocus: true, focusNode: _los,
          style: _stil(aimflixThemeSpec.colors.accent),
          onPressed: () => Navigator.pop(context), child: const Text("Los geht's")),
      ],
    ),
  );
}

ButtonStyle _stil(Color farbe) =>
    FilledButton.styleFrom(
      backgroundColor: farbe,
      foregroundColor: aimflixThemeSpec.colors.onButtonNormal,
      overlayColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: aimflixThemeSpec.borders.cardRadius),
    ).copyWith(
      side: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.focused)
            ? aimflixThemeSpec.borders.focusBorder
            : BorderSide(
                color: Colors.transparent,
                width: aimflixThemeSpec.borders.focusBorder.width,
              ),
      ),
    );

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.info, required this.installer});
  final DesktopUpdateInfo info;
  final AimflixInstaller installer;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  String _text =
      'Jetzt aktualisieren? Deine Anmeldung und Einstellungen bleiben erhalten. aimflix schließt sich dabei, öffne es danach einfach wieder.';
  bool _laedt = false;
  bool _versucht = false;
  bool _wartetAufAndroid = false;
  bool _abbruchGewuenscht = false;
  double? _fortschritt;
  final _jetzt = FocusNode(debugLabel: 'aimflix_update_jetzt');
  final _spaeter = FocusNode(debugLabel: 'aimflix_update_spaeter');
  final _abbrechen = FocusNode(debugLabel: 'aimflix_update_abbrechen');

  @override
  void initState() {
    super.initState();
    // Die Startseite holt den Fokus auch nach dem Öffnen noch ins Banner oder
    // in eine Reihe (spät geladene Inhalte); solange der Dialog oben liegt,
    // holt er ihn sofort zurück.
    FocusManager.instance.addListener(_halten);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fokussieren();
    });
  }

  // Erst „Später“ erledigt die Version. Nach einem Fehlversuch wird sie wieder angeboten.
  void _vertagen() {
    if (_versucht || !GetIt.instance.isRegistered<AppUpdateService>()) return;
    unawaited(GetIt.instance<AppUpdateService>().angebotVertagt(widget.info.version)
        .catchError((Object e) {
      debugPrint('aimflix-update: Versionshinweis nicht gespeichert ($e)');
    }));
  }

  void _fokussieren() {
    if (mounted && !_laedt && !_jetzt.hasFocus && !_spaeter.hasFocus) _jetzt.requestFocus();
  }

  void _halten() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    final fokus = FocusManager.instance.primaryFocus;
    if (route == null || !route.isCurrent || fokus == null) return;
    final scope = FocusScope.of(context);
    if (fokus == scope || fokus.ancestors.contains(scope)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Nicht am Kontext des Knopfs erkennen: Der bleibt auch nach dem Ausbauen gesetzt.
      if (_laedt && !_wartetAufAndroid) {
        _abbrechen.requestFocus();
      } else {
        _fokussieren();
      }
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_halten);
    _jetzt.dispose();
    _spaeter.dispose();
    _abbrechen.dispose();
    super.dispose();
  }

  Future<void> _aktualisieren() async {
    if (_laedt) return;
    setState(() {
      _laedt = true;
      _versucht = true;
      _fortschritt = null;
      _text = 'Lade Update …';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _laedt && !_wartetAufAndroid) _abbrechen.requestFocus();
    });
    final ergebnis = await widget.installer.aktualisieren(
      widget.info,
      fortschritt: (wert) {
        if (mounted) setState(() => _fortschritt = wert);
      },
      installationBeginnt: () {
        if (!mounted) return;
        setState(() {
          _wartetAufAndroid = true;
          _text = 'Warte auf Android …';
        });
      },
    );
    if (!mounted) return;
    if (_abbruchGewuenscht || ergebnis == AimflixInstallErgebnis.gestartet) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _laedt = false;
      _wartetAufAndroid = false;
      _text = switch (ergebnis) {
        AimflixInstallErgebnis.berechtigungFehlt => 'Erlaube aimflix „Unbekannte Apps installieren“ und versuch es erneut.',
        AimflixInstallErgebnis.installationFehler => 'Android hat das Update nicht installiert.',
        AimflixInstallErgebnis.abgebrochen => 'Update abgebrochen.',
        AimflixInstallErgebnis.unklar => 'Keine Rückmeldung von Android. Startet das Update nicht, bitte noch einmal versuchen.',
        _ => 'Download fehlgeschlagen – versuch es später noch einmal.',
      };
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_laedt) _jetzt.requestFocus();
    });
  }

  // Am TV fängt Moonfins Fokusverwaltung Links/Rechts ab; im Dialog deshalb ausdrücklich.
  KeyEventResult _pfeil(FocusNode _, KeyEvent event) {
    if (_laedt || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _spaeter.requestFocus();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _jetzt.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_laedt,
    onPopInvokedWithResult: (geschlossen, _) {
      if (geschlossen) _vertagen();
    },
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _pfeil,
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        },
        child: AlertDialog(
          backgroundColor: aimflixThemeSpec.colors.background,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: aimflixThemeSpec.borders.cardRadius),
          title: Text(
            'aimflix ${widget.info.version.replaceFirst(RegExp('^[vV]'), '')} ist da',
            style: TextStyle(color: aimflixThemeSpec.colors.onSurface),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _text,
                style: TextStyle(color: aimflixThemeSpec.colors.onSurface),
              ),
              if (_laedt && !_wartetAufAndroid) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _fortschritt, color: aimflixThemeSpec.colors.accent),
              ],
            ],
          ),
          actions: [
            if (_laedt && !_wartetAufAndroid)
              FilledButton(
                focusNode: _abbrechen,
                style: _stil(aimflixThemeSpec.colors.buttonNormal),
                onPressed: () {
                  if (_wartetAufAndroid || _abbruchGewuenscht) return;
                  _abbruchGewuenscht = true;
                  widget.installer.abbrechen();
                },
                child: const Text('Abbrechen'),
              ),
            if (!_laedt) ...[
              FilledButton(
                autofocus: true,
                focusNode: _jetzt,
                style: _stil(aimflixThemeSpec.colors.accent),
                onPressed: _aktualisieren,
                child: const Text('Jetzt aktualisieren'),
              ),
              FilledButton(
                focusNode: _spaeter,
                style: _stil(aimflixThemeSpec.colors.buttonNormal),
                onPressed: () => Navigator.pop(context),
                child: const Text('Später'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
