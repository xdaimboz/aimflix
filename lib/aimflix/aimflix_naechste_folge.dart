import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/models/aggregated_item.dart';
import '../ui/widgets/offline_aware_image.dart';

class AimflixNaechsteFolgeKarte extends StatefulWidget {
  const AimflixNaechsteFolgeKarte({
    super.key,
    required this.nextItem,
    this.imageUrl,
    required this.timeoutMs,
    required this.onPlayNext,
    required this.onDismiss,
    this.onTimeout,
    this.focusNode,
    this.dismissFocusNode,
  });

  final AggregatedItem nextItem;
  final String? imageUrl;
  final int timeoutMs;
  final VoidCallback onPlayNext;
  final VoidCallback onDismiss;
  final VoidCallback? onTimeout;
  final FocusNode? focusNode;
  final FocusNode? dismissFocusNode;

  @override
  State<AimflixNaechsteFolgeKarte> createState() => _KartenState();
}

class _KartenState extends State<AimflixNaechsteFolgeKarte>
    with SingleTickerProviderStateMixin {
  late final AnimationController _zeit;
  bool get _automatisch => widget.timeoutMs > 0 && widget.onTimeout != null;

  @override
  void initState() {
    super.initState();
    _zeit = AnimationController(
      vsync: this,
      animationBehavior: AnimationBehavior.preserve,
    )..addListener(_pruefeZeit);
    _start();
  }

  void _pruefeZeit() {
    if (_zeit.value == 1) {
      _zeit.stop();
      widget.onTimeout?.call();
    }
  }

  void _start() {
    _zeit.reset();
    if (_automatisch) {
      _zeit.duration = Duration(milliseconds: widget.timeoutMs);
      _zeit.forward();
    }
  }

  @override
  void didUpdateWidget(AimflixNaechsteFolgeKarte oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.nextItem.id != oldWidget.nextItem.id) {
      _start();
    } else if (!_automatisch) {
      _zeit.stop();
    }
  }

  @override
  void dispose() {
    _zeit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.nextItem;
    final titel = item.parentIndexNumber != null && item.indexNumber != null
        ? 'S${item.parentIndexNumber}:F${item.indexNumber} · ${item.name}'
        : item.name;
    return Positioned(
      right: 24,
      bottom: 120,
      width: 400,
      child: Material(
        color: const Color(0xFF141414),
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.imageUrl != null)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: OfflineAwareImage(
                  imageUrl: widget.imageUrl!,
                  fit: BoxFit.cover,
                ),
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                'Nächste Folge',
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                titel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                AimflixPlayerKnopf(
                  text: 'Nächste Folge',
                  hell: true,
                  focusNode: widget.focusNode,
                  fortschritt: _automatisch ? _zeit : null,
                  onPressed: () {
                    _zeit.stop();
                    widget.onPlayNext();
                  },
                ),
                const SizedBox(width: 8),
                AimflixPlayerKnopf(
                  text: 'Abspann ansehen',
                  focusNode: widget.dismissFocusNode,
                  onPressed: () {
                    _zeit.stop();
                    widget.onDismiss();
                  },
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class AimflixPlayerKnopf extends StatelessWidget {
  const AimflixPlayerKnopf({
    super.key,
    required this.text,
    required this.onPressed,
    this.focusNode,
    this.autofocus = false,
    this.hell = false,
    this.fortschritt,
  });

  final String text;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool hell;
  final Animation<double>? fortschritt;

  @override
  Widget build(BuildContext context) {
    final inhalt = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: ColoredBox(
        color: hell ? Colors.white : const Color(0xFF333333),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (fortschritt != null)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: fortschritt!,
                  builder: (_, child) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: fortschritt!.value,
                    child: child,
                  ),
                  child: const ColoredBox(color: Color(0xFFD0D0D0)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: hell ? Colors.black : Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Expanded(
      child: Focus(
        focusNode: focusNode,
        autofocus: autofocus,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.select ||
                  event.logicalKey == LogicalKeyboardKey.enter)) {
            onPressed();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Builder(builder: (context) {
          final fokus = Focus.of(context).hasFocus;
          return Semantics(
            button: true,
            child: GestureDetector(
              onTap: onPressed,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: fokus ? Colors.white : Colors.transparent,
                    width: 3,
                  ),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: inhalt,
              ),
            ),
          );
        }),
      ),
    );
  }
}
