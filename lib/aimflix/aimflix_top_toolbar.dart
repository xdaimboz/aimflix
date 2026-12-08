part of '../ui/widgets/top_toolbar.dart';

/// Seiten mit großem Bild oben (Sammlungen): Die Leiste liegt wie auf Home
/// durchsichtig über dem Bild, auch beim Scrollen.
Widget aimflixLeisteUeberBild({required bool aktiv, required Widget child}) =>
    aimflixThemeAktiv && aktiv ? _AimflixUeberBild(child: child) : child;

/// Blendet Inhalte oben bis [bis] aus und lässt sie über [weich] Pixel weich
/// einlaufen, damit unter der durchsichtigen Leiste nichts durch die Schrift läuft.
Widget aimflixObenAusblenden({required double bis, double weich = 48, required Widget child}) =>
    bis + weich <= 0 ? child : ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: const [Color(0x00000000), Color(0xFF000000)],
        stops: [
          (bis / r.height).clamp(0.0, 1.0),
          ((bis + weich) / r.height).clamp(0.0, 1.0),
        ],
      ).createShader(r),
      child: child,
    );

/// Startseite: Erst wenn die Reihen gescrollt sind, laufen sie unter der Leiste aus,
/// oben bleibt das Banner hinter der Leiste ganz sichtbar.
Widget aimflixReihenVerlauf(ValueListenable<bool> oben) => Positioned(
  top: 0, left: 0, right: 0,
  child: ValueListenableBuilder<bool>(
    valueListenable: oben,
    builder: (context, amAnfang, _) {
      if (amAnfang) return const SizedBox.shrink();
      final bis = TopToolbar.baseHeightFor(context) - 30;
      final farbe = AppColorScheme.background;
      return IgnorePointer(child: Container(
        height: bis + 48,
        decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: [farbe, farbe.withValues(alpha: 0)],
          stops: [bis / (bis + 48), 1],
        )),
      ));
    },
  ),
);

class _AimflixUeberBild extends InheritedWidget {
  const _AimflixUeberBild({required super.child});

  static bool aktiv(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_AimflixUeberBild>() != null;

  @override
  bool updateShouldNotify(_AimflixUeberBild oldWidget) => false;
}

/// Bei oben fixierter Navigation reserviert NavigationLayout selbst nur die
/// Musikzeile. Eigenständige Seiten brauchen zusätzlich Platz für die Leiste.
GoRouterWidgetBuilder aimflixSeitenBuilder({
  required GoRouterWidgetBuilder builder,
  WidgetBuilder? aimflixBuilder,
  bool Function(GoRouterState)? moonfinVerwenden,
}) {
  return (context, state) {
    if (!aimflixThemeAktiv) return builder(context, state);
    if (moonfinVerwenden?.call(state) == true) return builder(context, state);
    final page = aimflixBuilder?.call(context) ?? builder(context, state);
    final prefs = GetIt.instance<UserPreferences>();
    return NavigationLayout(
      activeRoute: switch (state.fullPath) {
        Destinations.allFavorites => Destinations.allFavorites,
        Destinations.seerrRequests => Destinations.seerrRequests,
        _ => state.uri.toString(),
      },
      pinTopToolbar: true,
      child: ListenableBuilder(
        listenable: prefs,
        child: page,
        builder: (context, child) {
          final position = NavigationLayout.sanitizeNavbarPosition(
            prefs.get(UserPreferences.navbarPosition),
          );
          if (position != NavbarPosition.top) return child!;
          return SafeArea(
            left: false,
            right: false,
            bottom: false,
            child: Padding(
              padding: EdgeInsets.only(top: TopToolbar.baseHeightFor(context)),
              child: child,
            ),
          );
        },
      ),
    );
  };
}

extension on _TopToolbarState {
  bool _aimflixLibraryChanged(AggregatedLibrary a, AggregatedLibrary b) =>
      a.serverId != b.serverId ||
      a.collectionType != b.collectionType ||
      a.name != b.name;

  Widget _aimflixRow(double height) {
    return SizedBox(
      height: height,
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (_, event) {
            final key = event.logicalKey;
            if (!event.isActionable || !(key.isLeftKey || key.isRightKey)) {
              return KeyEventResult.ignored;
            }
            // Ein abgeschnittener Textpunkt kann auf dem Bildschirm dieselbe
            // x-Position wie die Werkzeuge haben. Die explizite Reihenfolge
            // gilt auch für später geladene Bibliotheken.
            final forward = key.isRightKey ==
                (Directionality.of(context) == TextDirection.ltr);
            final current = FocusManager.instance.primaryFocus;
            if (forward && current != _settingsFocus) current?.nextFocus();
            if (!forward && current != _homeFocus) current?.previousFocus();
            return KeyEventResult.handled;
          },
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                SizedBox(
                  width: math.min(120.0, constraints.maxWidth * 0.15),
                  child: _buildStart(),
                ),
                const SizedBox(width: 8),
                Expanded(child: _buildCenter()),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.44,
                  ),
                  child: FittedBox(fit: BoxFit.scaleDown, child: _buildEnd()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _aimflixStart() {
    // Linke Kante des Schriftzugs auf der Linie des Startseiten-Banners (64 * s),
    // wie aimflix am LG; die Leiste selbst ist um hPad eingerückt.
    final size = MediaQuery.sizeOf(context);
    final s = math.min(size.width / 1920, size.height / 1080);
    final hPad = PlatformDetection.useLeanbackUi
        ? _kOverscanH
        : PlatformDetection.useMobileUi
        ? 12.0
        : 32.0;
    return Transform.translate(
      offset: Offset(64 * s - hPad, 0),
      child: Image.asset(
        'assets/images/logo_and_text.png',
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        semanticLabel: 'AIMFLIX',
      ),
    );
  }

  AggregatedLibrary? _aimflixActiveLibrary(List<AggregatedLibrary> libraries) {
    final active = Uri.tryParse(widget.activeRoute ?? '');
    if (active == null) return null;
    var server = active.queryParameters['serverId'];
    final matches = libraries.where((lib) {
      final route = libraryRoute(lib.id, lib.collectionType, lib.name);
      return Uri.parse(route).path == active.path &&
          (server == null || server == lib.serverId);
    }).toList();
    if (matches.length <= 1) return matches.firstOrNull;
    // Ein Link ohne Server-ID öffnet die Bibliothek auf dem aktiven Server.
    if (server == null && GetIt.instance.isRegistered<MediaServerClient>()) {
      server = GetIt.instance<MediaServerClientFactory>().serverIdOf(
        GetIt.instance<MediaServerClient>(),
      );
    }
    return matches.where((lib) => lib.serverId == server).firstOrNull;
  }

  // Kindermodus ohne Bibliotheken wie bei Moonfin; Live-TV bleibt drin, weil
  // die aimflix-Leiste keinen eigenen Live-TV-Knopf hat.
  List<AggregatedLibrary> get _aimflixLibraries =>
      _kidsMode ? const [] : librariesForNav(_libraries, false);

  bool get _aimflixAufLeistenziel =>
      _aimflixActiveLibrary(_aimflixLibraries) != null ||
      _isActive(Destinations.allFavorites) ||
      _isActive(Destinations.search) ||
      _isActive(Destinations.seerrRequests);

  // Von einem Leistenziel zum nächsten ersetzen statt stapeln: Zurück führt
  // wie am LG zur Startseite, und alte Raster bleiben nicht im Speicher.
  void _aimflixNavigate(String route) {
    if (_isActive(route)) return;
    if (_aimflixAufLeistenziel && !PlatformDetection.isWeb) {
      GoRouter.of(context).pushReplacement(route);
    } else {
      context.navigateTopLevel(route);
    }
  }

  Widget _aimflixCenter() {
    final libraries = _aimflixLibraries;
    final activeLibrary = _aimflixActiveLibrary(libraries);
    var order = 0.0;
    final showSeerr = !_kidsMode &&
        _prefs.get(UserPreferences.showSeerrButton) &&
        GetIt.instance<PluginSyncService>().seerrAvailable;
    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _AimflixButton(
              label: 'Startseite',
              order: order++,
              focusNode: _homeFocus,
              active: _isActive(Destinations.home),
              onPressed: () {
                if (_isActive(Destinations.home)) {
                  homeRefreshBus.request(newMediaBar: true);
                  return;
                }
                homeRefreshBus.requestAfterNavigation();
                context.go(Destinations.home);
              },
            ),
            for (final lib in libraries)
              _AimflixButton(
                key: ValueKey((lib.serverId, lib.id)),
                label: lib.name,
                order: order++,
                active: identical(lib, activeLibrary),
                onPressed: identical(lib, activeLibrary)
                    ? () {}
                    : () => _aimflixNavigate(
                        libraryRoute(
                          lib.id,
                          lib.collectionType,
                          lib.name,
                          serverId: lib.serverId,
                        ),
                      ),
              ),
            _AimflixButton(
              label: 'Favoriten',
              order: order++,
              active: _isActive(Destinations.allFavorites),
              onPressed: () => _aimflixNavigate(Destinations.allFavorites),
            ),
            if (showSeerr)
              _AimflixButton(
                label: 'Anfragen',
                order: order,
                active: _isActive(Destinations.seerrRequests),
                onPressed: () => _aimflixNavigate(Destinations.seerrRequests),
              ),
          ],
        ),
      ),
    );
  }

  Widget _aimflixEnd() {
    final searchOrder = (_aimflixLibraries.length + 3).toDouble();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _AimflixButton(
          label: 'Suche',
          order: searchOrder,
          active: _isActive(Destinations.search),
          icon: Icons.search_rounded,
          onPressed: () => _aimflixNavigate(Destinations.search),
        ),
        _AimflixButton(
          label: 'Profil',
          order: searchOrder + 1,
          focusNode: _avatarFocus,
          onPressed: _showUserMenu,
          child: ClipOval(
            child: SizedBox.square(
              dimension: 28,
              child: ColoredBox(
                color: aimflixThemeSpec.colors.background,
                child: UserAvatarImage(
                  url: _userImageUrl,
                  size: 28,
                  fallback: _avatarFallback(),
                ),
              ),
            ),
          ),
        ),
        _AimflixButton(
          label: 'Einstellungen',
          order: searchOrder + 2,
          icon: Icons.settings_rounded,
          focusNode: _settingsFocus,
          onPressed: () async {
            await SettingsPanel.open(context, const SettingsSidePanel());
            if (mounted) _settingsFocus.requestFocus();
          },
        ),
        const SizedBox(width: 8),
        _buildClock(),
      ],
    );
  }
}

class _AimflixButton extends StatelessWidget {
  const _AimflixButton({
    super.key,
    required this.label,
    required this.order,
    required this.onPressed,
    this.focusNode,
    this.active = false,
    this.icon,
    this.child,
  });

  final String label;
  final double order;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final bool active;
  final IconData? icon;
  final Widget? child;

  bool get _textButton => icon == null && child == null;

  @override
  Widget build(BuildContext context) {
    return FocusTraversalOrder(
      order: NumericFocusOrder(order),
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        excludeSemantics: true,
        onTap: onPressed,
        child: Focus(
          focusNode: focusNode,
          // Nach dem Sprung aus dem Seiteninhalt muss Startseite sichtbar sein.
          onFocusChange: focusNode != null && _textButton
              ? (focused) {
                  if (focused) Scrollable.ensureVisible(context);
                }
              : null,
          onKeyEvent: (_, event) {
            if (!isActivateKey(event)) return KeyEventResult.ignored;
            onPressed();
            return KeyEventResult.handled;
          },
          child: Builder(builder: _buildPill),
        ),
      ),
    );
  }

  Widget _buildPill(BuildContext context) {
    final focused = Focus.of(context).hasPrimaryFocus;
    final foreground = focused
        ? Colors.black
        : active ? Colors.white : Colors.white70;
    final background = focused
        ? Colors.white
        : active ? const Color(0x33FFFFFF) : Colors.transparent;

    final content = child ??
        (icon != null
            ? Icon(icon, size: 24, color: foreground)
            : Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ));
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          height: 38,
          constraints: const BoxConstraints(maxWidth: 180),
          padding: EdgeInsets.symmetric(horizontal: _textButton ? 12 : 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: background,
          ),
          child: Center(widthFactor: 1, child: content),
        ),
      ),
    );
  }
}
