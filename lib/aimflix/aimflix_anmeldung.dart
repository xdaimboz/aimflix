import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Roter Schein oben wie auf der aimflix-Anmeldeseite am LG
/// (`radial-gradient(… rgba(229,9,20,.28) 0%, transparent 60%), #000`).
const kAimflixAnmeldungSchein = Color(0x47E50914);

/// Maßstab wie auf der Startseite: 1 entspricht 1920×1080.
double _massstab(Size size) => math.min(size.width / 1920, size.height / 1080);

/// Grund aller Anmeldeseiten bei aimflix: Schwarz, roter Schein oben,
/// AIMFLIX-Schriftzug oben links an der Linie der Leiste.
class AimflixAnmeldungGrund extends StatelessWidget {
  const AimflixAnmeldungGrund({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = _massstab(MediaQuery.sizeOf(context));
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              key: ValueKey('aimflix-anmeldung-schein'),
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment.topCenter,
                  radius: 1.4,
                  colors: [kAimflixAnmeldungSchein, Color(0x00E50914)],
                  stops: [0, .6],
                ),
              ),
            ),
          ),
          Positioned.fill(child: SafeArea(child: child)),
          Positioned(
            left: 64 * s,
            top: 48 * s,
            height: 62 * s,
            child: Image.asset(
              'assets/images/logo_and_text.png',
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
              semanticLabel: 'AIMFLIX',
            ),
          ),
        ],
      ),
    );
  }
}

/// Die Anmeldebox wie am LG: dunkel durchscheinend, Radius 6, großzügiger Rand.
/// Den Kopf (Moonfins Logo über der Box) ersetzt der Schriftzug oben links.
class AimflixAnmeldungBox extends StatelessWidget {
  const AimflixAnmeldungBox({
    super.key,
    required this.maxWidth,
    required this.child,
    this.footer,
  });

  final double maxWidth;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return AimflixAnmeldungGrund(
      child: Align(
        alignment: const Alignment(0, -0.2),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  key: const ValueKey('aimflix-anmeldung-box'),
                  decoration: BoxDecoration(
                    color: const Color(0xBF000000),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.fromLTRB(40, 32, 40, 28),
                  child: child,
                ),
                ?footer,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
