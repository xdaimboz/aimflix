import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../data/services/app_update_service.dart';
import '../l10n/app_localizations.dart';
import '../ui/navigation/app_router.dart' show appRouter;
import 'aimflix_installer.dart';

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

  @override
  void initState() {
    super.initState();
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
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
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _router.routerDelegate.removeListener(_nachFramePruefen);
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
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) =>
      _UpdateDialog(info: info, installer: installer ?? AimflixInstaller()),
);

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.info, required this.installer});
  final DesktopUpdateInfo info;
  final AimflixInstaller installer;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  static const _rot = Color(0xFFE50914);
  String _text =
      'Jetzt aktualisieren? Deine Anmeldung und Einstellungen bleiben erhalten. aimflix schließt sich dabei, öffne es danach einfach wieder.';
  bool _laedt = false;
  double? _fortschritt;
  final _jetzt = FocusNode(debugLabel: 'aimflix_update_jetzt');
  final _spaeter = FocusNode(debugLabel: 'aimflix_update_spaeter');

  @override
  void initState() {
    super.initState();
    // Auf der Startseite holt Moonfins Fokusverwaltung den Fokus nach dem
    // Öffnen zurück ins Banner; deshalb nach dem Aufbau und kurz danach erneut.
    WidgetsBinding.instance.addPostFrameCallback((_) => _fokussieren());
    Future<void>.delayed(const Duration(milliseconds: 400), _fokussieren);
  }

  void _fokussieren() {
    if (mounted && !_laedt && !_jetzt.hasFocus) _jetzt.requestFocus();
  }

  @override
  void dispose() {
    _jetzt.dispose();
    _spaeter.dispose();
    super.dispose();
  }

  Future<void> _aktualisieren() async {
    if (_laedt) return;
    setState(() {
      _laedt = true;
      _fortschritt = null;
    });
    final ergebnis = await widget.installer.aktualisieren(
      widget.info,
      fortschritt: (wert) {
        if (mounted) setState(() => _fortschritt = wert);
      },
    );
    if (!mounted) return;
    switch (ergebnis) {
      case AimflixInstallErgebnis.gestartet:
      case AimflixInstallErgebnis.abgebrochen:
        Navigator.pop(context);
      case AimflixInstallErgebnis.berechtigungFehlt:
        setState(() {
          _laedt = false;
          _text = 'Bitte erlaube aimflix in den Einstellungen ‚Unbekannte Apps installieren‘ und drücke dann erneut auf Jetzt aktualisieren.';
        });
      case AimflixInstallErgebnis.downloadFehler:
        setState(() {
          _laedt = false;
          _text = 'Update fehlgeschlagen. Bitte später erneut versuchen.';
        });
    }
  }

  ButtonStyle _stil(Color farbe) =>
      FilledButton.styleFrom(
        backgroundColor: farbe,
        foregroundColor: Colors.white,
        overlayColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ).copyWith(
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.focused)
                ? Colors.white
                : Colors.transparent,
            width: 2,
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
          backgroundColor: const Color(0xFF141414),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          title: Text(
            'aimflix ${widget.info.version.replaceFirst(RegExp('^[vV]'), '')} ist da',
            style: const TextStyle(color: Colors.white),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _laedt ? 'Lade Update …' : _text,
                style: const TextStyle(color: Colors.white),
              ),
              if (_laedt) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: _fortschritt, color: _rot),
              ],
            ],
          ),
          actions: _laedt
              ? null
              : [
                  FilledButton(
                    autofocus: true,
                    focusNode: _jetzt,
                    style: _stil(_rot),
                    onPressed: _aktualisieren,
                    child: const Text('Jetzt aktualisieren'),
                  ),
                  FilledButton(
                    focusNode: _spaeter,
                    style: _stil(const Color(0xFF303030)),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Später'),
                  ),
                ],
        ),
      ),
    ),
  );
}
