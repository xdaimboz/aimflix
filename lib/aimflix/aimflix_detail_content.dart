import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart' show MediaServerClient, UserItemData;

import '../auth/repositories/user_repository.dart';
import '../data/models/aggregated_item.dart';
import '../data/services/media_server_client_factory.dart';
import '../data/viewmodels/item_detail_view_model.dart';
import '../l10n/app_localizations.dart';
import '../preference/user_preferences.dart';
import '../ui/screens/detail/detail_buttons.dart';
import '../ui/screens/detail/item_detail_screen.dart';
import '../ui/widgets/focus/focusable_wrapper.dart';
import '../ui/widgets/navigation_layout.dart';
import '../ui/widgets/offline_aware_image.dart';
import '../ui/widgets/seerr/seerr_image_urls.dart';
import '../ui/widgets/top_toolbar.dart';
import '../util/artwork_request_size.dart';
import '../util/clock_format.dart';
import '../util/language_codes.dart';
import '../util/language_matching.dart';
import '../util/media_source_summary.dart';
import '../util/overview_text.dart';
import '../util/playback_time_label.dart';
import 'aimflix_abschied.dart';
import 'aimflix_detail_abschnitte.dart';
import 'aimflix_formate.dart';
import 'aimflix_melden.dart';
import 'aimflix_melden_regeln.dart' show titelAusItem;
import 'aimflix_theme.dart';

bool aimflixDetailFuer(String? type) => const {
  'Movie', 'Series', 'Season', 'Episode', 'Video', 'MusicVideo',
}.contains(type);

String _trackLanguage(AppLocalizations l10n, String? language) {
  final code = toIso3Language(normalizeLanguage(language));
  return switch (code) {
    'deu' => l10n.german,
    'eng' => l10n.english,
    'jpn' => l10n.japanese,
    'fra' => l10n.french,
    'spa' => l10n.spanish,
    'ita' => l10n.italian,
    'kor' => l10n.korean,
    'zho' => l10n.chinese,
    'rus' => l10n.russian,
    'por' => l10n.portuguese,
    'nld' => l10n.dutch,
    'pol' => l10n.polish,
    'tur' => 'Türkisch',
    'hin' => l10n.hindi,
    'ara' => l10n.arabic,
    'swe' => l10n.swedish,
    'nor' => l10n.norwegian,
    'dan' => l10n.danish,
    'fin' => l10n.finnish,
    'und' || '' => l10n.unknown,
    _ => supportedLanguageOptions[code] ?? kIso6392Languages[code] ??
        language ?? l10n.unknown,
  };
}

class AimflixDetailContent extends StatefulWidget {
  final ItemDetailViewModel viewModel;
  final UserPreferences prefs;
  final String? selectedMediaSourceId;
  final ValueChanged<String?> onSelectedMediaSourceChanged;
  final FocusNode? initialFocusNode;
  final bool autoPlay;
  final bool actionsExpanded;
  final ValueChanged<bool> onActionsExpandedChanged;
  final DateTime Function() now;
  final Future<Map<String, String>> Function(MediaServerClient) abschiedLaden;

  const AimflixDetailContent({
    super.key,
    required this.viewModel,
    required this.prefs,
    this.selectedMediaSourceId,
    required this.onSelectedMediaSourceChanged,
    this.initialFocusNode,
    this.autoPlay = false,
    required this.actionsExpanded,
    required this.onActionsExpandedChanged,
    this.now = DateTime.now,
    this.abschiedLaden = aimflixAbschiedLaden,
  });

  @override
  State<AimflixDetailContent> createState() => _AimflixDetailContentState();
}

class _AimflixDetailContentState extends State<AimflixDetailContent> {
  final _actions = GlobalKey<DetailActionButtonsState>();
  final _audioFocus = FocusNode();
  final _subtitleFocus = FocusNode();
  final _versionFocus = FocusNode();
  final _meldenFocus = FocusNode();
  final _sections = GlobalKey<AimflixDetailAbschnitteState>();
  // Die Knopfleiste nimmt einen FocusNode als Ziel. Der Abschnitt bestimmt
  // erst beim Tastendruck, welche seiner geladenen Reihen Fokus annimmt.
  final _sectionEntry = FocusNode(skipTraversal: true);
  FocusNode? _lastHeaderFocus;
  FocusNode? _vorSpur;
  final _playFocus = FocusNode();
  (String, String?)? _abschiedSitzung;
  Future<Map<String, String>>? _abschiedListe;

  FocusNode get _play => widget.initialFocusNode ?? _playFocus;

  @override
  void dispose() {
    _audioFocus.dispose();
    _subtitleFocus.dispose();
    _versionFocus.dispose();
    _meldenFocus.dispose();
    _sectionEntry.dispose();
    _playFocus.dispose();
    super.dispose();
  }

  void _enterSections() {
    final from = FocusManager.instance.primaryFocus;
    if (_sections.currentState?.focusFirst() == true) _lastHeaderFocus = from;
  }

  bool _returnToHeader() {
    final last = _lastHeaderFocus;
    final target = last != null && last.context?.mounted == true && last.canRequestFocus
        ? last
        : _play;
    final targetContext = target.context;
    if (targetContext == null || !targetContext.mounted) {
      return false;
    }
    target.requestFocus();
    Scrollable.ensureVisible(
      targetContext,
      alignment: 0.4,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
    return true;
  }

  Map<DetailButton, String> _choices(AppLocalizations l10n) {
    final state = _actions.currentState;
    if (state == null ||
        state.widget.selectedMediaSourceId != widget.selectedMediaSourceId) {
      // Die Knopfleiste übernimmt die Medienquelle beim Aufbau ihrer Kinder.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _actions.currentState != null) setState(() {});
      });
      return const {};
    }
    return {
      for (final choice in state.trackChoices(l10n)) choice.kind: choice.current,
    };
  }

  Widget _poster(AggregatedItem item, double width) {
    var imageId = item.primaryImageItemId ?? item.id;
    var tag = item.primaryImageTag ?? item.primaryImageTagField;
    final seriesId = item.seriesId;
    final seriesTag = item.seriesPrimaryImageTag;
    if (item.type == 'Episode' && seriesId != null && seriesId.isNotEmpty &&
        seriesTag != null && seriesTag.isNotEmpty) {
      imageId = seriesId;
      tag = seriesTag;
    }
    final path = item.rawData['PosterPath'] as String?;
    String? url;
    if (widget.viewModel.isSeerrOnly && path != null) {
      url = seerrImageUrl(seerrPosterLargeBase, path);
    } else if (tag != null) {
      url = widget.viewModel.imageApi.getPrimaryImageUrl(
        imageId,
        maxWidth: artworkRequestWidth(width, MediaQuery.devicePixelRatioOf(context), ArtworkShape.poster),
        tag: tag,
      );
    }
    final fallback = Center(
      child: Icon(Icons.movie_outlined, color: aimflixNebenText),
    );
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: ClipRRect(
          borderRadius: aimflixThemeSpec.borders.cardRadius,
          child: ColoredBox(
            color: aimflixThemeSpec.colors.surfaceVariant,
            child: url == null
                ? fallback
                : OfflineAwareImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => fallback,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _metadata(AggregatedItem item, Duration? runtime, double scale) {
    final rating = item.officialRating?.trim();
    final score = item.communityRating;
    final parts = <Widget>[
      if (item.productionYear case final year?) Text('$year'),
      if (runtime != null && runtime > Duration.zero)
        Text(formatRuntimeShort(runtime)),
      if (rating != null && rating.isNotEmpty)
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: aimflixNebenText),
            borderRadius: BorderRadius.circular(4),
          ),
          padding: EdgeInsets.symmetric(horizontal: 6 * scale),
          child: Text(rating),
        ),
      if (score != null)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.star, size: 16 * scale, color: aimflixThemeSpec.colors.onSurface),
          SizedBox(width: 3 * scale),
          Text(aimflixDezimal(score, 1)),
        ]),
    ];
    if (runtime != null && runtime > Duration.zero) {
      final fraction = ((item.playedPercentage ?? 0) / 100).clamp(0.0, 1.0);
      final position = item.playbackPosition ?? runtime * fraction;
      final remaining =
          runtime - (position.isNegative ? Duration.zero : position);
      if (remaining > Duration.zero) {
        parts.add(_EndetUm(
          remaining: remaining,
          now: widget.now,
          use24Hour: widget.prefs.get(UserPreferences.use24HourClock),
        ));
      }
    }
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 8 * scale),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: aimflixNebenText),
        child: Wrap(
          spacing: 7 * scale,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < parts.length; i++) ...[
              if (i != 0) const Text('·'),
              parts[i],
            ],
          ],
        ),
      ),
    );
  }

  Widget _abschied(AggregatedItem item, double scale) {
    if (!GetIt.I.isRegistered<MediaServerClient>()) return const SizedBox.shrink();
    final client = GetIt.I.isRegistered<MediaServerClientFactory>()
        ? GetIt.I<MediaServerClientFactory>().clientForServerOrActive(item.serverId)
        : GetIt.I<MediaServerClient>();
    final sitzung = (client.baseUrl, client.userId);
    if (_abschiedSitzung != sitzung) {
      _abschiedSitzung = sitzung;
      _abschiedListe = Future.sync(() => widget.abschiedLaden(client));
    }
    return FutureBuilder<Map<String, String>>(
      key: ValueKey(sitzung),
      future: _abschiedListe,
      builder: (_, snapshot) {
        String normal(String id) => id.replaceAll('-', '').toLowerCase();
        final id = normal(item.id);
        final tag = snapshot.data?.entries.where((e) => normal(e.key) == id).firstOrNull?.value;
        if (tag == null) return const SizedBox.shrink();
        final daten = item.rawData['UserData'];
        UserItemData? eigene;
        if (daten is Map<String, dynamic>) {
          try {
            eigene = UserItemData.fromJson(daten);
          } on TypeError {
            // Bei unlesbaren Wiedergabedaten gilt der Tag aus der Serverliste.
          }
        }
        final h = aimflixAbschiedHinweis(loeschtag: tag, jetzt: widget.now(),
          eigene: eigene,
          nutzername: GetIt.I.isRegistered<UserRepository>()
              ? GetIt.I<UserRepository>().currentUser?.name ?? '' : '',
        );
        if (h == null) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.only(top: 6 * scale),
          child: Container(
            padding: h.dringend ? EdgeInsets.symmetric(horizontal: 10 * scale, vertical: 3 * scale) : null,
            decoration: h.dringend ? BoxDecoration(
              color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(100),
            ) : null,
            child: Text(h.text, style: TextStyle(
              fontSize: 14 * scale, color: h.dringend ? Colors.white : aimflixNebenText,
            )),
          ),
        );
      },
    );
  }

  Widget _actionBar(
    AggregatedItem item, {
    required double scale,
    required FocusNode? downTarget,
    required String? version,
  }) {
    final titel = titelAusItem(item.rawData);
    final rechts = version != null ? _versionFocus : (titel != null ? _meldenFocus : null);
    final buttons = CustomPaint(
      foregroundPainter: _Aktionsrahmen(_actions),
      child: DetailActionButtons(
        key: _actions,
        viewModel: widget.viewModel,
        itemId: item.id,
        selectedMediaSourceId: widget.selectedMediaSourceId,
        onSelectedMediaSourceChanged: widget.onSelectedMediaSourceChanged,
        tvPlayFocusNode: _play,
        downTarget: downTarget ?? _sectionEntry,
        onRequestFocus: (target) {
          if (target == _audioFocus || target == _subtitleFocus) {
            _vorSpur = FocusManager.instance.primaryFocus;
          }
          if (target != _sectionEntry) return KeyEventResult.ignored;
          _enterSections();
          return KeyEventResult.handled;
        },
        onArrowRightAtEnd: rechts?.requestFocus,
        autoPlay: widget.autoPlay,
        actionsExpanded: widget.actionsExpanded,
        onActionsExpandedChanged: widget.onActionsExpandedChanged,
        modernStyle: true,
        frosted: true,
        omitTrackButtons: true,
        overflowAsMenu: true,
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 16 * scale),
      child: rechts == null
          ? buttons
          : Row(children: [
              Expanded(child: buttons),
              if (version != null) ...[
                SizedBox(width: 8 * scale),
                FocusableWrapper(
                  focusNode: _versionFocus,
                  autoScroll: true,
                  disableScale: true,
                  enableLongPress: false,
                  focusColor: aimflixThemeSpec.borders.focusBorder.color,
                  borderRadius: aimflixThemeSpec.borders.cardRadius.topLeft.x,
                  onSelect: () =>
                      _actions.currentState?.openTrackPicker(DetailButton.version),
                  onNavigateLeft: () {
                    if (!_versionFocus.focusInDirection(TraversalDirection.left)) _play.requestFocus();
                  },
                  onNavigateRight: titel == null ? null : _meldenFocus.requestFocus,
                  onNavigateUp: NavigationLayout.focusNavbar,
                  onNavigateDown: downTarget == null ? _enterSections : () {
                    _vorSpur = _versionFocus;
                    downTarget.requestFocus();
                  },
                  semanticLabel: '${AppLocalizations.of(context).version} $version',
                  child: Padding(
                    padding: EdgeInsets.all(8 * scale),
                    child: Text(AppLocalizations.of(context).version),
                  ),
                ),
              ],
              if (titel != null) ...[
                SizedBox(width: 8 * scale),
                FocusableWrapper(
                  focusNode: _meldenFocus,
                  autoScroll: true,
                  enableLongPress: false,
                  suppressFocusGlow: true,
                  focusColor: Colors.white,
                  borderRadius: 30,
                  semanticLabel: aimflixMeldenTitel,
                  onSelect: () => zeigeAimflixMeldenDialog(context, titel: {...titel, 'id': item.id}),
                  onNavigateLeft: version != null ? _versionFocus.requestFocus : () {
                    if (!_meldenFocus.focusInDirection(TraversalDirection.left)) _play.requestFocus();
                  },
                  onNavigateRight: () {},
                  onNavigateUp: NavigationLayout.focusNavbar,
                  onNavigateDown: downTarget == null ? _enterSections : () {
                    _vorSpur = _meldenFocus;
                    downTarget.requestFocus();
                  },
                  child: ListenableBuilder(
                    listenable: _meldenFocus,
                    builder: (_, _) => Stack(clipBehavior: Clip.none, children: [
                      Container(
                        width: 60, height: 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _meldenFocus.hasFocus ? const Color(0x52FFFFFF) : Colors.transparent,
                        ),
                        child: const Icon(Icons.flag_outlined, size: 25, color: Colors.white),
                      ),
                      if (_meldenFocus.hasFocus)
                        Positioned(
                          right: 0, bottom: 68,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: aimflixThemeSpec.colors.surface,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              child: Text(aimflixMeldenTitel, style: TextStyle(fontSize: 14)),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              ],
            ]),
    );
  }

  Widget _trackRow({
    required String label,
    required String value,
    required double scale,
    DetailButton? picker,
    FocusNode? focus,
    VoidCallback? onUp,
    VoidCallback? onDown,
  }) {
    final row = Padding(
      padding: EdgeInsets.symmetric(horizontal: 6 * scale, vertical: 5 * scale),
      child: Row(children: [
        Expanded(
          child: Text(label, style: TextStyle(color: aimflixNebenText)),
        ),
        SizedBox(width: 8 * scale),
        Expanded(flex: 4, child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis)),
      ]),
    );
    if (picker == null) return row;
    return FocusableWrapper(
      focusNode: focus,
      disableScale: true,
      autoScroll: true,
      enableLongPress: false,
      focusColor: aimflixThemeSpec.borders.focusBorder.color,
      borderRadius: aimflixThemeSpec.borders.cardRadius.topLeft.x,
      onSelect: () => _actions.currentState?.openTrackPicker(picker),
      onNavigateDown: onDown,
      onNavigateUp: onUp ?? () {
        final ziel = _vorSpur;
        (ziel != null && ziel.context?.mounted == true && ziel.canRequestFocus ? ziel : _play)
            .requestFocus();
      },
      child: row,
    );
  }

  Widget _details(AggregatedItem item, double scale) {
    final l10n = AppLocalizations.of(context);
    final isSingleVideo = item.type != 'Series' && item.type != 'Season';
    final choices = isSingleVideo ? _choices(l10n) : const <DetailButton, String>{};
    final audioChoice = choices[DetailButton.audio];
    final subtitles = choices[DetailButton.subtitles];
    final version = choices[DetailButton.version];
    final source = isSingleVideo
        ? selectedMediaSourceForItem(item, widget.selectedMediaSourceId)
        : null;
    final ticks = source?['RunTimeTicks'];
    final runtime = ticks is num && ticks > 0
        ? Duration(microseconds: ticks ~/ 10)
        : item.runtime;
    final streams = isSingleVideo
        ? mediaStreamsForItem(item, source)
        : const <Map<String, dynamic>>[];
    final video = streams.where((s) => s['Type'] == 'Video').firstOrNull;
    final audio = streams.where((s) => s['Type'] == 'Audio');
    final selectedIndex = widget.viewModel.selectedAudioIndex;
    final currentAudio = audio
            .where((s) => selectedIndex != null && s['Index'] == selectedIndex)
            .firstOrNull ??
        audio
            .where((s) => audioChoice != null &&
                (s['DisplayTitle'] ?? s['Language']) == audioChoice)
            .firstOrNull ??
        audio.where((s) => s['IsDefault'] == true).firstOrNull ??
        audio.firstOrNull;
    final language = currentAudio?['Language'] as String?;
    final languageName = _trackLanguage(l10n, language);
    final hideOverview = hidesMediaDescription(
      itemType: item.type,
      hideMediaDescription: widget.prefs.effectiveHideDetailsMediaDescription,
    );
    final overview = hideOverview ? '' : cleanOverview(item.overview).trim();
    final seriesName = item.seriesName?.trim();
    final season = item.parentIndexNumber;
    final episode = item.indexNumber;
    final playDown = audioChoice != null
        ? _audioFocus
        : (subtitles != null ? _subtitleFocus : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.type == 'Episode')
          Wrap(spacing: 8 * scale, children: [
            if (seriesName != null && seriesName.isNotEmpty)
              Text(seriesName, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (season != null && episode != null) Text('S$season:E$episode'),
          ]),
        Text(
          item.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 36 * scale,
            height: 1.1,
            fontWeight: FontWeight.bold,
          ),
        ),
        _metadata(item, isSingleVideo ? runtime : null, scale),
        if (aimflixThemeAktiv && item.type == 'Movie') _abschied(item, scale),
        if (currentAudio != null)
          Padding(
            padding: EdgeInsets.only(top: 8 * scale),
            child: Row(children: [
              Icon(Icons.translate, color: aimflixNebenText, size: 18 * scale),
              SizedBox(width: 8 * scale),
              Flexible(child: Text(languageName)),
            ]),
          ),
        _actionBar(item, scale: scale, downTarget: playDown, version: version),
        if (isSingleVideo) ...[
          _trackRow(
            label: l10n.video,
            value: video == null
                ? '–'
                : videoStreamSummary(video, unknownCodec: l10n.unknown).join(' · '),
            scale: scale,
          ),
          _trackRow(
            label: l10n.audio,
            value: audioChoice ??
                (currentAudio == null ? '–' : currentAudio['DisplayTitle']?.toString() ?? languageName),
            scale: scale,
            picker: audioChoice == null ? null : DetailButton.audio,
            focus: _audioFocus,
            onDown: subtitles == null ? _enterSections : _subtitleFocus.requestFocus,
          ),
          _trackRow(
            label: l10n.subtitles,
            value: subtitles ?? l10n.none,
            scale: scale,
            picker: subtitles == null ? null : DetailButton.subtitles,
            focus: _subtitleFocus,
            onUp: audioChoice == null ? null : _audioFocus.requestFocus,
            onDown: _enterSections,
          ),
        ],
        if (overview.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: 16 * scale),
            child: Text(overview, maxLines: 6, overflow: TextOverflow.ellipsis),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.viewModel.item;
    if (!aimflixThemeAktiv || item == null) return const SizedBox.shrink();
    return ColoredBox(
      color: aimflixThemeSpec.colors.background,
      child: LayoutBuilder(builder: (context, room) {
        final scale = (room.maxWidth / 1280).clamp(0.8, 2.0);
        final margin = 32 * scale;
        final poster = _poster(item, room.maxWidth * 0.25);
        final details = _details(item, scale);
        return Padding(
          padding: EdgeInsets.only(top: TopToolbar.baseHeightFor(context)),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(margin, 16 * scale, margin, margin),
            child: DefaultTextStyle(
              style: TextStyle(color: aimflixThemeSpec.colors.onBackground, fontSize: 15 * scale),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (room.maxWidth < 600)
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      poster, SizedBox(height: 16 * scale), details,
                    ])
                  else
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      poster, SizedBox(width: margin), Expanded(child: details),
                    ]),
                  AimflixDetailAbschnitte(
                    key: _sections,
                    viewModel: widget.viewModel,
                    prefs: widget.prefs,
                    actions: _actions,
                    onReturnToHeader: _returnToHeader,
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }
}

// Die gemeinsame Knopfleiste verwaltet Fokus und Aktionen selbst.
// Den Rahmen am tatsächlich fokussierten Knopf über die Leiste zeichnen.
class _Aktionsrahmen extends CustomPainter {
  _Aktionsrahmen(this.leiste) : super(repaint: FocusManager.instance);
  final GlobalKey<DetailActionButtonsState> leiste;

  @override
  void paint(Canvas canvas, Size size) {
    final fokus = FocusManager.instance.primaryFocus?.context;
    if (fokus == null || !fokus.mounted ||
        fokus.findAncestorStateOfType<DetailActionButtonsState>() != leiste.currentState) {
      return;
    }
    final knopf = fokus.findRenderObject();
    final reihe = leiste.currentContext?.findRenderObject();
    if (knopf is! RenderBox || reihe is! RenderBox || !knopf.attached || !reihe.attached || !knopf.hasSize) return;
    final rect = knopf.localToGlobal(Offset.zero, ancestor: reihe) & knopf.size;
    // Frosted-Knöpfe skalieren bei Fokus (Kreis 1.12, Pille 1.06) mit vollem Endradius.
    final faktor = (rect.width - rect.height).abs() < 1 ? 1.12 : 1.06;
    final ziel = Rect.fromCenter(center: rect.center, width: rect.width * faktor, height: rect.height * faktor);
    final rand = aimflixThemeSpec.borders.focusBorder;
    canvas.drawRRect(
      RRect.fromRectAndRadius(ziel, Radius.circular(ziel.height / 2)).deflate(rand.width / 2),
      rand.toPaint(),
    );
  }

  @override
  bool shouldRepaint(_Aktionsrahmen oldDelegate) => true;
}

class _EndetUm extends StatefulWidget {
  final Duration remaining;
  final DateTime Function() now;
  final bool use24Hour;

  const _EndetUm({
    required this.remaining,
    required this.now,
    required this.use24Hour,
  });

  @override
  State<_EndetUm> createState() => _EndetUmState();
}

class _EndetUmState extends State<_EndetUm> with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _startTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _timer?.cancel();
    _timer = null;
    if (state == AppLifecycleState.resumed) {
      _tick();
      _startTimer();
    }
  }

  void _startTimer() {
    final now = widget.now();
    const minute = Duration(minutes: 1);
    final elapsed = Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
      microseconds: now.microsecond,
    );
    _timer = Timer(minute - elapsed, () {
      if (!mounted) return;
      _tick();
      _timer = Timer.periodic(minute, (_) => _tick());
    });
  }

  void _tick() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = formatClockTime(
      widget.now().add(widget.remaining),
      use24Hour: widget.use24Hour,
    );
    return Text(AppLocalizations.of(context).endsAt(end));
  }
}
