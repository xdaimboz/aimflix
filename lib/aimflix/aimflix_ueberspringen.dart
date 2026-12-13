import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models/media_segment.dart';

String aimflixUeberspringenText(MediaSegmentType typ) => switch (typ) {
  MediaSegmentType.intro => 'Intro überspringen',
  MediaSegmentType.recap => 'Rückblick überspringen',
  MediaSegmentType.preview => 'Vorschau überspringen',
  MediaSegmentType.commercial => 'Werbung überspringen',
  MediaSegmentType.outro => 'Abspann überspringen',
  MediaSegmentType.unknown => 'Überspringen',
};

class AimflixUeberspringenKnopf extends StatelessWidget {
  const AimflixUeberspringenKnopf({
    super.key,
    required this.segment,
    required this.onSkip,
    this.focusNode,
    this.bottomInset = 150,
    this.rightInset = 24,
  });

  final MediaSegment segment;
  final VoidCallback onSkip;
  final FocusNode? focusNode;
  final double bottomInset;
  final double rightInset;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: rightInset,
      bottom: bottomInset,
      child: Focus(
        focusNode: focusNode,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.select ||
                  event.logicalKey == LogicalKeyboardKey.enter)) {
            onSkip();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Semantics(
          button: true,
          child: GestureDetector(
            onTap: onSkip,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.skip_next_rounded, color: Colors.black),
                  const SizedBox(width: 8),
                  Text(
                    aimflixUeberspringenText(segment.type),
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
