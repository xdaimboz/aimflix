import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

import '../data/repositories/seerr_repository.dart';
import '../data/services/seerr/seerr_api_models.dart';
import '../data/viewmodels/seerr_requests_view_model.dart';
import '../l10n/app_localizations.dart';
import '../ui/navigation/destinations.dart';
import '../ui/navigation/route_lifecycle_observer.dart';
import '../ui/widgets/focus/focusable_wrapper.dart';
import '../ui/widgets/focus/locked_focus_row.dart';
import '../ui/widgets/navigation_layout.dart';
import '../ui/widgets/offline_aware_image.dart';
import '../ui/widgets/seerr/seerr_image_urls.dart';
import '../ui/widgets/seerr_download_progress_bar.dart';
import '../ui/widgets/top_toolbar.dart';
import '../util/focus/row_focus_coordinator.dart';
import 'aimflix_theme.dart';

enum _Bereich {
  anfragen('Anfragen', [SeerrRequestFilter.pending, SeerrRequestFilter.approved]),
  downloads('Downloads', [SeerrRequestFilter.processing]),
  verlauf('Verlauf', [SeerrRequestFilter.available]);

  const _Bereich(this.titel, this.filter);
  final String titel;
  final List<SeerrRequestFilter> filter;
}

const _verlaufLimit = 30;
const _takt = Duration(seconds: 15);
const _fehlerTakt = Duration(minutes: 1);
typedef _Eintrag = ({SeerrRequest anfrage, SeerrRequestsViewModel modell});

int? _medienstatus(SeerrRequest anfrage) =>
    anfrage.is4k ? anfrage.media?.status4k : anfrage.media?.status;

bool _istOffen(SeerrRequest anfrage, Set<int> downloadIds) =>
    !downloadIds.contains(anfrage.id) && _medienstatus(anfrage) != SeerrMediaStatus.available;

class AimflixAnfragenSeite extends StatefulWidget {
  const AimflixAnfragenSeite({super.key});

  @override
  State<AimflixAnfragenSeite> createState() => _AimflixAnfragenSeiteState();
}

class _AimflixAnfragenSeiteState extends State<AimflixAnfragenSeite> with WidgetsBindingObserver, RouteAware {
  var _modelle = <SeerrRequestFilter, SeerrRequestsViewModel>{};
  final _reihen = {
    for (final bereich in _Bereich.values)
      bereich: GlobalKey<LockedFocusRowState<_Eintrag>>(),
  };
  final _fokus = RowFocusCoordinator();
  final _erneutFokus = FocusNode();
  ModalRoute<dynamic>? _route;
  int _ladevorgang = 0;
  int? _fokusId;
  Timer? _timer;
  DateTime? _letzteLadung;
  bool _beschaeftigt = false;
  bool _teilfehler = false;

  bool get _sichtbar => mounted && aimflixThemeAktiv && _route?.isCurrent == true &&
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == null || route == _route) return;
    if (_route != null) _pausieren();
    routeLifecycleObserver.unsubscribe(this);
    _route = route;
    routeLifecycleObserver.subscribe(this, route);
  }

  @override
  void didPush() => _fortsetzen();

  @override
  void didPushNext() => _pausieren();

  @override
  void didPopNext() => _fortsetzen();

  @override
  void didPop() => _pausieren();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _fortsetzen();
    } else {
      _pausieren();
    }
  }

  void _pausieren() {
    _timer?.cancel();
    _ladevorgang++;
    _beschaeftigt = false;
  }

  void _fortsetzen() {
    if (!_sichtbar || _beschaeftigt) return;
    _timer?.cancel();
    final letzte = _letzteLadung;
    final rest = letzte == null ? Duration.zero : _takt - clock.now().difference(letzte);
    if (rest <= Duration.zero) {
      unawaited(_laden());
    } else if (_teilfehler) {
      _timer = Timer(rest, _laden);
    } else {
      _planeTakt(rest);
    }
  }

  // Nach einem Ladefehler bleibt die Seite stehen und lädt eine Minute später ganz neu.
  void _planeTakt([Duration nach = _takt]) {
    _timer?.cancel();
    if (!_sichtbar || _modelle.isEmpty) return;
    if (_teilfehler) {
      _timer = Timer(_fehlerTakt, () => _laden(still: true));
    } else if (_modelle[SeerrRequestFilter.processing]!.state.requests.isNotEmpty) {
      _timer = Timer(nach, _downloadsAuffrischen);
    }
  }

  Future<void> _downloadsAuffrischen() async {
    if (!_sichtbar || _beschaeftigt || _teilfehler) return;
    var naechster = _takt;
    var neuLaden = false;
    final vorgang = _ladevorgang;
    _beschaeftigt = true;
    try {
      final downloads = _modelle[SeerrRequestFilter.processing]!;
      final geladen = await downloads.pollVisibleDownloads();
      if (geladen && vorgang == _ladevorgang) {
        _letzteLadung = clock.now();
        neuLaden = downloads.downloadListeVeraltet;
      }
    } catch (_) {
      naechster = _fehlerTakt;
    } finally {
      if (vorgang == _ladevorgang) {
        _beschaeftigt = false;
        if (neuLaden) {
          unawaited(_laden(still: true));
        } else {
          _planeTakt(naechster);
        }
      }
    }
  }

  Future<void> _laden({bool still = false}) async {
    if (!_sichtbar || _beschaeftigt) return;
    _beschaeftigt = true;
    final vorgang = ++_ladevorgang;
    final neue = <SeerrRequestFilter, SeerrRequestsViewModel>{};
    var gleicherZugriff = false;
    var zugriffVerloren = false;
    try {
      final repo = await GetIt.instance.getAsync<SeerrRepository>();
      if (vorgang != _ladevorgang) return;
      await repo.ensureInitialized();
      if (vorgang != _ladevorgang) return;
      if (!repo.isAvailable) {
        zugriffVerloren = !repo.aimflixPruefungGescheitert;
        return;
      }
      final user = await repo.getCurrentUser();
      if (vorgang != _ladevorgang) return;
      final bisher = _modelle[SeerrRequestFilter.pending]?.state.currentUser;
      gleicherZugriff = bisher?.id == user.id && bisher?.permissions == user.permissions;
      zugriffVerloren = !gleicherZugriff;
      for (final filter in _Bereich.values.expand((bereich) => bereich.filter)) {
        neue[filter] = SeerrRequestsViewModel.forPage(repo, user, filter, () =>
            _sichtbar && (vorgang == _ladevorgang || identical(neue, _modelle)));
      }
      await Future.wait(neue.entries.map((eintrag) async {
        final modell = eintrag.value;
        await modell.load();
        // Beim Zurückkehren auch bereits durchblätterte Karten wieder laden.
        final anzahl = gleicherZugriff ? (_modelle[eintrag.key]?.state.requests.length ?? 0) : 0;
        while (vorgang == _ladevorgang && modell.state.error == null && _hatMehr(modell) &&
            modell.state.requests.length < anzahl) {
          final vorher = modell.state.requests.length;
          await modell.loadMore(limit: _rest(modell));
          if (modell.state.requests.length == vorher) break;
        }
      }));
      if (vorgang != _ladevorgang || neue.values.any((m) => m.state.error != null)) return;
      // Bei einer vollständig ausgeblendeten Startseite käme der Fokus zu früh.
      final downloadIds = neue[SeerrRequestFilter.processing]!.state.requests.map((r) => r.id).toSet();
      for (final filter in _Bereich.anfragen.filter) {
        final modell = neue[filter]!;
        while (_hatMehr(modell) && !modell.state.requests.any((r) => _istOffen(r, downloadIds))) {
          final vorher = modell.state.requests.length;
          await modell.loadMore(limit: _rest(modell));
          if (vorgang != _ladevorgang || modell.state.error != null) return;
          if (modell.state.requests.length == vorher) break;
        }
      }
      _modelleVerwerfen();
      _modelle = neue;
      for (final modell in neue.values) {
        modell.addListener(_aktualisieren);
      }
    } catch (e) {
      // Ein Netzfehler sagt nichts über den Zugriff, dann bleibt die geladene Seite stehen.
      zugriffVerloren |= e is DioException && const {401, 403}.contains(e.response?.statusCode);
    } finally {
      final erfolgreich = identical(neue, _modelle);
      if (!erfolgreich) {
        for (final modell in neue.values) {
          modell.dispose();
        }
      }
      if (vorgang == _ladevorgang) {
        _beschaeftigt = false;
        _letzteLadung = clock.now();
        _teilfehler = !erfolgreich;
        if (!erfolgreich && zugriffVerloren) _modelleVerwerfen();
        _planeTakt();
        final fokusId = _fokusId;
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (vorgang != _ladevorgang || !_sichtbar) return;
          // Beim stillen Nachladen kann der Nutzer schon in der Leiste stehen.
          if (still && TopToolbar.isFocusedNotifier.value) return;
          _fokusWiederherstellen(fokusId);
        });
      }
    }
  }

  void _fokusWiederherstellen(int? anfrageId) {
    LockedFocusRowState<_Eintrag>? ersteReihe;
    for (final key in _reihen.values) {
      final reihe = key.currentState;
      if (reihe == null) continue;
      ersteReihe ??= reihe;
      final index = reihe.widget.items.indexWhere((e) => e.anfrage.id == anfrageId);
      if (index < 0) continue;
      if (reihe.hasFocusedItem && reihe.focusedIndex == index) return;
      reihe.requestFocusAt(index);
      Scrollable.ensureVisible(reihe.context, alignment: 0.25);
      return;
    }
    if (ersteReihe != null) {
      ersteReihe.requestFocusAt(0);
    } else if (_modelle.isEmpty && _erneutFokus.context != null && _erneutFokus.canRequestFocus) {
      _erneutFokus.requestFocus();
    } else {
      NavigationLayout.focusNavbar();
    }
  }

  void _erneutVersuchen() {
    if (_beschaeftigt) return;
    _timer?.cancel();
    setState(() => _letzteLadung = null);
    unawaited(_laden());
  }

  void _aktualisieren() {
    if (!_teilfehler && _modelle.values.any((m) => m.state.error != null)) {
      _teilfehler = true;
      _planeTakt();
    }
    if (_sichtbar) setState(() {});
  }

  void _modelleVerwerfen() {
    for (final modell in _modelle.values) {
      modell.removeListener(_aktualisieren);
      modell.dispose();
    }
    _modelle.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    routeLifecycleObserver.unsubscribe(this);
    _pausieren();
    _modelleVerwerfen();
    _erneutFokus.dispose();
    super.dispose();
  }

  Set<int> get _downloadIds => {
    for (final anfrage in _modelle[SeerrRequestFilter.processing]!.state.requests)
      anfrage.id,
  };

  List<_Eintrag> _eintraege(_Bereich bereich) {
    final nachId = <int, _Eintrag>{};
    final downloadIds = bereich == _Bereich.anfragen ? _downloadIds : null;
    for (final filter in bereich.filter) {
      final modell = _modelle[filter]!;
      for (final anfrage in modell.state.requests) {
        if (downloadIds != null && !_istOffen(anfrage, downloadIds)) continue;
        nachId[anfrage.id] = (anfrage: anfrage, modell: modell);
      }
    }
    final liste = nachId.values.toList();
    if (bereich == _Bereich.downloads) return liste;
    int zeit(_Eintrag e) =>
        DateTime.tryParse(e.anfrage.createdAt ?? '')?.microsecondsSinceEpoch ?? 0;
    liste.sort((a, b) {
      final datum = zeit(b).compareTo(zeit(a));
      return datum != 0 ? datum : b.anfrage.id.compareTo(a.anfrage.id);
    });
    if (bereich == _Bereich.verlauf) return liste.take(_verlaufLimit).toList();

    // Hinter der letzten geladenen Anfrage eines Filters können noch neuere
    // liegen als im anderen Filter. Erst nach dem Nachladen dort weiterscrollen.
    var ende = liste.length;
    for (final filter in bereich.filter) {
      final modell = _modelle[filter]!;
      if (!_hatMehr(modell)) continue;
      final letzte = liste.lastIndexWhere((eintrag) => eintrag.modell == modell);
      // Eine vollständig ausgeblendete Seite hat keine Karte zum Weiterblättern.
      if (letzte < 0) _mehrLaden(modell);
      if (letzte >= 0 && letzte + 1 < ende) ende = letzte + 1;
    }
    return liste.take(ende).toList();
  }

  int? _rest(SeerrRequestsViewModel modell) => switch (modell.state.filter) {
    SeerrRequestFilter.approved => 100 - modell.state.requests.length,
    SeerrRequestFilter.available => _verlaufLimit - modell.state.requests.length,
    _ => null,
  };

  bool _hatMehr(SeerrRequestsViewModel modell) => modell.state.hasMore && (_rest(modell) ?? 1) > 0;

  void _mehrLaden(SeerrRequestsViewModel modell) {
    if (!_sichtbar || _teilfehler || !_hatMehr(modell) || modell.state.isLoadingMore) return;
    // LockedFocusRow meldet Änderungen auch während des Layouts. Die Prüfung
    // im ViewModel verhindert doppelte Abrufe durch Scrollende und Fokus.
    scheduleMicrotask(() {
      if (_sichtbar && !_teilfehler && _hatMehr(modell) && _modelle[modell.state.filter] == modell) {
        unawaited(modell.loadMore(limit: _rest(modell)));
      }
    });
  }

  void _oeffnen(_Eintrag eintrag) {
    final anfrage = eintrag.anfrage;
    final id = anfrage.media?.tmdbId;
    if (id != null) {
      context.push(Destinations.seerrMedia(id.toString(), mediaType: anfrage.type));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!aimflixThemeAktiv) return const SizedBox.shrink();
    final Widget inhalt;
    if (_letzteLadung == null) {
      inhalt = const Center(child: CircularProgressIndicator());
    } else if (_modelle.isNotEmpty) {
      inhalt = _inhalt(context);
    } else {
      inhalt = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Anfragen sind gerade nicht erreichbar.',
              style: TextStyle(color: aimflixNebenText),
            ),
            const SizedBox(height: 16),
            Semantics(
              button: true,
              child: FocusableWrapper(
                focusNode: _erneutFokus,
                autofocus: true,
                disableScale: true,
                enableLongPress: false,
                focusColor: aimflixThemeSpec.borders.focusBorder.color,
                borderRadius: aimflixThemeSpec.borders.cardRadius.topLeft.x,
                onSelect: _erneutVersuchen,
                onNavigateUp: NavigationLayout.focusNavbar,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  decoration: BoxDecoration(
                    color: aimflixThemeSpec.colors.buttonNormal,
                    borderRadius: aimflixThemeSpec.borders.cardRadius,
                  ),
                  child: Text(
                    'Erneut versuchen',
                    style: TextStyle(color: aimflixThemeSpec.colors.onButtonNormal),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: aimflixThemeSpec.colors.background,
      body: inhalt,
    );
  }

  Widget _inhalt(BuildContext context) {
    final skala = (MediaQuery.sizeOf(context).width / 1920).clamp(0.65, 2.0).toDouble();
    _fokus.entries = [
      for (final key in _reihen.values) RowFocusEntry.row(key, containerKey: key),
    ];
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(vertical: 20 * skala, horizontal: 48 * skala),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final bereich in _Bereich.values)
            _bereich(context, bereich, _eintraege(bereich), skala),
        ],
      ),
    );
  }

  Widget _bereich(
    BuildContext context,
    _Bereich bereich,
    List<_Eintrag> liste,
    double skala,
  ) {
    if (liste.isEmpty && bereich != _Bereich.anfragen) {
      return const SizedBox.shrink();
    }
    final downloads = bereich == _Bereich.downloads;
    final breite = 180 * skala;
    final schrift = MediaQuery.textScalerOf(context);
    final titelGroesse = math.max(14.0, 18 * skala);
    final infoGroesse = math.max(12.0, 15 * skala);
    final fortschrittBasis = Theme.of(context).textTheme.labelMedium?.fontSize ?? 12.0;
    final fortschrittSkala = infoGroesse / fortschrittBasis;
    final hoehe = breite * 1.5 +
        16 * skala +
        schrift.scale(titelGroesse + infoGroesse * 2) * 1.55 +
        (downloads
            ? 6 * skala + 10 * fortschrittSkala + schrift.scale(infoGroesse * 2) * 1.55
            : 0);
    return Padding(
      padding: EdgeInsets.only(bottom: 24 * skala),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 4, height: 24 * skala, color: aimflixThemeSpec.colors.accent),
              SizedBox(width: 12 * skala),
              Text(
                bereich.titel,
                style: TextStyle(
                  color: aimflixThemeSpec.colors.onBackground,
                  fontSize: 26 * skala,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          SizedBox(height: 12 * skala),
          if (liste.isEmpty)
            Text(
              'Keine offenen Anfragen',
              style: TextStyle(color: aimflixNebenText),
            )
          else
            NotificationListener<ScrollEndNotification>(
              onNotification: (event) {
                if (event.metrics.extentAfter == 0 && event.metrics.maxScrollExtent > 0) {
                  _mehrLaden(liste.last.modell);
                }
                return false;
              },
              child: LockedFocusRow<_Eintrag>(
                key: _reihen[bereich],
                hubKey: 'aimflix-anfragen-${bereich.name}',
                items: liste,
                itemKey: (eintrag, _) => eintrag.anfrage.id,
                itemExtent: breite,
                itemSpacing: 18 * skala,
                height: hoehe,
                onVerticalNavigation: (hoch) {
                  if (_fokus.moveVertical(fromIndex: bereich.index, isUp: hoch)) {
                    return true;
                  }
                  return !hoch || NavigationLayout.focusNavbar();
                },
                onIndexChanged: (index, eintrag) {
                  _fokusId = eintrag.anfrage.id;
                  if (index == liste.length - 1) {
                    _mehrLaden(liste.last.modell);
                  }
                },
                onRightEdge: () => _mehrLaden(liste.last.modell),
                onTap: (_, eintrag) => _oeffnen(eintrag),
                itemBuilder: (_, eintrag, _, fokus) => GestureDetector(
                  onTap: () => _oeffnen(eintrag),
                  child: _Karte(eintrag: eintrag, fokus: fokus, skala: skala),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Karte extends StatelessWidget {
  const _Karte({required this.eintrag, required this.fokus, required this.skala});
  final _Eintrag eintrag;
  final bool fokus;
  final double skala;

  (String, Color) _status(SeerrRequest anfrage, AppLocalizations l10n) {
    const offen = Color(0xFF795019);
    const genehmigt = Color(0xFF28547A);
    const verfuegbar = Color(0xFF27603D);
    const fehler = Color(0xFF873636);
    if (anfrage.status == SeerrRequest.statusDeclined) return (l10n.declinedStatus, fehler);
    if (anfrage.status == SeerrRequest.statusFailed) return (l10n.failedStatus, fehler);

    final queue = anfrage.is4k ? anfrage.media?.downloadStatus4k : anfrage.media?.downloadStatus;
    return switch (_medienstatus(anfrage)) {
      SeerrMediaStatus.pending => (l10n.pendingStatus, offen),
      SeerrMediaStatus.processing || SeerrMediaStatus.partiallyAvailable
          when queue?.isNotEmpty == true => (l10n.processingStatus, genehmigt),
      SeerrMediaStatus.processing => (l10n.seerrRequestedStatus, genehmigt),
      SeerrMediaStatus.partiallyAvailable => (l10n.partiallyAvailable, verfuegbar),
      SeerrMediaStatus.available => (l10n.seerrAvailableStatus, verfuegbar),
      SeerrMediaStatus.blocklisted => (l10n.blocklistedStatus, fehler),
      SeerrMediaStatus.deleted => (l10n.deletedStatus, fehler),
      _ => switch (anfrage.status) {
        SeerrRequest.statusPending => (l10n.pendingStatus, offen),
        SeerrRequest.statusCompleted => (l10n.seerrAvailableStatus, verfuegbar),
        _ => (l10n.approvedStatus, genehmigt),
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    final anfrage = eintrag.anfrage;
    final state = eintrag.modell.state;
    final summary = state.summaryFor(anfrage);
    final media = anfrage.media;
    final titel = media?.title ?? media?.name ?? summary?.title ?? 'Unbekannter Titel';
    final pfad = media?.posterPath ?? summary?.posterPath;
    final name = anfrage.requestedBy?.bestName.split('@').first ?? 'Unbekannt';
    final istDownload = state.filter == SeerrRequestFilter.processing;
    final download = istDownload ? state.downloadFor(anfrage) : null;
    final (status, farbe) = _status(anfrage, AppLocalizations.of(context));
    final titelGroesse = math.max(14.0, 18 * skala);
    final infoGroesse = math.max(12.0, 15 * skala);
    final fortschrittBasis = Theme.of(context).textTheme.labelMedium?.fontSize ?? 12.0;
    final fortschrittSkala = infoGroesse / fortschrittBasis;
    final text = TextStyle(
      color: aimflixThemeSpec.colors.onBackground,
      fontSize: titelGroesse,
      fontWeight: FontWeight.w600,
    );
    final info = TextStyle(color: aimflixNebenText, fontSize: infoGroesse);
    final ersatz = ColoredBox(
      color: aimflixThemeSpec.colors.surfaceVariant,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(8 * skala),
          child: Text(
            titel,
            textAlign: TextAlign.center,
            style: text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
    return SizedBox(
      width: 180 * skala,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: fokus ? aimflixFokusrahmen : const BoxDecoration(),
              child: ClipRRect(
                borderRadius: aimflixThemeSpec.borders.cardRadius,
                child: pfad == null || pfad.isEmpty
                    ? ersatz
                    : OfflineAwareImage(
                        imageUrl: seerrImageUrl(seerrPosterBase, pfad),
                        fit: BoxFit.cover,
                        placeholder: (_, _) => ersatz,
                        errorWidget: (_, _, _) => ersatz,
                      ),
              ),
            ),
          ),
          SizedBox(height: 6 * skala),
          Text(titel, maxLines: 1, overflow: TextOverflow.ellipsis, style: text),
          Container(
            margin: EdgeInsets.symmetric(vertical: 3 * skala),
            padding: EdgeInsets.symmetric(horizontal: 8 * skala, vertical: 2 * skala),
            decoration: BoxDecoration(color: farbe, borderRadius: BorderRadius.circular(6)),
            child: Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: info.copyWith(color: aimflixThemeSpec.colors.onBackground),
            ),
          ),
          Text(
            'angefragt von $name',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: info,
          ),
          if (istDownload) ...[
            SizedBox(height: 6 * skala),
            if (download != null)
              SeerrDownloadProgressBar(summary: download, scale: fortschrittSkala, reasonMaxLines: 0)
            else if (state.waitFor(anfrage) case final wait?)
              SeerrArrWaitLabel(wait: wait, scale: fortschrittSkala, showLastSearch: false)
            else
              Text(
                'Fortschritt unbekannt',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: info,
              ),
            Text(
              _restzeit(download?.timeLeft),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: info,
            ),
          ],
        ],
      ),
    );
  }

  String _restzeit(Duration? dauer) {
    if (dauer == null) return 'Restzeit unbekannt';
    final minuten = (dauer.inSeconds + 59) ~/ 60;
    if (minuten < 60) return 'Restzeit: $minuten Min.';
    return 'Restzeit: ${minuten ~/ 60} Std. ${minuten % 60} Min.';
  }
}
