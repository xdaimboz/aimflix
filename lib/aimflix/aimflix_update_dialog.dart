import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../data/services/app_update_service.dart';
import '../l10n/app_localizations.dart';
import '../ui/navigation/app_router.dart' show appRouter;
import '../ui/widgets/overlay_sheet.dart' show OverlaySheetController;
import 'aimflix_installer.dart';
import 'aimflix_theme.dart';

class AimflixUpdateWaechter extends StatefulWidget {
  const AimflixUpdateWaechter({super.key, this.router, this.checkForUpdate});

  final GoRouter? router;
  final Future<DesktopUpdateInfo?> Function()? checkForUpdate;

  @override
  State<AimflixUpdateWaechter> createState() => _WaechterState();
}

class _WaechterState extends State<AimflixUpdateWaechter> {
  late final _router = widget.router ?? appRouter;
  DesktopUpdateInfo? _angebot;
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
      _angebot = await pruefen();
    } catch (_) {
      // Ein Fehler bei der automatischen Prüfung darf den Start nicht unterbrechen.
      return;
    }
    if (mounted) _nachFramePruefen();
  }

  void _nachFramePruefen() {
    if (_angebot == null) return;
    void pruefen(Duration _) {
      if (!mounted) return;
      final angebot = _angebot;
      final delegate = _router.routerDelegate;
      final matches = delegate.currentConfiguration;
      final nav = delegate.navigatorKey.currentState;
      if (angebot == null ||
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
      _angebot = null;
      unawaited(zeigeAimflixUpdateDialog(nav.context, angebot));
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
      if (GetIt.instance.isRegistered<AppUpdateService>()) {
        unawaited(GetIt.instance<AppUpdateService>().angebotAngezeigt(widget.info.version)
            .catchError((Object e) {
          debugPrint('aimflix-update: Versionshinweis nicht gespeichert ($e)');
        }));
      }
    });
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
      if (_abbrechen.context != null) {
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
        _ => 'Download fehlgeschlagen – versuch es später noch einmal.',
      };
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_laedt) _jetzt.requestFocus();
    });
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
