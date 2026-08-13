import 'package:flutter/material.dart';

import '../tokens.dart';

/// Tarcza ograniczenia prędkości (znak B-33).
///
/// Rysowana, a nie pisana — czerwone kółko czyta się bez czytania. Kolory
/// idą z tokenów, ale są tam **stałe**: to znak drogowy, a nie element
/// marki, więc nie zmienia się razem z paletą ani z motywem nocnym.
///
/// Jeden widget zamiast dwóch niemal identycznych (arkusz ostrzeżenia
/// w planerze i pas ostrzeżeń w nawigacji) — różnica była tylko w rozmiarze.
class SpeedLimitSign extends StatelessWidget {
  const SpeedLimitSign({super.key, required this.kmh, this.size = 40});

  final int kmh;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tokens.speedLimitFace,
        shape: BoxShape.circle,
        border: Border.all(color: tokens.speedLimitRing, width: size * 0.1),
      ),
      child: Text(
        '$kmh',
        style: TextStyle(
          color: tokens.speedLimitInk,
          fontWeight: FontWeight.bold,
          fontSize: size * 0.4,
        ),
      ),
    );
  }
}
