import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models/aggregated_item.dart';
import '../data/viewmodels/item_detail_view_model.dart';
import '../l10n/app_localizations.dart';
import '../preference/detail_section_layout.dart';
import '../preference/user_preferences.dart';
import '../ui/screens/detail/item_detail_screen.dart';
import '../ui/screens/detail/minimalist/widgets/minimalist_episode_card.dart';
import '../ui/screens/detail/nouveau/discovery/nouveau_discovery_section.dart';
import '../ui/screens/detail/nouveau/episodes/nouveau_episodes_section.dart';
import '../ui/screens/detail/nouveau/people/nouveau_people_section.dart';
import '../ui/widgets/focus/locked_focus_row.dart';
import '../util/artwork_request_size.dart';
import '../util/item_watch_state.dart';
import 'aimflix_theme.dart';

class AimflixDetailAbschnitte extends StatefulWidget {
  final ItemDetailViewModel viewModel;
  final UserPreferences prefs;
  final GlobalKey<DetailActionButtonsState> actions;
  final bool Function() onReturnToHeader;

  const AimflixDetailAbschnitte({
    super.key,
    required this.viewModel,
    required this.prefs,
    required this.actions,
    required this.onReturnToHeader,
  });

  @override
  AimflixDetailAbschnitteState createState() => AimflixDetailAbschnitteState();
}

class AimflixDetailAbschnitteState extends State<AimflixDetailAbschnitte> {
  final _episodes = GlobalKey<NouveauEpisodesSectionState>();
  final _siblings = GlobalKey<LockedFocusRowState<AggregatedItem>>();
  final _people = GlobalKey<NouveauPeopleSectionState>();
  final _similar = GlobalKey<NouveauDiscoverySectionState>();

  ItemDetailViewModel get _vm => widget.viewModel;

  @override
  void initState() {
    super.initState();
    _loadSeries();
  }

  @override
  void didUpdateWidget(covariant AimflixDetailAbschnitte oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != _vm) _loadSeries();
  }

  void _loadSeries() {
    if (_vm.item?.type == 'Series' &&
        !_vm.seriesEpisodesLoaded && !_vm.isSeerrOnly) {
      unawaited(_vm.loadAllSeriesEpisodes());
    }
  }

  bool focusFirst() => _focusEpisodes() || _focusPeople() || _focusSimilar();

  bool _focusEpisodes({bool fromBelow = false}) {
    final siblings = _siblings.currentState;
    if (siblings != null) {
      siblings.requestFocusFromMemory();
      return true;
    }
    final state = _episodes.currentState;
    if (state == null) return false;
    return fromBelow ? state.focusBottom() : state.focusTop();
  }

  bool _focusPeople() => _people.currentState?.focusTop() ?? false;
  bool _focusSimilar() => _similar.currentState?.focusTop() ?? false;
  bool _afterEpisodes() => _focusPeople() || _focusSimilar();
  bool _beforePeople() =>
      _focusEpisodes(fromBelow: true) || widget.onReturnToHeader();

  void _reveal(BuildContext section) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!section.mounted) return;
      Scrollable.ensureVisible(
        section,
        alignment: 0.08,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Widget _section({required Widget child, String? title}) {
    final theme = Theme.of(context).textTheme.titleLarge;
    final height = MediaQuery.textScalerOf(context).scale(theme?.fontSize ?? 22);
    return Padding(
      key: ValueKey(child.runtimeType),
      padding: const EdgeInsets.only(top: 28),
      child: Builder(builder: (section) {
        return Focus(
          canRequestFocus: false,
          onFocusChange: (focused) {
            if (focused) _reveal(section);
          },
          child: Stack(children: [
            PositionedDirectional(
              start: 0, top: 2, width: 4, height: height,
              child: DecoratedBox(decoration: BoxDecoration(
                color: aimflixThemeSpec.colors.accent,
                borderRadius: BorderRadius.circular(2),
              )),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: title == null ? child : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  child,
                ],
              ),
            ),
          ]),
        );
      }),
    );
  }

  // Nouveau liest auf einer Folgenseite seriesEpisodes (alle Staffeln).
  // Die Staffel, aus der die Folge geöffnet wurde, liegt dagegen in episodes.
  List<AggregatedItem> _siblingsFor(AggregatedItem item) {
    if (item.type != 'Episode') return const [];
    if (_vm.effectiveSeasonId?.isNotEmpty == true) return _vm.episodes;
    final season = item.parentIndexNumber;
    return _vm.episodes.where((episode) =>
        episode.id == item.id ||
        (season != null && episode.parentIndexNumber == season)).toList();
  }

  Widget _siblingRail(AggregatedItem current, List<AggregatedItem> episodes) {
    return LayoutBuilder(builder: (context, room) {
      final width = (room.maxWidth / 4.5).clamp(150.0, 310.0);
      final bildBreite = artworkRequestWidth(width, MediaQuery.devicePixelRatioOf(context), ArtworkShape.landscape);
      final fontSize = MinimalistEpisodeCard.titleFontSize(width);
      final lineHeight = MediaQuery.textScalerOf(context).scale(fontSize) *
          MinimalistEpisodeCard.titleLineHeight;
      final height = width * 9 / 16 + MinimalistEpisodeCard.titleGap +
          lineHeight * MinimalistEpisodeCard.titleMaxLines;
      void play(AggregatedItem episode) {
        widget.actions.currentState?.playItem(
          context, episode, resume: watchStateOf(episode).hasProgress,
        );
      }
      return LockedFocusRow<AggregatedItem>(
        key: _siblings,
        items: episodes,
        hubKey: 'aimflix-episodes-${current.serverId}-${current.id}',
        itemExtent: width,
        itemSpacing: 12,
        height: height,
        onVerticalNavigation: (up) =>
            up ? widget.onReturnToHeader() : _afterEpisodes(),
        onTap: (_, episode) => play(episode),
        itemBuilder: (context, episode, index, focused) {
          final tag = episode.primaryImageTag;
          return MinimalistEpisodeCard(
            episode: episode,
            imageUrl: tag == null ? null : _vm.imageApi.getPrimaryImageUrl(
              episode.id, maxWidth: bildBreite, tag: tag,
            ),
            width: width,
            isFocused: focused,
            isCurrent: episode.id == current.id,
            onTap: () => play(episode),
          );
        },
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    _loadSeries();
    final item = _vm.item;
    if (item == null) return const SizedBox.shrink();
    final visibility = DetailSectionVisibility.of(widget.prefs);
    final actors = visibility.shows(DetailSection.cast)
        ? _vm.actors
        : const <Map<String, dynamic>>[];
    final showCrew = visibility.shows(DetailSection.crew);
    final directors = showCrew ? _vm.directors : const <Map<String, dynamic>>[];
    final writers = showCrew ? _vm.writers : const <Map<String, dynamic>>[];
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final siblings = _siblingsFor(item);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if ((item.type == 'Series' && _vm.seriesEpisodes.isNotEmpty) ||
            (item.type == 'Season' && _vm.episodes.isNotEmpty))
          _section(
            title: l10n.episodes,
            // Der Staffelselektor liest seinen Fokusrahmen aus colorScheme.primary.
            child: Theme(
              data: theme.copyWith(
                colorScheme: theme.colorScheme.copyWith(
                  primary: aimflixThemeSpec.borders.focusBorder.color,
                  onPrimary: aimflixThemeSpec.colors.onButtonFocused,
                ),
              ),
              child: NouveauEpisodesSection(
                key: _episodes,
                viewModel: _vm,
                actionButtonsKey: widget.actions,
                prefs: widget.prefs,
                onNavigateUp: widget.onReturnToHeader,
                onNavigateDown: _afterEpisodes,
              ),
            ),
          ),
        if (siblings.isNotEmpty)
          _section(title: l10n.moreFromThisSeason, child: _siblingRail(item, siblings)),
        if (actors.isNotEmpty || directors.isNotEmpty || writers.isNotEmpty)
          _section(child: NouveauPeopleSection(
            key: _people,
            actors: actors,
            directors: directors,
            writers: writers,
            imageApi: _vm.imageApi,
            serverId: item.serverId,
            onNavigateUp: _beforePeople,
            onNavigateDown: _focusSimilar,
          )),
        if (_vm.similar.isNotEmpty && visibility.shows(DetailSection.moreLikeThis))
          _section(child: NouveauDiscoverySection(
            key: _similar,
            viewModel: _vm,
            prefs: widget.prefs,
            visibility: visibility,
            onNavigateUp: () => _focusPeople() || _beforePeople(),
            onRevealRequested: (key) {
              final context = key.currentContext;
              if (context != null) _reveal(context);
            },
          )),
      ],
    );
  }
}
