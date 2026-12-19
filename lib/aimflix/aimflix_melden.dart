import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:device_info_plus/device_info_plus.dart' show DeviceInfoPlugin;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:server_core/server_core.dart' show DisplayPreferences, MediaServerClient;
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/repositories/user_repository.dart';
import '../data/offline/connectivity_aware_media_server_client.dart';
import '../ui/widgets/overlay_sheet.dart' show showFocusRestoringDialog;
import '../util/focus/dpad_keys.dart';
import '../util/platform_detection.dart';
import 'aimflix_config.dart' show kAimflixClientName;
import 'aimflix_melden_regeln.dart';
import 'aimflix_melden_wiedergabe.dart';
import 'aimflix_theme.dart';

const aimflixMeldenTitel = 'Problem melden';
const _id = 'aimflix-melden';
const _app = 'aimflix';
const _merker = 'aimflix_melden_zeitstempel';

Future<void> zeigeAimflixMeldenDialog(
  BuildContext context, {
  Map<String, String>? titel,
}) async {
  if (!aimflixThemeAktiv) return;
  final seite = GoRouter.maybeOf(context)?.state.uri.path ?? '';
  await showFocusRestoringDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MeldenDialog(titel: titel, seite: seite),
  );
}

// Moonfin liest nur Strings. Erst im Jellyfin-JSON sind null-Löschmarken zulässig.
class _MeldePrefs extends DisplayPreferences {
  _MeldePrefs(DisplayPreferences frisch, this._werte) : super(
    id: frisch.id,
    sortBy: frisch.sortBy,
    sortOrder: frisch.sortOrder,
    viewType: frisch.viewType,
    customPrefs: {for (final e in _werte.entries) if (e.value != null) e.key: e.value!},
  );

  final Map<String, String?> _werte;

  @override
  Map<String, dynamic> toJson() => super.toJson()..['CustomPrefs'] = _werte;
}

Future<String?> _androidAgent() async {
  if (!PlatformDetection.isAndroid) return null;
  final info = await DeviceInfoPlugin().androidInfo;
  return 'Android ${info.version.release}; ${info.manufacturer} ${info.model}';
}

Future<String?> Function() _ermittleAgent = _androidAgent;
Future<String?>? _agentCache;

@visibleForTesting
void setzeAimflixMeldenAgentFuerTest(Future<String?> Function()? ermitteln) {
  _ermittleAgent = ermitteln ?? _androidAgent;
  _agentCache = null;
}

Future<String?> _agent() async {
  try {
    return await _ermittleAgent().timeout(const Duration(seconds: 2));
  } catch (_) {
    // Auch beim nächsten Versand soll ein hängendes Plugin keine Wartezeit verursachen.
    return null;
  }
}

class _MeldenDialog extends StatefulWidget {
  const _MeldenDialog({required this.titel, required this.seite});

  final Map<String, String>? titel;
  final String seite;

  @override
  State<_MeldenDialog> createState() => _MeldenDialogState();
}

class _MeldenDialogState extends State<_MeldenDialog> {
  late final _client = GetIt.instance<MediaServerClient>();
  late final _nutzer = GetIt.instance<UserRepository>().currentUser;
  // Die Offline-Implementierung quittiert Schreibvorgänge, ohne sie zu speichern.
  late final _api = switch (_client) {
    ConnectivityAwareMediaServerClient(:final onlineClient) => onlineClient.displayPreferencesApi,
    final client => client.displayPreferencesApi,
  };
  Future<List<Map<String, dynamic>>>? _meldungen;

  final _titel = TextEditingController();
  final _text = TextEditingController();
  final _titelFeld = GlobalKey<CustomTVTextFieldState>();
  final _textFeld = GlobalKey<CustomTVTextFieldState>();
  final _scroll = ScrollController();
  static const _titelIndex = 6, _textIndex = 7, _sendenIndex = 8, _listeIndex = 9;
  final _fokus = List.generate(_listeIndex + 1, (_) => FocusNode());
  int _letzterFokus = 0;
  int _letzteKategorie = 4;
  double _listenAnfang = 0;
  String? _kategorie;
  String? _hinweis;
  bool _sendet = false;

  @override
  void initState() {
    super.initState();
    _titel.text = kuerzen(ohneTokens(widget.titel?['name']), maxMeldeTitel);
    _titel.addListener(() => _begrenzen(_titel, maxMeldeTitel));
    _text.addListener(() => _begrenzen(_text, maxMeldeText));
    FocusManager.instance.addListener(_halten);
    WidgetsBinding.instance.addPostFrameCallback((_) => _halten());
  }

  void _begrenzen(TextEditingController feld, int max) {
    if (feld.text.length <= max) return;
    final text = kuerzen(feld.text, max);
    feld.value = TextEditingValue(
      text: text, selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_halten);
    for (final node in _fokus) {
      node.dispose();
    }
    _scroll.dispose();
    _titel.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<DisplayPreferences> _lesen() async {
    final nutzer = _nutzer;
    bool aktiv() {
      final aktuell = GetIt.instance<UserRepository>().currentUser;
      return nutzer != null && aktuell != null &&
          aktuell.id == nutzer.id && aktuell.serverId == nutzer.serverId &&
          _client.userId == nutzer.id && identical(GetIt.instance<MediaServerClient>(), _client);
    }

    if (!aktiv()) throw StateError('Kein aktives Profil');
    final frisch = await _api.getDisplayPreferences(_id, client: _app);
    if (!aktiv()) throw StateError('Profil gewechselt');
    return frisch;
  }

  Future<List<Map<String, dynamic>>> _laden() async {
    final prefs = await _lesen();
    final liste = meldungenAusPrefs(prefs.customPrefs).where((m) {
      final konto = m['konto'];
      return konto is! Map || konto['id'] == null || konto['id'] == '' || konto['id'] == _nutzer!.id;
    }).toList();
    liste.sort((a, b) {
      final zeit = zeitMsAus(b).compareTo(zeitMsAus(a));
      return zeit != 0 ? zeit : (b['schluessel'] as String).compareTo(a['schluessel'] as String);
    });
    return liste.take(10).toList();
  }

  Future<void> _senden() async {
    if (_sendet) return;
    if (_kategorie == null) {
      setState(() => _hinweis = 'Bitte wähle zuerst aus, was los ist.');
      return;
    }
    final groesse = MediaQuery.sizeOf(context);
    final name = _titel.text.trim();
    final text = _text.text;
    final kategorie = _kategorie;
    // Beim Sperren des Knopfs würde Flutter sonst ins vorige Eingabefeld springen.
    _listenAnfang = _scroll.offset;
    _fokus[_listeIndex].requestFocus();
    setState(() {
      _sendet = true;
      _hinweis = null;
    });
    var ergebnis = 'Konnte nicht gesendet werden – bitte später noch einmal.';
    try {
      final lokal = await SharedPreferences.getInstance();
      final zeiten = (lokal.getStringList(_merker) ?? const <String>[])
          .map(int.tryParse).whereType<int>().toList();
      if (!darfSenden(zeiten, DateTime.now())) {
        ergebnis = 'Bitte warte etwas, bevor du noch etwas meldest.';
        return;
      }

      final geraet = _client.deviceInfo;
      final agent = await (_agentCache ??= _agent()) ?? geraet.name;
      final frisch = await _lesen();
      if (!mounted) return;
      final nutzer = _nutzer!;
      final jetzt = DateTime.now();
      if (aufraeumen(frisch.customPrefs, jetzt).gesperrt) {
        ergebnis = 'Du hast schon viele offene Meldungen – xdaimboz meldet sich.';
        return;
      }
      final neu = neueMeldung({
        'kategorie': kategorie,
        'text': text,
        // Wie im Web: Id und Typ nur, solange der vorbelegte Titel unverändert ist.
        'titel': name.isEmpty ? null
            : widget.titel != null && name == kuerzen(ohneTokens(widget.titel!['name']), maxMeldeTitel).trim()
            ? {...widget.titel!, 'name': name}
            : {'id': '', 'name': name, 'typ': ''},
        'seite': widget.seite,
        'geraet': {
          'id': geraet.id, 'name': geraet.name,
          'app': '$kAimflixClientName ${geraet.appVersion}',
        },
        'version': geraet.appVersion,
        'design': 'app',
        'klasse': 'android-tv',
        'agent': agent,
        'fenster': {'breite': groesse.width.round(), 'hoehe': groesse.height.round()},
        'konto': {'id': nutzer.id, 'name': nutzer.name},
        ...aimflixMeldeWiedergabe.fuerMeldung(_client, jetzt),
      }, jetzt);
      // Für die Obergrenze zählt auch die neue Meldung, für die Sperre nur der Bestand.
      final plan = aufraeumen({...frisch.customPrefs, neu.schluessel: neu.wert}, jetzt);
      final werte = zusammenfuehren(frisch.customPrefs, neu, plan.entfernen);
      await _api.saveDisplayPreferences(_id, _MeldePrefs(frisch, werte), client: _app);
      ergebnis = 'Danke, xdaimboz schaut es sich an.';
      if (mounted) {
        _text.clear();
        _meldungen = null;
      }
      final ms = jetzt.millisecondsSinceEpoch;
      await lokal.setStringList(_merker, [
        for (final t in zeiten) if (ms - t < spamZeitraum.inMilliseconds) '$t',
        '$ms',
      ]);
    } catch (_) {
      // Nach einem erfolgreichen POST darf ein lokaler Speicherfehler keinen zweiten Versand auslösen.
    } finally {
      if (mounted) {
        setState(() {
          _sendet = false;
          _hinweis = ergebnis;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ModalRoute.isCurrentOf(context) == true) _wechsel(_sendenIndex);
        });
      }
    }
  }

  void _halten() {
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    final aktiv = _fokus.indexWhere((node) => node.hasFocus);
    if (aktiv >= 0) {
      _letzterFokus = aktiv;
      return;
    }
    // Die Seite unter dem Dialog kann den Fokus nachträglich zurückholen.
    final ziel = _fokus[_letzterFokus];
    (ziel.canRequestFocus ? ziel : _fokus[_listeIndex]).requestFocus();
  }

  void _wechsel(int index) {
    final node = _fokus[index];
    if (!node.canRequestFocus || node.context == null) return;
    node.requestFocus();
    Scrollable.ensureVisible(node.context!, alignment: index == _listeIndex ? 0 : 0.45);
    if (index == _listeIndex) _listenAnfang = _scroll.offset;
  }

  KeyEventResult _steuern(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (!event.isActionable || !key.isDirectional) return KeyEventResult.ignored;
    final i = _fokus.indexWhere((node) => node.hasPrimaryFocus);
    if (i < 0) return KeyEventResult.ignored;
    if (i < _titelIndex) {
      if (key.isLeftKey && i.isOdd) _wechsel(i - 1);
      if (key.isRightKey && i.isEven) _wechsel(i + 1);
      if (key.isUpKey && i >= 2) _wechsel(i - 2);
      if (key.isDownKey) {
        _letzteKategorie = i;
        _wechsel(i < _titelIndex - 2 ? i + 2 : _titelIndex);
      }
    } else if (i == _listeIndex && (key.isUpKey || key.isDownKey)) {
      final pos = _scroll.position;
      if (key.isUpKey && pos.pixels <= _listenAnfang) {
        _wechsel(_sendet ? _textIndex : _sendenIndex);
      } else {
        final schritt = pos.viewportDimension * (key.isUpKey ? -0.65 : 0.65);
        final anfang = _listenAnfang.clamp(0.0, pos.maxScrollExtent);
        _scroll.jumpTo((pos.pixels + schritt).clamp(anfang, pos.maxScrollExtent).toDouble());
      }
    } else if (key.isUpKey) {
      _wechsel(i == _titelIndex ? _letzteKategorie : i - 1);
    } else if (key.isDownKey) {
      _wechsel(i == _textIndex && _sendet ? _listeIndex : i + 1);
    }
    return KeyEventResult.handled;
  }

  Widget _knopf(int index, String label, Color farbe, VoidCallback? aktion) {
    return FilledButton(
      autofocus: index == 0,
      focusNode: _fokus[index],
      onPressed: aktion,
      style: FilledButton.styleFrom(
        backgroundColor: farbe,
        disabledBackgroundColor: aimflixThemeSpec.colors.buttonDisabled,
        foregroundColor: Colors.white,
        disabledForegroundColor: aimflixNebenText,
        overlayColor: Colors.transparent,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: aimflixThemeSpec.borders.cardRadius),
      ).copyWith(
        side: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.focused)
            ? aimflixThemeSpec.borders.focusBorder : BorderSide.none),
      ),
      child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
    );
  }

  Widget _kategorieKnopf(int i) {
    final eintrag = meldeKategorien.entries.elementAt(i);
    final gewaehlt = _kategorie == eintrag.key;
    return Expanded(child: Semantics(
      selected: gewaehlt,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: aimflixThemeSpec.borders.cardRadius,
          border: Border.all(
            color: gewaehlt ? aimflixThemeSpec.colors.accent : Colors.transparent, width: 2,
          ),
        ),
        child: _knopf(i, eintrag.value,
          gewaehlt ? const Color(0x40E50914) : aimflixThemeSpec.colors.buttonNormal,
          () => setState(() {
            _kategorie = eintrag.key;
            _hinweis = null;
          }),
        ),
      ),
    ));
  }

  Widget _feld(int i, String label, TextEditingController wert, GlobalKey<CustomTVTextFieldState> feld) {
    final fokus = _fokus[i];
    return Focus(
      focusNode: fokus,
      onKeyEvent: (node, event) {
        if (!node.hasPrimaryFocus || !isActivateKey(event)) return KeyEventResult.ignored;
        feld.currentState?.openKeyboard();
        return KeyEventResult.handled;
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label),
        const SizedBox(height: 4),
        ListenableBuilder(
          listenable: fokus,
          builder: (_, _) => CustomTVTextField(
            key: feld,
            controller: wert,
            isFocused: fokus.hasFocus,
            keyboardStyle: KeyboardStyle.native,
            popParentOnKeyboardClose: false,
            maxLines: i == _textIndex ? 16 : 1,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            fillColor: aimflixThemeSpec.colors.inputBackground,
            borderColor: aimflixThemeSpec.colors.inputBorder,
            focusedBorderColor: Colors.white,
            focusedBorderWidth: 3,
            borderRadius: 8,
            onFieldSubmitted: (_) => _wechsel(i + 1),
          ),
        ),
      ]),
    );
  }

  Widget _eintrag(Map<String, dynamic> m) {
    final erledigt = m['status'] == 'erledigt';
    final zeit = DateTime.tryParse(m['zeit']?.toString() ?? '');
    final titel = m['titel'];
    final name = titel is Map ? titel['name']?.toString() ?? '' : '';
    final zeile = [
      if (zeit != null) DateFormat('dd.MM.yyyy HH:mm').format(zeit.toLocal()),
      meldeKategorien[m['kategorie']] ?? meldeKategorien['sonstiges']!,
      if (name.isNotEmpty) name,
    ].join(' · ');
    final text = m['text']?.toString() ?? '';
    final antwort = m['antwort']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: aimflixThemeSpec.colors.surfaceVariant,
        borderRadius: aimflixThemeSpec.borders.cardRadius,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(zeile, style: const TextStyle(fontWeight: FontWeight.w600))),
          const SizedBox(width: 12),
          Container(
            width: 8, height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: erledigt ? const Color(0xFF4CAF50) : aimflixThemeSpec.colors.accent,
            ),
          ),
          const SizedBox(width: 6),
          Text(erledigt ? 'erledigt' : 'offen'),
        ]),
        if (text.isNotEmpty) ...[const SizedBox(height: 6), Text(text)],
        if (antwort.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Antwort: $antwort', style: TextStyle(color: aimflixNebenText)),
        ],
      ]),
    );
  }

  Widget _liste() {
    final fokus = _fokus[_listeIndex];
    return Focus(
      focusNode: fokus,
      child: ListenableBuilder(
        listenable: fokus,
        builder: (_, child) => Container(
          padding: const EdgeInsets.all(10),
          foregroundDecoration: fokus.hasFocus ? aimflixFokusrahmen : null,
          child: child,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Deine Meldungen', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _meldungen ??= _laden(),
            builder: (_, snapshot) {
              if (snapshot.hasError) return const Text('Meldungen konnten nicht geladen werden.');
              final liste = snapshot.data;
              if (liste == null) return const Text('Lade …');
              if (liste.isEmpty) return const Text('Noch keine Meldungen.');
              return Column(children: liste.map(_eintrag).toList());
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {SingleActivator(LogicalKeyboardKey.select): ActivateIntent()},
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _steuern,
      child: Dialog(
        backgroundColor: aimflixThemeSpec.colors.background,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: aimflixThemeSpec.borders.cardRadius),
        child: SizedBox(
          width: 740,
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.all(24),
            child: DefaultTextStyle(
              style: const TextStyle(fontSize: 16, color: Colors.white),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Semantics(
                  header: true,
                  child: const Text(aimflixMeldenTitel, style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 16),
                for (var i = 0; i < meldeKategorien.length; i += 2) ...[
                  Row(children: [_kategorieKnopf(i), const SizedBox(width: 8), _kategorieKnopf(i + 1)]),
                  const SizedBox(height: 6),
                ],
                const SizedBox(height: 10),
                _feld(_titelIndex, 'Titel (optional)', _titel, _titelFeld),
                const SizedBox(height: 12),
                _feld(_textIndex, 'Beschreibung (optional, höchstens 500 Zeichen)', _text, _textFeld),
                const SizedBox(height: 6),
                Text('Am Fernseher kannst du das Feld einfach leer lassen.',
                    style: TextStyle(color: aimflixNebenText)),
                const SizedBox(height: 14),
                Text('Mitgeschickt werden: Gerät, aimflix-Version, die Seite und die letzten '
                    'Fehlermeldungen. Das sehen nur xdaimboz und sein Assistent Jarvis.',
                    style: TextStyle(color: aimflixNebenText)),
                const SizedBox(height: 16),
                _knopf(_sendenIndex, _sendet ? 'Sende …' : 'Senden',
                    aimflixThemeSpec.colors.accent, _sendet ? null : _senden),
                if (_hinweis != null) ...[
                  const SizedBox(height: 8),
                  Semantics(liveRegion: true, child: Text(_hinweis!, textAlign: TextAlign.center)),
                ],
                const SizedBox(height: 14),
                _liste(),
              ]),
            ),
          ),
        ),
      ),
    ),
  );
}
