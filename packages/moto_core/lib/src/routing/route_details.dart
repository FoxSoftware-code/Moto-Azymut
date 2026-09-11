import '../geo.dart';

/// Nawierzchnia z OSM (`surface` w GraphHopperze).
enum SurfaceBand {
  paved,
  gravel,
  unpaved,
  unknown;

  static SurfaceBand parse(String? raw) {
    final v = (raw ?? '').toLowerCase();
    if (v.isEmpty || v == 'unknown') return SurfaceBand.unknown;
    if (v.contains('paved') ||
        v.contains('asphalt') ||
        v.contains('concrete') ||
        v.contains('paving_stones') ||
        v == 'cobblestone') {
      return SurfaceBand.paved;
    }
    if (v.contains('gravel') ||
        v.contains('compacted') ||
        v.contains('fine_gravel') ||
        v.contains('pebblestone')) {
      return SurfaceBand.gravel;
    }
    if (v.contains('unpaved') ||
        v.contains('dirt') ||
        v.contains('mud') ||
        v.contains('sand') ||
        v.contains('grass')) {
      return SurfaceBand.unpaved;
    }
    return SurfaceBand.unknown;
  }
}

class SurfaceRun {
  const SurfaceRun({required this.points, required this.band});

  final List<LatLng> points;
  final SurfaceBand band;
}

class SpeedLimitRun {
  const SpeedLimitRun({
    required this.fromIndex,
    required this.toIndex,
    required this.limitKmh,
  });

  final int fromIndex;
  final int toIndex;
  final int limitKmh;
}

/// Atrybuty trasy z odpowiedzi silnika — nawierzchnia i limity prędkości.
class RouteDetails {
  const RouteDetails({
    this.surfaceRuns = const [],
    this.speedLimits = const [],
  });

  final List<SurfaceRun> surfaceRuns;
  final List<SpeedLimitRun> speedLimits;

  /// Limit obowiązujący przy danym indeksie geometrii.
  int? speedLimitAt(int pointIndex) {
    for (final run in speedLimits) {
      if (pointIndex >= run.fromIndex && pointIndex <= run.toIndex) {
        return run.limitKmh;
      }
    }
    return null;
  }

  /// Limit przy przejechanym dystansie (metrach od startu).
  int? speedLimitAtDistance(double traveledM, List<double> cumulative) {
    if (cumulative.isEmpty) return null;
    for (var i = cumulative.length - 1; i >= 0; i--) {
      if (cumulative[i] <= traveledM) {
        return speedLimitAt(i);
      }
    }
    return speedLimitAt(0);
  }
}

/// Parsuje `details` z GraphHoppera na odcinki nawierzchni.
List<SurfaceRun> parseSurfaceRuns(Object? details, List<LatLng> pts) {
  final entries = _detailEntries(details, 'surface');
  if (entries.isEmpty || pts.length < 2) return const [];
  return _runsFromEntries(entries, pts, SurfaceBand.parse);
}

List<SpeedLimitRun> parseSpeedLimits(Object? details, List<LatLng> pts) {
  final entries = _detailEntries(details, 'max_speed');
  if (entries.isEmpty || pts.length < 2) return const [];
  final out = <SpeedLimitRun>[];
  for (final e in entries) {
    final from = e.$1.clamp(0, pts.length - 1);
    final to = e.$2.clamp(0, pts.length - 1);
    final raw = e.$3;
    final limit = _parseSpeedKmh(raw);
    if (limit != null && limit > 0 && limit < 200) {
      out.add(SpeedLimitRun(fromIndex: from, toIndex: to, limitKmh: limit));
    }
  }
  return out;
}

RouteDetails parseRouteDetails(Object? details, List<LatLng> pts) => RouteDetails(
      surfaceRuns: parseSurfaceRuns(details, pts),
      speedLimits: parseSpeedLimits(details, pts),
    );

List<(int, int, String)> _detailEntries(Object? details, String key) {
  if (details is! Map) return const [];
  final entries = details[key];
  if (entries is! List) return const [];
  return [
    for (final e in entries)
      if (e is List && e.length >= 3)
        (
          (e[0] as num).toInt(),
          (e[1] as num).toInt(),
          '${e[2]}',
        ),
  ];
}

List<SurfaceRun> _runsFromEntries(
  List<(int, int, String)> entries,
  List<LatLng> pts,
  SurfaceBand Function(String?) bandOf,
) {
  if (entries.isEmpty) return const [];
  final out = <SurfaceRun>[];
  SurfaceBand? current;
  var runStart = entries.first.$1;

  void flush(int to) {
    if (current == null || current == SurfaceBand.unknown) return;
    final from = runStart.clamp(0, pts.length - 1);
    final end = to.clamp(0, pts.length - 1);
    if (end <= from) return;
    out.add(SurfaceRun(
      points: pts.sublist(from, end + 1),
      band: current!,
    ));
  }

  for (final e in entries) {
    final band = bandOf(e.$3);
    if (current != null && band != current) {
      flush(e.$1);
      runStart = e.$1;
    }
    current = band;
  }
  flush(entries.last.$2);
  return out;
}

int? _parseSpeedKmh(String raw) {
  final v = raw.trim().toLowerCase();
  if (v.isEmpty || v == 'unknown') return null;
  final mph = RegExp(r'^(\d+)\s*mph$').firstMatch(v);
  if (mph != null) return ((int.parse(mph.group(1)!) * 1.609).round());
  final kmh = RegExp(r'^(\d+)').firstMatch(v);
  if (kmh != null) return int.tryParse(kmh.group(1)!);
  return null;
}
