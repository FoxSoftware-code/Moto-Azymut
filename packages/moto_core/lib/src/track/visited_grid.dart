import 'dart:math' as math;

import '../geo.dart';

/// Komórka siatki ~2 km — klucz do zbioru odwiedzonych pól.
typedef GridCell = ({int latIdx, int lonIdx});

/// Siatka odwiedzonych rejonów dla mapy Odkrywcy.
///
/// Komórki liczone w przybliżeniu metrycznym (~2 km). Przy zapisie śladu
/// stemplujemy korytarz wokół polilinii, żeby „odwiedzone” nie było cienką
/// kreską na mapie.
class VisitedGrid {
  VisitedGrid({
    this.cellSizeM = 2000,
    this.corridorM = 1000,
  });

  final double cellSizeM;
  final double corridorM;

  final Set<String> _visited = {};

  Set<String> get visitedKeys => Set.unmodifiable(_visited);

  bool get isEmpty => _visited.isEmpty;

  void clear() => _visited.clear();

  void merge(VisitedGrid other) => _visited.addAll(other._visited);

  String _key(int latIdx, int lonIdx) => '$latIdx:$lonIdx';

  GridCell _cell(LatLng p) {
    final latIdx = (p.lat * metersPerDegreeLat / cellSizeM).floor();
    final lonIdx =
        (p.lon * metersPerDegreeLon(p.lat) / cellSizeM).floor();
    return (latIdx: latIdx, lonIdx: lonIdx);
  }

  /// Oznacza komórki wzdłuż śladu z buforem [corridorM].
  void stamp(List<LatLng> points, {double? corridorM}) {
    if (points.isEmpty) return;
    final half = ((corridorM ?? this.corridorM) / cellSizeM).ceil().clamp(1, 8);
    if (points.length == 1) {
      _stampAround(points.first, half);
      return;
    }
    for (var i = 0; i < points.length - 1; i++) {
      _stampSegment(points[i], points[i + 1], half);
    }
  }

  void _stampAround(LatLng p, int radius) {
    final c = _cell(p);
    for (var dLat = -radius; dLat <= radius; dLat++) {
      for (var dLon = -radius; dLon <= radius; dLon++) {
        _visited.add(_key(c.latIdx + dLat, c.lonIdx + dLon));
      }
    }
  }

  void _stampSegment(LatLng a, LatLng b, int radius) {
    final len = haversine(a, b);
    final steps = math.max(1, (len / (cellSizeM / 2)).ceil());
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final p = LatLng(
        a.lat + (b.lat - a.lat) * t,
        a.lon + (b.lon - a.lon) * t,
      );
      _stampAround(p, radius);
    }
  }

  bool isVisited(GridCell cell) =>
      _visited.contains(_key(cell.latIdx, cell.lonIdx));

  /// Prostokąty komórek w [viewport]. [visitedOnly] albo nieodwiedzone (mgła).
  List<BBox> cellsIn(BBox viewport, {required bool visitedOnly}) {
    final min = _cell(LatLng(viewport.minLat, viewport.minLon));
    final max = _cell(LatLng(viewport.maxLat, viewport.maxLon));
    final out = <BBox>[];
    for (var lat = min.latIdx; lat <= max.latIdx; lat++) {
      for (var lon = min.lonIdx; lon <= max.lonIdx; lon++) {
        final hit = _visited.contains(_key(lat, lon));
        if (hit != visitedOnly) continue;
        out.add(_cellBounds(lat, lon));
      }
    }
    return out;
  }

  BBox _cellBounds(int latIdx, int lonIdx) {
    final minLat = latIdx * cellSizeM / metersPerDegreeLat;
    final maxLat = (latIdx + 1) * cellSizeM / metersPerDegreeLat;
    final midLat = (minLat + maxLat) / 2;
    final mLon = metersPerDegreeLon(midLat);
    final minLon = lonIdx * cellSizeM / mLon;
    final maxLon = (lonIdx + 1) * cellSizeM / mLon;
    return BBox(minLat, minLon, maxLat, maxLon);
  }

  List<Object?> toJsonList() => _visited.toList()..sort();

  void loadJsonList(List<Object?> keys) {
    _visited
      ..clear()
      ..addAll(keys.whereType<String>());
  }
}
