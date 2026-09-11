import 'dart:math' as math;

import '../geo.dart';

/// Prostokątna strefa zakazu wokół odcinka trasy.
///
/// GraphHopper przyjmuje ją w `custom_model.areas` i regułę
/// `in_<id> → multiply_by: 0`. Działa tylko z silnikiem online.
class BlockedArea {
  const BlockedArea({
    required this.id,
    required this.polygon,
  });

  final String id;

  /// Wierzchołki zamkniętego wielokąta (pierwszy == ostatni).
  final List<LatLng> polygon;

  /// Mały prostokąt wokół odcinka trasy — wystarczy, żeby wymusić objazd.
  factory BlockedArea.fromSegment(LatLng a, LatLng b, {String? id, double widthM = 120}) {
    final br = bearing(a, b);
    final perp = (br + 90) % 360;
    final mid = LatLng((a.lat + b.lat) / 2, (a.lon + b.lon) / 2);
    final half = widthM / 2;
    final p1 = destination(a, half, perp);
    final p2 = destination(a, half, (perp + 180) % 360);
    final p3 = destination(b, half, (perp + 180) % 360);
    final p4 = destination(b, half, perp);
    return BlockedArea(
      id: id ?? 'block_${mid.lat.toStringAsFixed(4)}_${mid.lon.toStringAsFixed(4)}',
      polygon: [p1, p2, p3, p4, p1],
    );
  }

  /// Fragment custom modelu GraphHoppera.
  Map<String, Object?> toGraphHopperArea() => {
        'type': 'Polygon',
        'coordinates': [
          [for (final p in polygon) [p.lon, p.lat]],
        ],
      };

  static Map<String, Object?> mergeIntoModel(
    Map<String, Object?> baseModel,
    List<BlockedArea> areas,
  ) {
    if (areas.isEmpty) return baseModel;
    final model = Map<String, Object?>.of(baseModel);
    final ghAreas = Map<String, Object?>.of(
      (model['areas'] as Map?)?.cast<String, Object?>() ?? {},
    );
    final priority = <Object?>[
      ...?((model['priority'] as List?)?.cast<Object?>()),
      for (final area in areas)
        {'if': 'in_${area.id}', 'multiply_by': '0'},
    ];
    for (final area in areas) {
      ghAreas[area.id] = area.toGraphHopperArea();
    }
    model['areas'] = ghAreas;
    model['priority'] = priority;
    return model;
  }
}

/// Najbliższy odcinek polilinii do punktu — do blokady po tapnięciu trasy.
({int segmentIndex, LatLng nearest, double distanceM}) nearestSegment(
  LatLng tap,
  List<LatLng> points,
) {
  if (points.length < 2) {
    return (segmentIndex: 0, nearest: tap, distanceM: double.infinity);
  }
  var bestI = 0;
  var bestD = double.infinity;
  LatLng bestP = points.first;
  for (var i = 0; i < points.length - 1; i++) {
    final hit = closestOnPath(tap, [points[i], points[i + 1]]);
    if (hit.distanceM < bestD) {
      bestD = hit.distanceM;
      bestI = i;
      bestP = hit.point;
    }
  }
  return (segmentIndex: bestI, nearest: bestP, distanceM: bestD);
}
