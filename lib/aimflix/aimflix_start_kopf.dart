import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:server_core/server_core.dart';

import '../data/models/aggregated_item.dart';
import '../data/repositories/item_mutation_repository.dart';
import '../data/services/user_data_sync.dart';
import '../ui/navigation/app_router.dart' show PlayerRouteObserver;
import '../ui/navigation/destinations.dart';
import '../ui/widgets/offline_aware_image.dart';
import '../ui/widgets/top_toolbar.dart';
import '../util/artwork_request_size.dart';
import '../util/focus/dpad_keys.dart';
import 'aimflix_featured.dart';
import 'aimflix_reihen_lader.dart';
import 'aimflix_theme.dart';

const _hintergrund = Color(0xFF141414);
const _durchsichtig = Color(0x00141414);
const _knopffarbe = Color(0x33FFFFFF);

enum _Aktion { abspielen, infos, favorit, gesehen }

class AimflixStartKopf extends StatefulWidget {
  final AimflixBanner? banner;
  final List<AimflixKachel> kacheln;
  final FocusNode? abspielenFokus;
  final VoidCallback? onHoch;
  final ValueListenable<bool>? oben;
  final ValueListenable<bool>? bildschirmschoner;

  const AimflixStartKopf({
    super.key,
    required this.banner,
    required this.kacheln,
    this.abspielenFokus,
    this.onHoch,
    this.oben,
    this.bildschirmschoner,
  });

  @override
  State<AimflixStartKopf> createState() => _AimflixStartKopfState();
}

class _AimflixStartKopfState extends State<AimflixStartKopf>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final AnimationController _fortschritt;
  final _knoepfe = [for (final a in _Aktion.values) FocusNode(debugLabel: a.name)];
  final _kachelFokus = <FocusNode>[];
  final _markierungen = <(String, _Aktion), bool>{};
  int _aktuell = 0;
  bool _bannerFokussiert = false;
  Timer? _timer;
  GoRouter? _router;
  bool _routeOben = false;
  bool _homeSichtbar = false;
  int _wechselStand = 0;
  int? _manuellesZiel;
  double _bannerBreite = 0;

  List<AimflixBannerTitel> get _titel => widget.banner?.titel ?? const [];
  FocusNode _fokus(_Aktion a) => a == _Aktion.abspielen
      ? widget.abspielenFokus ?? _knoepfe[a.index]
      : _knoepfe[a.index];

  @override
  void initState() {
    super.initState();
    _fortschritt = AnimationController(vsync: this, animationBehavior: AnimationBehavior.preserve);
    _kachelnAnpassen();
    WidgetsBinding.instance.addObserver(this);
    widget.oben?.addListener(_sichtbarkeitPruefen);
    widget.bildschirmschoner?.addListener(_sichtbarkeitPruefen);
    PlayerRouteObserver.instance.isPlayerActive.addListener(_sichtbarkeitPruefen);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.of(context);
    if (_router != router) {
      _router?.routerDelegate.removeListener(_sichtbarkeitPruefen);
      _router = router;
      router.routerDelegate.addListener(_sichtbarkeitPruefen);
    }
    _routeOben = ModalRoute.isCurrentOf(context) ?? true;
    _sichtbarkeitPruefen();
  }

  void _sichtbarkeitPruefen() {
    final pfad = _router?.routerDelegate.currentConfiguration.uri.path;
    final lebenszyklus = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    final sichtbar = _routeOben && lebenszyklus == AppLifecycleState.resumed &&
        (widget.oben?.value ?? true) && !(widget.bildschirmschoner?.value ?? false) &&
        !PlayerRouteObserver.instance.isPlayerActive.value &&
        (pfad == Destinations.home || (pfad?.startsWith('${Destinations.home}/') ?? false));
    if (_homeSichtbar == sichtbar) return;
    _homeSichtbar = sichtbar;
    _timerStellen();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sichtbarkeitPruefen();

  @override
  void didUpdateWidget(AimflixStartKopf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.oben != oldWidget.oben || widget.bildschirmschoner != oldWidget.bildschirmschoner) {
      oldWidget.oben?.removeListener(_sichtbarkeitPruefen);
      oldWidget.bildschirmschoner?.removeListener(_sichtbarkeitPruefen);
      widget.oben?.addListener(_sichtbarkeitPruefen);
      widget.bildschirmschoner?.addListener(_sichtbarkeitPruefen);
      _sichtbarkeitPruefen();
    }
    _kachelnAnpassen();
    if (oldWidget.banner != widget.banner) {
      final vorher = oldWidget.banner?.titel;
      final id = vorher != null && _aktuell < vorher.length ? vorher[_aktuell].id : null;
      _aktuell = math.max(0, _titel.indexWhere((t) => t.id == id));
      _manuellesZiel = null;
      if (_titel.isEmpty) _bannerFokussiert = false;
      _timerStellen();
    }
  }

  void _kachelnAnpassen() {
    while (_kachelFokus.length < widget.kacheln.length) {
      _kachelFokus.add(FocusNode());
    }
    while (_kachelFokus.length > widget.kacheln.length) {
      _kachelFokus.removeLast().dispose();
    }
  }

  void _timerStellen() {
    _timer?.cancel();
    _fortschritt.reset();
    if (_manuellesZiel != null) return;
    _wechselStand++;
    final banner = widget.banner;
    if (!aimflixThemeAktiv || !_homeSichtbar || banner == null ||
        !banner.autoplay || _bannerFokussiert || _titel.length < 2) {
      return;
    }
    _fortschritt.duration = banner.intervall;
    _fortschritt.forward();
    _timer = Timer(banner.intervall, () => _wechsel(1, automatisch: true));
  }

  Future<void> _wechsel(int schritt, {bool automatisch = false}) async {
    if (!aimflixThemeAktiv || _titel.length < 2) return;
    _timer?.cancel();
    _fortschritt.stop();
    final stand = ++_wechselStand;
    final ziel = ((_manuellesZiel ?? _aktuell) + schritt) % _titel.length;
    if (!automatisch) _manuellesZiel = ziel;
    final bilder = _bildUrls(_titel[ziel], _bannerBreite);
    if (bilder.hintergrund case final url?) {
      final laden = [
        ArtworkDecode.precache(context, url, layoutWidth: _bannerBreite, priority: ImageFetchPriority.high),
        if (bilder.logo case final logo?)
          ArtworkDecode.precache(context, logo, layoutWidth: _bannerBreite * .4, priority: ImageFetchPriority.high),
      ];
      await Future.wait(laden).timeout(const Duration(milliseconds: 900), onTimeout: () => []);
    }
    if (!mounted || stand != _wechselStand || !aimflixThemeAktiv) return;
    _manuellesZiel = null;
    setState(() => _aktuell = ziel);
    _timerStellen();
  }

  KeyEventResult _bannerTaste(_Aktion a, LogicalKeyboardKey key) {
    final oben = a == _Aktion.favorit || a == _Aktion.gesehen;
    if (key.isLeftKey || key.isRightKey) {
      final schritt = key.isRightKey ? 1 : -1;
      final zeile = oben ? const [_Aktion.favorit, _Aktion.gesehen]
          : const [_Aktion.abspielen, _Aktion.infos];
      final ziel = zeile.indexOf(a) + schritt;
      if (ziel < 0 || ziel >= zeile.length) {
        _wechsel(schritt);
      } else {
        _fokus(zeile[ziel]).requestFocus();
      }
    } else if (key.isUpKey && !oben) {
      _fokus(_Aktion.favorit).requestFocus();
    } else if (key.isUpKey && widget.onHoch != null) {
      widget.onHoch!();
    } else if (key.isDownKey && oben) {
      _fokus(_Aktion.abspielen).requestFocus();
    } else if (key.isDownKey && _kachelFokus.isNotEmpty) {
      _kachelFokus.first.requestFocus();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _kachelTaste(int i, LogicalKeyboardKey key) {
    if (key.isUpKey && _titel.isNotEmpty) {
      _fokus(_Aktion.abspielen).requestFocus();
    } else if (key.isUpKey && widget.onHoch != null) {
      widget.onHoch!();
    } else if (key.isLeftKey || key.isRightKey) {
      final ziel = i + (key.isRightKey ? 1 : -1);
      if (ziel >= 0 && ziel < _kachelFokus.length) {
        _kachelFokus[ziel].requestFocus();
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  bool _markiert(AimflixBannerTitel t, _Aktion a) {
    final lokal = _markierungen[(t.id, a)];
    if (lokal != null) return lokal;
    if (a == _Aktion.favorit) return userDataSync.favoriteFor(t.id) ?? t.isFavorite;
    // UserDataSync ergänzt Played anhand der Item-ID, auch bei einer Teiländerung.
    return userDataSync.apply(AggregatedItem(
      id: t.id,
      serverId: '',
      rawData: {'UserData': {'Played': t.isPlayed}},
    )).isPlayed;
  }

  Future<void> _umschalten(AimflixBannerTitel t, _Aktion a) async {
    final key = (t.id, a);
    final ausstehend = _markierungen.containsKey(key);
    var bestaetigt = _markiert(t, a);
    setState(() => _markierungen[key] = !bestaetigt);
    if (ausstehend) return;
    try {
      final repo = GetIt.instance<ItemMutationRepository>();
      // Weitere Tastendrücke ändern die Anzeige sofort. Pro Markierung
      // schreibt immer nur ein Aufruf, bis der Server die letzte Wahl kennt.
      final sitzung = userDataSync.session;
      while (sitzung == userDataSync.session && _markierungen[key] != bestaetigt) {
        final ziel = _markierungen[key]!;
        if (a == _Aktion.favorit) {
          await repo.setFavorite(t.id, isFavorite: ziel);
        } else {
          await repo.setPlayed(t.id, isPlayed: ziel);
        }
        bestaetigt = ziel;
      }
    } catch (_) {
      // Nach einem Fehler zeigt der Kopf wieder den synchronisierten Stand.
    } finally {
      if (mounted) setState(() => _markierungen.remove(key));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.oben?.removeListener(_sichtbarkeitPruefen);
    widget.bildschirmschoner?.removeListener(_sichtbarkeitPruefen);
    _router?.routerDelegate.removeListener(_sichtbarkeitPruefen);
    PlayerRouteObserver.instance.isPlayerActive.removeListener(_sichtbarkeitPruefen);
    _timer?.cancel();
    _fortschritt.dispose();
    for (final node in [..._knoepfe, ..._kachelFokus]) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!aimflixThemeAktiv) return const SizedBox.shrink();
    final mitBanner = _titel.isNotEmpty;
    if (!mitBanner && widget.kacheln.isEmpty) {
      return SizedBox(height: TopToolbar.baseHeightFor(context));
    }
    final bildschirm = MediaQuery.sizeOf(context);
    final hoehe = bildschirm.height * .7;
    return LayoutBuilder(builder: (context, constraints) {
      final breite = constraints.maxWidth;
      final s = math.min(breite / 1920, bildschirm.height / 1080);
      return ColoredBox(
        color: _hintergrund,
        child: Stack(children: [
          if (mitBanner)
            SizedBox(height: hoehe, width: breite, child: _banner(breite, hoehe, s)),
          if (widget.kacheln.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(
                top: mitBanner ? hoehe - 28 * s : TopToolbar.baseHeightFor(context),
                left: 64 * s, right: 64 * s,
              ),
              child: _kachelReihe(s),
            ),
        ]),
      );
    });
  }

  ({String? hintergrund, String? logo}) _bildUrls(AimflixBannerTitel t, double breite) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    int stufe(double platz) => math.min(ArtworkDecode.maxSourceWidth,
        artworkRequestWidth(platz, dpr, ArtworkShape.landscape));
    final imageApi = GetIt.instance.isRegistered<MediaServerClient>()
        ? GetIt.instance<MediaServerClient>().imageApi
        : null;
    return (
      hintergrund: imageApi?.getBackdropImageUrl(t.id, maxWidth: stufe(breite)),
      logo: t.hasLogo ? imageApi?.getLogoImageUrl(t.id, maxWidth: stufe(breite * .4)) : null,
    );
  }

  Widget _banner(double breite, double hoehe, double s) {
    _bannerBreite = breite;
    final t = _titel[_aktuell];
    final (:hintergrund, :logo) = _bildUrls(t, breite);
    final titelSchrift = 76 * s;
    final textSkala = titelSchrift > 0
        ? math.max(1.0, MediaQuery.textScalerOf(context).scale(titelSchrift) / titelSchrift)
        : 1.0;
    final name = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: breite * .4 * textSkala),
        child: Text(
          t.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.white, fontSize: titelSchrift, fontWeight: FontWeight.bold),
        ),
      ),
    );
    final leistenHoehe = TopToolbar.baseHeightFor(context);
    final links = 64 * s;
    final inhaltsBreite = breite * .68 - links;
    return Focus(
      canRequestFocus: false,
      onFocusChange: (fokus) {
        _bannerFokussiert = fokus;
        _timerStellen();
      },
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Stack(fit: StackFit.expand, children: [
          _ueberblenden(StackFit.expand, Alignment.center, hintergrund == null
              ? SizedBox.shrink(key: ValueKey(t.id))
              : OfflineAwareImage(
                  key: ValueKey(t.id),
                  imageUrl: hintergrund,
                  useOldImageOnUrlChange: true,
                  fit: BoxFit.cover,
                  priority: ImageFetchPriority.high,
                  errorWidget: (_, _, _) => const SizedBox.shrink(),
                )),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.centerLeft, end: Alignment.centerRight,
            colors: [_hintergrund, _durchsichtig], stops: [0, .6],
          ))),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.bottomCenter, end: Alignment.topCenter,
            colors: [_hintergrund, _durchsichtig], stops: [0, .55],
          ))),
          Positioned(
            top: 0, left: 0, right: 0, height: leistenHoehe + MediaQuery.paddingOf(context).top,
            child: const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0xB3000000), Color(0x00000000)],
            ))),
          ),
          Positioned(
            left: links, width: inhaltsBreite, top: leistenHoehe, bottom: 64 * s,
            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.bottomLeft,
              child: SizedBox(width: inhaltsBreite, child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              _ueberblenden(StackFit.loose, Alignment.centerLeft, ConstrainedBox(
                key: ValueKey(t.id),
                constraints: BoxConstraints(maxWidth: breite * .4, maxHeight: hoehe * .25),
                child: logo == null
                    ? name
                    : OfflineAwareImage(
                        imageUrl: logo,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        priority: ImageFetchPriority.high,
                        errorWidget: (_, _, _) => name,
                      ),
              )),
              SizedBox(height: 12 * s),
              ListenableBuilder(
                listenable: userDataSync,
                builder: (_, _) => _angaben(t, s),
              ),
              _ueberblenden(StackFit.loose, Alignment.topLeft, t.tagline?.trim().isNotEmpty != true
                ? SizedBox.shrink(key: ValueKey(t.id))
                : Padding(
                  key: ValueKey(t.id),
                  padding: EdgeInsets.only(top: 8 * s),
                  child: Text(
                    t.tagline!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white, fontSize: 26 * s, fontStyle: FontStyle.italic,
                    ),
                  ),
                )),
              SizedBox(height: 18 * s),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _bannerKnopf(t, _Aktion.abspielen, s),
                  SizedBox(width: 14 * s),
                  _bannerKnopf(t, _Aktion.infos, s),
                ]),
              ),
            ]))),
          ),
          Positioned(
            top: leistenHoehe + 12 * s, right: 64 * s,
            left: breite * .55,
            child: _titelNavigation(s),
          ),
        ]),
      ),
    );
  }

  /// Weicher Titelwechsel: altes und neues Bild blenden ineinander. Nichts
  /// Fokussierbares hineinlegen, sonst gibt es Knöpfe kurz doppelt.
  Widget _ueberblenden(StackFit fit, Alignment ausrichtung, Widget kind) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 600),
        switchInCurve: Curves.easeInOut,
        switchOutCurve: Curves.easeInOut,
        layoutBuilder: (aktuell, vorige) => Stack(
          fit: fit,
          alignment: ausrichtung,
          children: [...vorige, ?aktuell],
        ),
        child: kind,
      );

  Widget _angaben(AimflixBannerTitel t, double s) {
    final text = [
      if (t.bewertung != null) '★ ${t.bewertung!.toStringAsFixed(1).replaceAll('.', ',')}',
      if (t.kritik != null) '${t.kritik!.round()} %',
      if (t.fsk?.trim().isNotEmpty == true) t.fsk!.trim(),
      if (t.jahr != null) '${t.jahr}',
      if ((t.minuten ?? 0) > 0) '${t.minuten} min',
    ].join(' · ');
    return Row(children: [
      if (text.isNotEmpty) ...[
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.white, fontSize: 24 * s),
          ),
        ),
        SizedBox(width: 16 * s),
      ],
      _bannerKnopf(t, _Aktion.favorit, s),
      SizedBox(width: 8 * s),
      _bannerKnopf(t, _Aktion.gesehen, s),
    ]);
  }

  Widget _bannerKnopf(AimflixBannerTitel t, _Aktion a, double s) {
    final abspielen = a == _Aktion.abspielen;
    final rund = a == _Aktion.favorit || a == _Aktion.gesehen;
    final aktiv = rund && _markiert(t, a);
    final label = switch (a) {
      _Aktion.abspielen => 'Abspielen',
      _Aktion.infos => 'Weitere Infos',
      _Aktion.favorit => 'Favorit',
      _Aktion.gesehen => 'Gesehen',
    };
    late final Widget inhalt;
    if (rund) {
      final favorit = a == _Aktion.favorit;
      final icon = favorit
          ? (aktiv ? Icons.favorite : Icons.favorite_border)
          : (aktiv ? Icons.check_circle : Icons.check_circle_outline);
      inhalt = SizedBox.square(
        dimension: 48 * s,
        child: Icon(
          icon,
          size: 28 * s,
          color: favorit && aktiv ? const Color(0xFFE50914) : Colors.white,
        ),
      );
    } else {
      inhalt = Padding(
        padding: EdgeInsets.symmetric(horizontal: 28 * s, vertical: 14 * s),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (abspielen) ...[
            Icon(Icons.play_arrow, size: 30 * s, color: Colors.black),
            SizedBox(width: 6 * s),
          ],
          Text(label, style: TextStyle(
            fontSize: 26 * s,
            fontWeight: FontWeight.bold,
            color: abspielen ? Colors.black : Colors.white,
          )),
        ]),
      );
    }
    final radius = BorderRadius.circular(rund ? 100 : 8);
    return FocusTraversalOrder(
      order: NumericFocusOrder(a.index.toDouble()),
      child: _KopfKnopf(
        fokus: _fokus(a),
        autofocus: abspielen,
        label: label,
        aktiv: rund ? aktiv : null,
        ringPlatz: 6,
        radius: radius,
        richtung: (key) => _bannerTaste(a, key),
        druck: () {
          if (rund) {
            _umschalten(t, a);
          } else {
            context.push(Destinations.item(t.id, autoPlay: abspielen));
          }
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: abspielen ? Colors.white : _knopffarbe,
            borderRadius: radius,
          ),
          child: inhalt,
        ),
      ),
    );
  }

  Widget _titelNavigation(double s) {
    Widget pfeil(int schritt) => Semantics(
      button: true, label: schritt < 0 ? 'Vorheriger Titel' : 'Nächster Titel',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: () => _wechsel(schritt),
        child: Padding(padding: EdgeInsets.all(8 * s), child: Icon(
          schritt < 0 ? Icons.chevron_left : Icons.chevron_right,
          color: Colors.white, size: 36 * s,
        )),
      ),
    );
    return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
      pfeil(-1),
      Flexible(child: Wrap(alignment: WrapAlignment.end, children: [
        for (var i = 0; i < _titel.length; i++)
          Semantics(
            label: 'Titel ${i + 1} von ${_titel.length}', selected: i == _aktuell,
            child: Container(
              width: (i == _aktuell ? 28 : 10) * s, height: 10 * s, margin: EdgeInsets.all(5 * s),
              decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(5 * s)),
              clipBehavior: Clip.antiAlias,
              child: i != _aktuell ? null : AnimatedBuilder(
                animation: _fortschritt,
                child: const ColoredBox(color: Colors.white),
                builder: (_, child) => FractionallySizedBox(
                  key: const Key('aimflix-banner-fuellung'),
                  alignment: Alignment.centerLeft,
                  widthFactor: _fortschritt.value,
                  child: child,
                ),
              ),
            ),
          ),
      ])),
      pfeil(1),
    ]);
  }

  Widget _kachelReihe(double s) => LayoutBuilder(builder: (context, constraints) {
    final luecke = 16 * s;
    final anzahl = math.max(6, widget.kacheln.length);
    final breite = (constraints.maxWidth - (anzahl - 1) * luecke) / anzahl;
    return Row(children: [
      for (var i = 0; i < widget.kacheln.length; i++) ...[
        if (i > 0) SizedBox(width: luecke),
        SizedBox(width: breite, height: breite * 9 / 16, child: _kachel(i, s)),
      ],
    ]);
  });

  Widget _kachel(int i, double s) {
    final k = widget.kacheln[i];
    final logo = k.logoUrl;
    final name = Text(
      k.marke,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 28 * s),
    );
    final radius = BorderRadius.circular(8);
    return _KopfKnopf(
      fokus: _kachelFokus[i],
      autofocus: _titel.isEmpty && i == 0,
      label: k.marke,
      radius: radius,
      richtung: (key) => _kachelTaste(i, key),
      druck: () => context.push(Destinations.item(k.sammlungId)),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight, colors: k.farben,
        )),
        child: Center(
          child: FractionallySizedBox(
            widthFactor: .7,
            child: logo == null || logo.isEmpty
                ? name
                : OfflineAwareImage(
                    imageUrl: logo,
                    fit: BoxFit.contain,
                    color: k.weiss ? Colors.white : null,
                    colorBlendMode: BlendMode.srcIn,
                    errorWidget: (_, _, _) => name,
                  ),
          ),
        ),
      ),
    );
  }
}

class _KopfKnopf extends StatelessWidget {
  final FocusNode fokus;
  final bool autofocus;
  final String label;
  final bool? aktiv;
  final double? ringPlatz;
  final BorderRadius radius;
  final KeyEventResult Function(LogicalKeyboardKey) richtung;
  final VoidCallback druck;
  final Widget child;

  const _KopfKnopf({
    required this.fokus,
    required this.autofocus,
    required this.label,
    this.aktiv,
    this.ringPlatz,
    required this.radius,
    required this.richtung,
    required this.druck,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: fokus, autofocus: autofocus,
      onKeyEvent: (_, event) {
        if (isActivateKey(event)) {
          druck();
          return KeyEventResult.handled;
        }
        return event.isActionable ? richtung(event.logicalKey) : KeyEventResult.ignored;
      },
      child: Builder(builder: (context) {
        final fokusAktiv = Focus.of(context).hasFocus;
        return Semantics(
          label: label, button: true, toggled: aktiv, onTap: druck, excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: druck,
            child: ringPlatz != null ? Padding(
              padding: EdgeInsets.all(ringPlatz!),
              child: Stack(clipBehavior: Clip.none, children: [
                child,
                if (fokusAktiv) ...[
                  _ring(3, const Color(0xFF141414)),
                  _ring(6, Colors.white),
                ],
              ]),
            ) : DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(borderRadius: radius,
                  border: fokusAktiv ? Border.all(color: Colors.white, width: 3) : null),
              child: child,
            ),
          ),
        );
      }),
    );
  }

  Widget _ring(double abstand, Color farbe) => Positioned(
    left: -abstand, top: -abstand, right: -abstand, bottom: -abstand,
    child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
      borderRadius: radius + BorderRadius.circular(abstand),
      border: Border.all(color: farbe, width: 3),
    ))),
  );
}
