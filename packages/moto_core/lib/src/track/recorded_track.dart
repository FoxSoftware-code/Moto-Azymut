import '../geo.dart';

/// Punkt nagranego śladu z opcjonalnym czasem próbkowania.
class TrackPoint {
  const TrackPoint({required this.position, this.time});

  final LatLng position;
  final DateTime? time;

  Map<String, Object?> toJson() => {
        'lat': position.lat,
        'lon': position.lon,
        if (time != null) 't': time!.toUtc().toIso8601String(),
      };

  factory TrackPoint.fromJson(Map<String, dynamic> json) => TrackPoint(
        position: LatLng(
          (json['lat'] as num).toDouble(),
          (json['lon'] as num).toDouble(),
        ),
        time: json['t'] is String ? DateTime.tryParse(json['t'] as String) : null,
      );
}

/// Faktycznie przejechany ślad — tylko lokalnie na telefonie.
class RecordedTrack {
  const RecordedTrack({
    required this.id,
    required this.name,
    required this.startedAt,
    required this.endedAt,
    required this.points,
    this.distanceM,
  });

  final String id;
  final String name;
  final DateTime startedAt;
  final DateTime endedAt;
  final List<TrackPoint> points;

  /// Zapisane albo policzone z geometrii.
  final double? distanceM;

  List<LatLng> get positions => [for (final p in points) p.position];

  double get computedDistanceM =>
      distanceM ?? (points.length < 2 ? 0 : pathLength(positions));

  int get durationS => endedAt.difference(startedAt).inSeconds.clamp(0, 86400 * 7);

  Map<String, Object?> toIndexJson() => {
        'id': id,
        'name': name,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'endedAt': endedAt.toUtc().toIso8601String(),
        'distanceM': computedDistanceM.round(),
        'pointCount': points.length,
      };

  Map<String, Object?> toPointsJson() => {
        'version': 1,
        'id': id,
        'points': [for (final p in points) p.toJson()],
      };

  factory RecordedTrack.fromParts({
    required Map<String, dynamic> index,
    required List<TrackPoint> points,
  }) {
    return RecordedTrack(
      id: index['id'] as String? ?? '',
      name: index['name'] as String? ?? 'Przejazd',
      startedAt: DateTime.parse(index['startedAt'] as String).toUtc(),
      endedAt: DateTime.parse(index['endedAt'] as String).toUtc(),
      points: points,
      distanceM: (index['distanceM'] as num?)?.toDouble(),
    );
  }

  static List<TrackPoint> pointsFromJson(Map<String, dynamic> json) {
    final raw = json['points'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>) TrackPoint.fromJson(item),
    ];
  }
}
