import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';

import '../auth/repositories/session_repository.dart';
import '../data/repositories/seerr_repository.dart';
import '../data/services/seerr/seerr_api_models.dart';
import '../data/viewmodels/seerr_requests_view_model.dart';
import '../l10n/app_localizations.dart';
import '../preference/seerr_preferences.dart';
import '../ui/navigation/destinations.dart';
import '../ui/navigation/route_lifecycle_observer.dart';
import '../ui/widgets/focus/locked_focus_row.dart';
import '../ui/widgets/navigation_layout.dart';
import '../ui/widgets/offline_aware_image.dart';
import '../ui/widgets/seerr/seerr_image_urls.dart';
import '../ui/widgets/seerr_download_progress_bar.dart';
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
typedef _Eintrag = ({SeerrRequest anfrage, SeerrRequestsViewModel modell});

int? _medienstatus(SeerrRequest anfrage) =>
    anfrage.is4k ? anfrage.media?.status4k : anfrage.media?.status;

bool _istOffen(SeerrRequest anfrage, Set<int> downloadIds) =>
    !downloadIds.contains(anfrage.id) && _medienstatus(anfrage) != SeerrMediaStatus.available;

// load() liest den Startfilter aus den Preferences. Jede Reihe gibt hier
// ihren festen Filter vor, ohne Moonfins gespeicherte Auswahl zu verändern.
class _ReihenFilter extends SeerrPreferences {
  _ReihenFilter(SeerrRequestFilter filter)
      : requestsFilter = filter.name,
        super(
          GetIt.instance<PreferenceStore>(),
          GetIt.instance<SessionRepository>(),
        );

  @override
  final String requestsFilter;
}

class AimflixAnfragenSeite extends StatefulWidget {
  const AimflixAnfragenSeite({super.key});

  @override
  State<AimflixAnfragenSeite> createState() => _AimflixAnfragenSeiteState();
}

class _AimflixAnfragenSeiteState extends State<AimflixAnfragenSeite> with RouteAware {
  final _modelle = <SeerrRequestFilter, SeerrRequestsViewModel>{};
  final _reihen = {
    for (final bereich in _Bereich.values)
      bereich: GlobalKey<LockedFocusRowState<_Eintrag>>(),
  };
  final _fokus = RowFocusCoordinator();
  ModalRoute<dynamic>? _route;
  int _ladevorgang = 0;
  int? _fokusId;
  final _ladeumfang = <SeerrRequestFilter, int>{};
  bool _laedt = true;
  bool _erreichbar = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == null || route == _route) return;
    if (_route != null) _modelleVerwerfen();
    routeLifecycleObserver.unsubscribe(this);
    _route = route;
    routeLifecycleObserver.subscribe(this, route);
  }

  @override
  void didPush() {
    if (aimflixThemeAktiv && _route!.isCurrent) unawaited(_laden());
  }

  @override
  void didPushNext() {
    if (!_laedt) {
      for (final eintrag in _modelle.entries) {
        _ladeumfang[eintrag.key] = eintrag.value.state.requests.length;
      }
    }
    _modelleVerwerfen();
  }

  @override
  void didPopNext() {
    if (aimflixThemeAktiv) {
      setState(() => _laedt = true);
      unawaited(_laden());
    }
  }

  Future<void> _laden() async {
    final vorgang = ++_ladevorgang;
    final fokusId = _fokusId;
    _erreichbar = false;
    try {
      final repo = await GetIt.instance.getAsync<SeerrRepository>();
      if (vorgang != _ladevorgang) return;
      await repo.ensureInitialized();
      if (vorgang != _ladevorgang || !repo.isAvailable) return;
      for (final filter in _Bereich.values.expand((bereich) => bereich.filter)) {
        _modelle[filter] = SeerrRequestsViewModel(repo, _ReihenFilter(filter));
      }
      await Future.wait(_modelle.entries.map((eintrag) async {
        final modell = eintrag.value;
        await modell.load();
        // Beim Zurückkehren auch bereits durchblätterte Karten wieder laden.
        final anzahl = _ladeumfang[eintrag.key] ?? 0;
        while (vorgang == _ladevorgang && modell.state.hasMore &&
            modell.state.requests.length < anzahl) {
          final vorher = modell.state.requests.length;
          await modell.loadMore();
          if (modell.state.requests.length == vorher) break;
        }
      }));
      if (vorgang != _ladevorgang) return;
      _erreichbar = _modelle.values.every((modell) => modell.state.error == null);
      if (!_erreichbar) return;
      // Bei einer vollständig ausgeblendeten Startseite käme der Fokus zu früh.
      final downloadIds = _downloadIds;
      for (final filter in _Bereich.anfragen.filter) {
        final modell = _modelle[filter]!;
        while (modell.state.hasMore && !modell.state.requests.any((r) => _istOffen(r, downloadIds))) {
          final vorher = modell.state.requests.length;
          await modell.loadMore();
          if (vorgang != _ladevorgang) return;
          if (modell.state.requests.length == vorher) break;
        }
      }
      for (final modell in _modelle.values) {
        modell.addListener(_aktualisieren);
      }
    } catch (_) {
      // Auch ein fehlender Proxy oder eine abgelaufene Sitzung landet im Hinweis.
      if (vorgang == _ladevorgang) _erreichbar = false;
    } finally {
      if (vorgang == _ladevorgang) {
        setState(() => _laedt = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (vorgang != _ladevorgang || _route?.isCurrent != true) return;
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
      reihe.requestFocusAt(index);
      Scrollable.ensureVisible(reihe.context, alignment: 0.25);
      return;
    }
    if (ersteReihe != null) {
      ersteReihe.requestFocusAt(0);
    } else {
      NavigationLayout.focusNavbar();
    }
  }

  void _aktualisieren() => setState(() {});

  void _modelleVerwerfen() {
    _ladevorgang++;
    _laedt = true;
    for (final modell in _modelle.values) {
      modell.removeListener(_aktualisieren);
      modell.dispose();
    }
    _modelle.clear();
  }

  @override
  void dispose() {
    routeLifecycleObserver.unsubscribe(this);
    _modelleVerwerfen();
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
      if (!modell.state.hasMore) continue;
      final letzte = liste.lastIndexWhere((eintrag) => eintrag.modell == modell);
      // Eine vollständig ausgeblendete Seite hat keine Karte zum Weiterblättern.
      if (letzte < 0) _mehrLaden(bereich, modell);
      if (letzte >= 0 && letzte + 1 < ende) ende = letzte + 1;
    }
    return liste.take(ende).toList();
  }

  void _mehrLaden(_Bereich bereich, SeerrRequestsViewModel modell) {
    if (!modell.state.hasMore || modell.state.isLoadingMore) return;
    if (bereich == _Bereich.verlauf && modell.state.requests.length >= _verlaufLimit) {
      return;
    }
    // LockedFocusRow meldet Änderungen auch während des Layouts. Die Prüfung
    // im ViewModel verhindert doppelte Abrufe durch Scrollende und Fokus.
    scheduleMicrotask(() {
      if (_modelle[modell.state.filter] == modell) unawaited(modell.loadMore());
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
    if (_laedt) {
      inhalt = const Center(child: CircularProgressIndicator());
    } else if (_erreichbar) {
      inhalt = _inhalt(context);
    } else {
      inhalt = const Center(
        child: Text(
          'Anfragen sind gerade nicht erreichbar.',
          style: TextStyle(color: Colors.white70),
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
    final hoehe = breite * 1.5 + (downloads ? 42 : 20) * skala +
        schrift.scale(20 * skala) * (downloads ? 6 : 4);
    return Padding(
      padding: EdgeInsets.only(bottom: 24 * skala),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 4, height: 24 * skala, color: const Color(0xFFE50914)),
              SizedBox(width: 12 * skala),
              Text(
                bereich.titel,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 26 * skala,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          SizedBox(height: 12 * skala),
          if (liste.isEmpty)
            const Text(
              'Keine offenen Anfragen',
              style: TextStyle(color: Colors.white70),
            )
          else
            NotificationListener<ScrollEndNotification>(
              onNotification: (event) {
                if (event.metrics.extentAfter == 0 && event.metrics.maxScrollExtent > 0) {
                  _mehrLaden(bereich, liste.last.modell);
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
                    _mehrLaden(bereich, liste.last.modell);
                  }
                },
                onRightEdge: () => _mehrLaden(bereich, liste.last.modell),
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
    final text = TextStyle(
      color: Colors.white,
      fontSize: 18 * skala,
      fontWeight: FontWeight.w600,
    );
    final info = TextStyle(color: Colors.white70, fontSize: 15 * skala);
    final ersatz = ColoredBox(
      color: const Color(0xFF252525),
      child: Center(
        child: Text(
          titel,
          textAlign: TextAlign.center,
          style: text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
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
            child: Container(
              foregroundDecoration: BoxDecoration(
                border: Border.all(color: fokus ? Colors.white : Colors.transparent, width: 3),
              ),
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
              style: info.copyWith(color: Colors.white),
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
              SeerrDownloadProgressBar(summary: download, scale: skala, reasonMaxLines: 0)
            else if (state.waitFor(anfrage) case final wait?)
              SeerrArrWaitLabel(wait: wait, scale: skala, showLastSearch: false)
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
