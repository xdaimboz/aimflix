import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, ScrollCacheExtent;
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../data/models/aggregated_item.dart';
import '../data/services/media_server_client_factory.dart';
import '../data/viewmodels/item_detail_view_model.dart';
import '../l10n/app_localizations.dart';
import '../ui/navigation/destinations.dart';
import '../ui/widgets/navigation_layout.dart';
import '../ui/widgets/offline_aware_image.dart';
import '../ui/widgets/top_toolbar.dart';
import '../util/artwork_request_size.dart';
import '../util/focus/dpad_keys.dart';
import 'aimflix_reihen.dart';
import 'aimflix_theme.dart';

final _grund = aimflixThemeSpec.colors.background;
final _klar = aimflixThemeSpec.colors.background.withValues(alpha: 0);

int _nachErscheinung(AggregatedItem a, AggregatedItem b) {
  DateTime? datum(AggregatedItem titel) => titel.premiereDate ??
      (titel.productionYear == null ? null : DateTime(titel.productionYear!));
  final links = datum(a);
  final rechts = datum(b);
  if (links == null && rechts != null) return 1;
  if (links != null && rechts == null) return -1;
  final vergleich = links != null && rechts != null ? links.compareTo(rechts) : 0;
  return vergleich == 0 ? a.name.toLowerCase().compareTo(b.name.toLowerCase()) : vergleich;
}

class AimflixSammlungSeite extends StatefulWidget {
  const AimflixSammlungSeite({super.key, required this.viewModel, this.initialFocusNode});
  final ItemDetailViewModel viewModel;
  final FocusNode? initialFocusNode;

  @override
  State<AimflixSammlungSeite> createState() => _AimflixSammlungSeiteState();
}

class _AimflixSammlungSeiteState extends State<AimflixSammlungSeite> {
  final _providerIds = <String, Map<String, dynamic>>{};
  List<AggregatedItem>? _quelle;
  AggregatedItem? _box;
  Future<List<AggregatedItem>> _sortierung = Future.value(const []);
  final _bildFokus = ValueNotifier<AggregatedItem?>(null);
  Timer? _bildTimer;
  String? _startId;
  String? _fokusId;
  bool _warLeer = false;

  // Das Detailmodell lädt Rasterseiten ohne das optionale Feld ProviderIds.
  // Nur Timelines brauchen die fehlenden IDs, gesammelt je neuer Seite.
  Future<List<AggregatedItem>> _mitProviderIds(List<AggregatedItem> titel) async {
    final fehlend = {
      for (final i in titel)
        if (i.rawData['ProviderIds'] == null && !_providerIds.containsKey(i.id)) i.id,
    }.toList();
    // Nach einem Netzfehler bleiben auch die ausstehenden IDs bis zum Wiederöffnen vorgemerkt.
    for (final id in fehlend) {
      _providerIds[id] = const {};
    }
    const blockgroesse = 50;
    for (var start = 0; mounted && start < fehlend.length; start += blockgroesse) {
      final block = fehlend.sublist(start, math.min(start + blockgroesse, fehlend.length));
      try {
        final client = GetIt.instance<MediaServerClientFactory>()
            .clientForServerOrActive(titel.first.serverId);
        final antwort = await client.itemsApi.getItems(
          ids: block, fields: 'ProviderIds', enableUserData: false,
        );
        final daten = antwort['Items'] as List? ?? const [];
        for (final raw in daten.whereType<Map<String, dynamic>>()) {
          final ids = raw['ProviderIds'];
          if (ids is Map<String, dynamic>) _providerIds[raw['Id'].toString()] = ids;
        }
      } catch (_) {
        break;
      }
    }
    return [
      for (final i in titel)
        if (i.rawData['ProviderIds'] == null && _providerIds.containsKey(i.id))
          AggregatedItem(id: i.id, serverId: i.serverId, rawData: {
            ...i.rawData, 'ProviderIds': _providerIds[i.id],
          })
        else i,
    ];
  }

  Future<List<AggregatedItem>> _ordne(AggregatedItem box, List<AggregatedItem> titel) async {
    final AimflixReihenKonfig konfig;
    try {
      konfig = await AimflixReihenKonfig.ausSpeicher();
    } catch (_) {
      return titel.toList()..sort(_nachErscheinung);
    }
    final regel = konfig.sammlungen.where((s) => s['name'] == box.name).firstOrNull;
    if (regel == null) return titel.toList()..sort(_nachErscheinung);
    if (regel['sort'] == 'timeline' && mounted) {
      titel = await _mitProviderIds(titel);
    }
    return aimflixOrdne(titel, regel, konfig.timelines, aimflixFolgeAus(box.rawData));
  }

  @override
  void dispose() {
    _bildTimer?.cancel();
    _bildFokus.dispose();
    super.dispose();
  }

  String? _bildUrl(AggregatedItem? titel, double breite) {
    if (titel == null || titel.backdropImageTags.isEmpty) return null;
    return widget.viewModel.imageApi.getBackdropImageUrl(titel.id,
      maxWidth: artworkRequestWidth(breite, MediaQuery.devicePixelRatioOf(context), ArtworkShape.landscape),
      index: 0, tag: titel.backdropImageTags.first);
  }

  void _beiFokus(AggregatedItem titel, BuildContext karte, bool letzteZeile) {
    final start = _fokusId == null && titel.id == _startId;
    _fokusId = titel.id;
    _bildTimer?.cancel();
    if (!start) {
      final fokus = FocusManager.instance.primaryFocus;
      _bildTimer = Timer(const Duration(milliseconds: 250), () {
        if (mounted && karte.mounted && fokus?.hasPrimaryFocus == true) _bildFokus.value = titel;
      });
    }
    if (letzteZeile) unawaited(widget.viewModel.loadMoreCollectionItems());
    final objekt = karte.findRenderObject();
    if (objekt is! RenderBox || !objekt.attached || !objekt.hasSize) return;
    final viewport = RenderAbstractViewport.of(objekt);
    final position = Scrollable.of(karte).position;
    // Oberhalb der 48-dp-Ausblendzone halten, damit der obere Fokusrahmen sichtbar bleibt.
    const ausblendPuffer = 52.0;
    final oben = (viewport.getOffsetToReveal(objekt, 0).offset - ausblendPuffer)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    final unten = viewport.getOffsetToReveal(objekt, 1).offset
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    final ziel = position.pixels > oben
        ? oben
        : (position.pixels < unten ? unten : null);
    if (ziel != null) {
      unawaited(position.animateTo(
        ziel,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.viewModel.item;
    if (!aimflixThemeAktiv || box == null) return const SizedBox.shrink();
    final titel = widget.viewModel.collectionItems;
    if (!identical(titel, _quelle) || !identical(box, _box)) {
      _quelle = titel;
      _box = box;
      _sortierung = _sortierung.then((_) => _ordne(box, titel));
    }
    return ColoredBox(color: _grund, child: FutureBuilder<List<AggregatedItem>>(
      future: _sortierung,
      builder: (context, snapshot) => LayoutBuilder(
        builder: (context, platz) => _inhalt(box, snapshot, platz),
      ),
    ));
  }

  Widget _inhalt(AggregatedItem box, AsyncSnapshot<List<AggregatedItem>> snapshot, BoxConstraints platz) {
    final l10n = AppLocalizations.of(context);
    final titel = snapshot.data ?? const <AggregatedItem>[];
    final laedt = !snapshot.hasData || (titel.isEmpty &&
        (!widget.viewModel.actionsSettled || snapshot.connectionState != ConnectionState.done));
    final leer = !laedt && titel.isEmpty;
    if (leer && !_warLeer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _warLeer && ModalRoute.isCurrentOf(context) != false) {
          NavigationLayout.focusNavbar();
        }
      });
    }
    _warLeer = leer;
    final filme = titel.where((i) => i.type == 'Movie').toList();
    final serien = titel.where((i) => i.type == 'Series').toList();
    final andere = titel.where((i) => i.type != 'Movie' && i.type != 'Series').toList();
    final gruppen = [
      if (filme.isNotEmpty) (l10n.movies, filme),
      if (serien.isNotEmpty) (l10n.series, serien),
      if (andere.isNotEmpty) (l10n.other, andere),
    ];
    if (gruppen.isNotEmpty) _startId ??= gruppen.first.$2.first.id;
    final startBild = box.backdropImageTags.isNotEmpty ? box :
        gruppen.expand((g) => g.$2).where((i) => i.backdropImageTags.isNotEmpty).firstOrNull;
    final s = math.min(platz.maxWidth / 1920, platz.maxHeight / 1080);
    final rand = 64 * s;
    final abstand = 20 * s;
    final breite = platz.maxWidth - 2 * rand;
    final spalten = math.max(1, ((breite + abstand) / (math.max(100.0, 200 * s) + abstand)).floor());
    final plakatBreite = (breite - (spalten - 1) * abstand) / spalten;
    final schrift = math.max(12.0, 22 * s);
    final textHoehe = MediaQuery.textScalerOf(context).scale(schrift) * 2.8 + 8 * s;
    final zeilenHoehe = plakatBreite * 1.5 + textHoehe;
    final leiste = TopToolbar.baseHeightFor(context);
    final bildHoehe = platz.maxHeight * .7;
    final leistenUnterkante = leiste + MediaQuery.paddingOf(context).top;
    final teilstand = (box.childCount ?? 0) > titel.length;
    final anzahl = laedt ? null : [
      if (filme.isNotEmpty || (gruppen.isEmpty && !teilstand)) '${filme.length} ${filme.length == 1 ? 'Film' : 'Filme'}',
      if (serien.isNotEmpty) '${serien.length} ${serien.length == 1 ? 'Serie' : 'Serien'}',
      if (andere.isNotEmpty && filme.isEmpty && serien.isEmpty) '${andere.length} Titel',
      if (teilstand) '${box.childCount} Titel insgesamt',
    ].join(' · ');
    return Stack(fit: StackFit.expand, children: [
      // Das Bild läuft bis ganz oben unter die durchsichtige Leiste.
      // Ganze Pixel, sonst scheint an der Unterkante eine Bildzeile durch.
      Positioned(top: 0, left: 0, right: 0, height: (bildHoehe + leistenUnterkante).roundToDouble(),
        child: ValueListenableBuilder<AggregatedItem?>(
          valueListenable: _bildFokus,
          builder: (_, fokus, _) => _hintergrund(_bildUrl(fokus ?? startBild, platz.maxWidth)),
        ),
      ),
      // Plakate laufen unter der Leiste weich aus, das Bild dahinter bleibt stehen.
      Padding(padding: EdgeInsets.only(top: leiste), child: aimflixObenAusblenden(bis: 0, child: CustomScrollView(
        scrollCacheExtent: ScrollCacheExtent.pixels(zeilenHoehe + 120 * s),
        slivers: [
          SliverToBoxAdapter(child: SizedBox(
            height: math.max(0.0, platz.maxHeight * .60 - leiste),
            child: Padding(padding: EdgeInsets.fromLTRB(rand, 0, rand, 24 * s),
              child: Align(alignment: Alignment.bottomLeft,
                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.bottomLeft,
                  child: SizedBox(width: breite * .64,
                    child: _kopf(box, anzahl, s, platz.maxWidth * .4, bildHoehe * .25),
                  ),
                ),
              ),
            ),
          )),
          if (laedt || leer)
            SliverToBoxAdapter(child: Center(child: leer
                ? Text('Diese Sammlung ist leer.', style: TextStyle(color: aimflixNebenText))
                : const CircularProgressIndicator())),
          for (final gruppe in gruppen) ...[
            SliverToBoxAdapter(child: Padding(
              padding: EdgeInsets.fromLTRB(rand, 20 * s, rand, 14 * s),
              child: Row(children: [
                SizedBox(width: 4, height: 30 * s, child: ColoredBox(color: aimflixThemeSpec.colors.accent)),
                SizedBox(width: 12 * s),
                Text(gruppe.$1, style: TextStyle(color: aimflixThemeSpec.colors.onBackground,
                    fontSize: 32 * s, fontWeight: FontWeight.bold)),
              ]),
            )),
            SliverPadding(padding: EdgeInsets.symmetric(horizontal: rand), sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: spalten, mainAxisExtent: zeilenHoehe,
                crossAxisSpacing: abstand, mainAxisSpacing: abstand,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final i = gruppe.$2[index];
                  final letzteZeile = gruppe == gruppen.last &&
                      index ~/ spalten == (gruppe.$2.length - 1) ~/ spalten;
                  return _Plakat(
                    key: ValueKey(i.id), titel: i, schrift: schrift,
                    url: i.primaryImageTag == null ? null :
                        widget.viewModel.imageApi.getPrimaryImageUrl(i.id,
                          maxWidth: artworkRequestWidth(plakatBreite, MediaQuery.devicePixelRatioOf(context), ArtworkShape.poster),
                          tag: i.primaryImageTag),
                    start: i.id == _startId, startFokus: widget.initialFocusNode,
                    ersteZeile: gruppe == gruppen.first && index < spalten,
                    beiFokus: (karte) => _beiFokus(i, karte, letzteZeile),
                  );
                },
                childCount: gruppe.$2.length,
                findChildIndexCallback: (key) {
                  final index = gruppe.$2.indexWhere((i) => ValueKey(i.id) == key);
                  return index < 0 ? null : index;
                },
              ),
            )),
          ],
          SliverToBoxAdapter(child: SizedBox(height: 32 * s)),
        ],
      ))),
    ]);
  }

  Widget _kopf(AggregatedItem box, String? anzahl, double s, double logoBreite, double logoHoehe) {
    final name = Text(box.name, maxLines: 2, overflow: TextOverflow.ellipsis,
      style: TextStyle(color: aimflixThemeSpec.colors.onBackground, fontSize: 72 * s, fontWeight: FontWeight.bold));
    final logo = box.logoImageTag;
    final beschreibung = box.overview?.trim();
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (logo == null || logo.isEmpty) name else ConstrainedBox(
        constraints: BoxConstraints(maxWidth: logoBreite, maxHeight: logoHoehe),
        child: OfflineAwareImage(
          imageUrl: widget.viewModel.imageApi.getLogoImageUrl(box.id, maxWidth: 768, tag: logo),
          fit: BoxFit.contain, alignment: Alignment.centerLeft, errorWidget: (_, _, _) => name,
        ),
      ),
      if (anzahl != null) ...[
        SizedBox(height: 12 * s),
        Text(anzahl, style: TextStyle(color: aimflixNebenText, fontSize: 26 * s)),
      ],
      if (beschreibung != null && beschreibung.isNotEmpty) ...[
        SizedBox(height: 8 * s),
        Text(beschreibung, maxLines: 3, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: aimflixThemeSpec.colors.onBackground, fontSize: 26 * s)),
      ],
    ]);
  }

  Widget _hintergrund(String? url) => Stack(fit: StackFit.expand, children: [
    AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      layoutBuilder: (aktuell, vorher) => Stack(fit: StackFit.expand, children: [
        ...vorher, ?aktuell,
      ]),
      child: url == null ? const SizedBox.shrink() : OfflineAwareImage(
        key: ValueKey(url), imageUrl: url, fit: BoxFit.cover, alignment: Alignment.topCenter,
        priority: ImageFetchPriority.high, errorWidget: (_, _, _) => const SizedBox.shrink(),
      ),
    ),
    DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
      begin: Alignment.centerLeft, end: Alignment.centerRight,
      colors: [_grund, _klar], stops: const [0, .6],
    ))),
    DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
      begin: Alignment.bottomCenter, end: Alignment.topCenter,
      // Unten ein schmaler voller Streifen, damit die Bildkante nicht durchscheint.
      colors: [_grund, _klar], stops: const [.02, .55],
    ))),
  ]);
}

class _Plakat extends StatelessWidget {
  const _Plakat({super.key, required this.titel, required this.schrift, required this.url,
    required this.start, required this.startFokus, required this.ersteZeile, required this.beiFokus});
  final AggregatedItem titel;
  final String? url;
  final double schrift;
  final bool start;
  final FocusNode? startFokus;
  final bool ersteZeile;
  final ValueChanged<BuildContext> beiFokus;

  @override
  Widget build(BuildContext context) {
    void oeffnen() => context.push(Destinations.item(titel.id));
    return Focus(
      focusNode: start ? startFokus : null, autofocus: start,
      onFocusChange: (aktiv) {
        if (aktiv) beiFokus(context);
      },
      onKeyEvent: (_, event) {
        if (isActivateKey(event)) {
          oeffnen();
          return KeyEventResult.handled;
        }
        if (ersteZeile && event.isActionable && event.logicalKey.isUpKey &&
            NavigationLayout.focusNavbar()) {
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Builder(builder: (context) {
        final aktiv = Focus.of(context).hasPrimaryFocus;
        final radius = aimflixThemeSpec.borders.cardRadius;
        final ersatz = Center(
          child: Padding(
            padding: EdgeInsets.all(schrift * .6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.movie_outlined, color: aimflixNebenText, size: schrift * 1.4),
                SizedBox(height: schrift * .4),
                Flexible(
                  child: Text(
                    titel.name,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: aimflixThemeSpec.colors.onSurface,
                      fontSize: schrift,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        return Semantics(button: true, child: GestureDetector(
          onTap: oeffnen, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AspectRatio(aspectRatio: 2 / 3, child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: aktiv ? aimflixFokusrahmen : const BoxDecoration(),
              child: ClipRRect(borderRadius: radius, child: ColoredBox(color: aimflixThemeSpec.colors.surfaceVariant,
                child: url == null ? ersatz : OfflineAwareImage(
                  imageUrl: url!, fit: BoxFit.cover,
                  placeholder: (_, _) => ersatz,
                  errorWidget: (_, _, _) => ersatz,
                ),
              )),
            )),
            SizedBox(height: schrift * .25),
            Text(titel.name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: aimflixThemeSpec.colors.onBackground, fontSize: schrift, height: 1.2)),
            if (titel.productionYear != null)
              Text('${titel.productionYear}', maxLines: 1,
                style: TextStyle(color: aimflixNebenText, fontSize: schrift * .86, height: 1.2)),
          ]),
        ));
      }),
    );
  }
}
