import 'package:flutter/material.dart';

import '../ui/widgets/overlay_sheet.dart' show showFocusRestoringDialog;
import 'aimflix_naechste_folge.dart' show AimflixPlayerKnopf;

Future<bool?> aimflixNochDaZeigen(BuildContext context) {
  return showFocusRestoringDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => Dialog(
      backgroundColor: const Color(0xFF141414),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: SizedBox(
        width: 480,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Schaust du noch?',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Die Wiedergabe ist angehalten.',
                style: TextStyle(color: Colors.white70, fontSize: 18),
              ),
              const SizedBox(height: 24),
              Row(children: [
                AimflixPlayerKnopf(
                  text: 'Weiter ansehen',
                  hell: true,
                  autofocus: true,
                  onPressed: () => Navigator.pop(dialogContext, true),
                ),
                const SizedBox(width: 8),
                AimflixPlayerKnopf(
                  text: 'Aufhören',
                  onPressed: () => Navigator.pop(dialogContext, false),
                ),
              ]),
            ],
          ),
        ),
      ),
    ),
  );
}
