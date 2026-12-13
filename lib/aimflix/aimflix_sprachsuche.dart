import 'package:flutter/material.dart';

bool aimflixStillesEnde({
  required bool warAmZuhoeren,
  required bool hoertZu,
  required bool ergebnisKam,
  required bool fehlerKam,
}) => warAmZuhoeren && !hoertZu && !ergebnisKam && !fehlerKam;

class AimflixZuhoerHinweis extends StatefulWidget {
  const AimflixZuhoerHinweis({super.key});

  @override
  State<AimflixZuhoerHinweis> createState() => _AimflixZuhoerHinweisState();
}

class _AimflixZuhoerHinweisState extends State<AimflixZuhoerHinweis>
    with SingleTickerProviderStateMixin {
  late final _puls = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  late final _deckkraft = _puls.drive(Tween(begin: 1.0, end: 0.3));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _puls.reset();
    } else if (!_puls.isAnimating) {
      _puls.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _puls.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: _deckkraft,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: Color(0xFFE50914),
                shape: BoxShape.circle,
              ),
              child: SizedBox.square(dimension: 12),
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'Sprich jetzt …',
            style: TextStyle(color: Colors.white, fontSize: 20),
          ),
        ],
      ),
    );
  }
}
