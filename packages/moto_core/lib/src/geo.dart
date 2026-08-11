import 'dart:math' as math;

/// Punkt na kuli. Kolejność pól jak wszędzie w OSM: najpierw szerokość.
class LatLng {
  const LatLng(this.lat, this.lon);

  final double lat;
  final double lon;

  @override
  bool operator ==(Object other) =>
      other is LatLng && other.lat == lat && other.lon == lon;

  @override
  int get hashCode => Object.hash(lat, lon);

  @override
  String toString() => '${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}';

  /// Format, którego oczekuje GraphHopper w parametrze `point`.
  String toPointParam() => '$lat,$lon';
}

/// Prostokąt otaczający. Używany do zapytań R-tree i do dopasowania widoku mapy.
class BBox {
  const BBox(this.minLat, this.minLon, this.maxLat, this.maxLon);

  factory BBox.of(Iterable<LatLng> points) {
    if (points.isEmpty) {
      throw ArgumentError('BBox z pustej listy punktów');
    }
    var minLat = double.infinity, minLon = double.infinity;
    var maxLat = -double.infinity, maxLon = -double.infinity;
    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    return BBox(minLat, minLon, maxLat, maxLon);
  }

  final double minLat;
  final double minLon;
  final double maxLat;
  final double maxLon;

  LatLng get center => LatLng((minLat + maxLat) / 2, (minLon + maxLon) / 2);

  BBox padded(double meters) {
    final dLat = meters / metersPerDegreeLat;
    final dLon = meters / metersPerDegreeLon(center.lat);
    return BBox(minLat - dLat, minLon - dLon, maxLat + dLat, maxLon + dLon);
  }

  bool contains(LatLng p) =>
      p.lat >= minLat && p.lat <= maxLat && p.lon >= minLon && p.lon <= maxLon;
}

const double earthRadiusM = 6371008.8;
const double metersPerDegreeLat = 111132.0;

/// Długość stopnia długości geograficznej kurczy się wraz z szerokością.
/// Pominięcie tego przy 50°N daje 36% błędu — dość, żeby snap pętli
/// wylądował w innej dolinie.
double metersPerDegreeLon(double lat) =>
    metersPerDegreeLat * math.cos(lat * math.pi / 180);

double _rad(double deg) => deg * math.pi / 180;
double _deg(double rad) => rad * 180 / math.pi;

/// Odległość po wielkim kole, w metrach.
double haversine(LatLng a, LatLng b) {
  final p1 = _rad(a.lat);
  final p2 = _rad(b.lat);
  final dp = p2 - p1;
  final dl = _rad(b.lon - a.lon);
  final h = math.sin(dp / 2) * math.sin(dp / 2) +
      math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
  return 2 * earthRadiusM * math.asin(math.min(1, math.sqrt(h)));
}

/// Azymut z [a] do [b] w stopniach, 0 = północ, rosnąco na wschód.
double bearing(LatLng a, LatLng b) {
  final p1 = _rad(a.lat), p2 = _rad(b.lat);
  final dl = _rad(b.lon - a.lon);
  final y = math.sin(dl) * math.cos(p2);
  final x = math.cos(p1) * math.sin(p2) -
      math.sin(p1) * math.cos(p2) * math.cos(dl);
  return (_deg(math.atan2(y, x)) + 360) % 360;
}

/// Punkt oddalony o [distanceM] w azymucie [bearingDeg].
LatLng destination(LatLng from, double distanceM, double bearingDeg) {
  final d = distanceM / earthRadiusM;
  final br = _rad(bearingDeg);
  final p1 = _rad(from.lat), l1 = _rad(from.lon);
  final p2 = math.asin(
      math.sin(p1) * math.cos(d) + math.cos(p1) * math.sin(d) * math.cos(br));
  final l2 = l1 +
      math.atan2(math.sin(br) * math.sin(d) * math.cos(p1),
          math.cos(d) - math.sin(p1) * math.sin(p2));
  // Normalizacja długości do (-180, 180].
  return LatLng(_deg(p2), (_deg(l2) + 540) % 360 - 180);
}

/// Długość polilinii w metrach.
double pathLength(List<LatLng> pts) {
  var sum = 0.0;
  for (var i = 1; i < pts.length; i++) {
    sum += haversine(pts[i - 1], pts[i]);
  }
  return sum;
}

/// Krętość odcinka: linia prosta / droga faktyczna, w (0, 1].
///
/// Ta sama definicja co encoded value `curvature` w GraphHopperze
/// i co `curvature_index.py` w pipelinie. **Im niżej, tym kręciej.**
double curvature(List<LatLng> pts) {
  if (pts.length < 2) return 1.0;
  final len = pathLength(pts);
  if (len <= 0) return 1.0;
  return math.min(1.0, haversine(pts.first, pts.last) / len);
}

/// Najbliższy punkt na odcinku [a]–[b] względem [p], w przybliżeniu płaskim.
/// Na dystansach rzędu kilometrów błąd jest poniżej metra — wystarczająco
/// dla snapowania i dla liczenia odchyłki od trasy w nawigacji.
LatLng closestOnSegment(LatLng p, LatLng a, LatLng b) {
  final mLon = metersPerDegreeLon(p.lat);
  final ax = a.lon * mLon, ay = a.lat * metersPerDegreeLat;
  final bx = b.lon * mLon, by = b.lat * metersPerDegreeLat;
  final px = p.lon * mLon, py = p.lat * metersPerDegreeLat;
  final dx = bx - ax, dy = by - ay;
  final lenSq = dx * dx + dy * dy;
  if (lenSq == 0) return a;
  var t = ((px - ax) * dx + (py - ay) * dy) / lenSq;
  t = t.clamp(0.0, 1.0);
  return LatLng(
    (ay + t * dy) / metersPerDegreeLat,
    (ax + t * dx) / mLon,
  );
}

/// Odległość punktu od polilinii w metrach oraz indeks najbliższego odcinka.
({double distanceM, int segmentIndex, LatLng point}) closestOnPath(
    LatLng p, List<LatLng> path) {
  if (path.isEmpty) {
    throw ArgumentError('pusta ścieżka');
  }
  if (path.length == 1) {
    return (distanceM: haversine(p, path.first), segmentIndex: 0, point: path.first);
  }
  var best = double.infinity;
  var bestIdx = 0;
  var bestPoint = path.first;
  for (var i = 1; i < path.length; i++) {
    final c = closestOnSegment(p, path[i - 1], path[i]);
    final d = haversine(p, c);
    if (d < best) {
      best = d;
      bestIdx = i - 1;
      bestPoint = c;
    }
  }
  return (distanceM: best, segmentIndex: bestIdx, point: bestPoint);
}
