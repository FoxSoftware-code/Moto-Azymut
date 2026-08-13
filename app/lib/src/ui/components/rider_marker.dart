import 'package:flutter/material.dart';

import '../tokens.dart';

/// Kolor uczestnika — ten sam na mapie planera, na mapie jazdy i na liście.
///
/// Wyliczany z identyfikatora, a nie przydzielany po kolei: kolejność
/// uczestników zmienia się przy każdym wygaszeniu i dołączeniu, a kolega,
/// który zmienia kolor po zjechaniu do tunelu, jest gorszy niż brak kolorów.
/// Paleta jest krótka i celowo dobrana pod jasną mapę — to znaczniki mają
/// odcinać się od kafli, a nie tworzyć tęczę.
Color riderColor(String riderId) {
  const paleta = [
    Color(0xFF1E88E5),
    Color(0xFF8E24AA),
    Color(0xFF00897B),
    Color(0xFFD81B60),
    Color(0xFF5E35B1),
    Color(0xFF00838F),
  ];
  var hash = 0;
  for (final unit in riderId.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return paleta[hash % paleta.length];
}

/// Znacznik uczestnika grupy na mapie.
///
/// Etykieta jest **w** znaczniku, a nie obok: przez przyłbicę czyta się dwa
/// znaki na kolorze, a nie dymek z podpisem. Strzałka pokazuje kurs, o ile
/// GPS go podał — bez niej kropka nie mówi, czy kolega jedzie w tę samą
/// stronę, czy właśnie zawrócił.
class RiderMarker extends StatelessWidget {
  const RiderMarker({
    super.key,
    required this.riderId,
    required this.label,
    this.headingDeg,
    this.stale = false,
  });

  final String riderId;
  final String label;
  final double? headingDeg;

  /// Pozycja jest za stara, żeby coś znaczyła. Znacznik **zostaje** — „tu go
  /// ostatnio widziano" to lepsza informacja niż zniknięcie z mapy — ale
  /// gaśnie, żeby nikt nie brał go za pozycję bieżącą.
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final base = riderColor(riderId);
    final color = stale ? base.withValues(alpha: 0.45) : base;
    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (headingDeg != null && !stale)
            Transform.rotate(
              angle: headingDeg! * 3.1415926535 / 180,
              child: Align(
                alignment: Alignment.topCenter,
                child: Icon(Icons.arrow_drop_up, size: 22, color: color),
              ),
            ),
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: context.tokens.onMapSurface, width: 2),
              boxShadow: [
                BoxShadow(
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                  color: context.tokens.markerShadow.withValues(alpha: 0.3),
                ),
              ],
            ),
            child: Center(
              child: Text(
                label.length <= 2 ? label : label.substring(0, 2),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
