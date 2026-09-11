import 'geo.dart';
import 'hazards/hazards.dart';
import 'ai/poi_source.dart';

/// POI w promieniu trasy — np. stacja paliw przed końcem zasięgu baku.
class PoiOnRoute {
  const PoiOnRoute({
    required this.poi,
    required this.distanceAlongM,
    required this.detourM,
  });

  final Poi poi;
  final double distanceAlongM;
  final double detourM;
}

/// POI wzdłuż trasy, posortowane po dystansie od startu.
List<PoiOnRoute> poisAlongRoute(
  List<LatLng> routePoints,
  List<Poi> candidates, {
  double maxDetourM = 2000,
}) {
  if (routePoints.length < 2 || candidates.isEmpty) return const [];
  final cumulative = List<double>.filled(routePoints.length, 0);
  for (var i = 1; i < routePoints.length; i++) {
    cumulative[i] =
        cumulative[i - 1] + haversine(routePoints[i - 1], routePoints[i]);
  }

  final out = <PoiOnRoute>[];
  for (final poi in candidates) {
    final hit = closestOnPath(poi.position, routePoints);
    if (hit.distanceM > maxDetourM) continue;
    out.add(PoiOnRoute(
      poi: poi,
      distanceAlongM: _distanceAt(cumulative, hit.segmentIndex, hit.point, routePoints),
      detourM: hit.distanceM,
    ));
  }
  out.sort((a, b) => a.distanceAlongM.compareTo(b.distanceAlongM));
  return out;
}

double _distanceAt(
  List<double> cumulative,
  int segmentIndex,
  LatLng point,
  List<LatLng> points,
) {
  if (segmentIndex >= points.length - 1) return cumulative.last;
  final segStart = cumulative[segmentIndex];
  final segLen = haversine(points[segmentIndex], points[segmentIndex + 1]);
  if (segLen <= 0) return segStart;
  final along = haversine(points[segmentIndex], point);
  return segStart + along.clamp(0, segLen);
}

/// Ostatnia stacja paliw przed limitem zasięgu od [fromDistanceM].
PoiOnRoute? lastFuelBefore(
  List<PoiOnRoute> along,
  double fromDistanceM,
  double rangeM,
) {
  PoiOnRoute? best;
  for (final hit in along) {
    if (hit.poi.category != 'paliwo') continue;
    if (hit.distanceAlongM < fromDistanceM) continue;
    if (hit.distanceAlongM > fromDistanceM + rangeM) break;
    best = hit;
  }
  return best;
}
