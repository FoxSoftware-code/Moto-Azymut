import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart' as core;

import '../../text/phrases.dart';

import '../tokens.dart';

/// Ikona ostrzeżenia. Kształt niesie rodzaj — przy trasie z dziesięcioma
/// punktami nikt nie czyta podpisów.
IconData hazardIcon(core.HazardKind kind) => switch (kind) {
      core.HazardKind.speedCamera => Icons.photo_camera,
      core.HazardKind.sectionControl => Icons.linear_scale,
      core.HazardKind.redLight => Icons.traffic,
      core.HazardKind.levelCrossing => Icons.train,
      core.HazardKind.sharpCurve => Icons.turn_sharp_right,
      core.HazardKind.dangerousJunction => Icons.dangerous,
      core.HazardKind.animalCrossing => Icons.pets,
      core.HazardKind.looseGravel => Icons.grain,
      core.HazardKind.slippery => Icons.water_drop,
      core.HazardKind.unknown => Icons.warning_amber,
    };

/// Znacznik ostrzeżenia na mapie.
///
/// Jeden widget na oba ekrany: planer stawia go w rozmiarze do dotknięcia
/// (34 dp, z akcją), nawigacja jako kropkę do zerknięcia (28 dp, bez akcji).
/// Wcześniej były to dwie klasy, `_HazardPin` i `_HazardDot`, różniące się
/// wyłącznie rozmiarem ikony.
class HazardMarker extends StatelessWidget {
  const HazardMarker({
    super.key,
    required this.kind,
    this.size = 34,
    this.onTap,
    this.tooltip,
  });

  final core.HazardKind kind;
  final double size;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final marker = DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.hazardSurface,
        shape: BoxShape.circle,
        border: Border.all(color: tokens.hazard, width: 2),
        boxShadow: [BoxShadow(blurRadius: 3, color: tokens.markerShadow)],
      ),
      child: Icon(hazardIcon(kind), size: size * 0.52, color: tokens.hazard),
    );
    if (onTap == null) return marker;
    return Tooltip(
      message: tooltip ?? Phrases.of(context).hazards.label(kind),
      child: GestureDetector(onTap: onTap, child: marker),
    );
  }
}
