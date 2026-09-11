import 'dart:convert';

import '../geo.dart';
import '../models.dart';
import '../routing/profiles.dart';

/// Trasa zapisana lokalnie na telefonie — bez konta i bez serwera.
class SavedRoute {
  const SavedRoute({
    required this.id,
    required this.name,
    required this.savedAt,
    required this.waypoints,
    this.starred = false,
    this.profileId,
    this.tuning = ProfileTuning.neutral,
    this.avoid = const [],
    this.loopDistanceM,
    this.routePoints = const [],
  });

  final String id;
  final String name;
  final DateTime savedAt;
  final bool starred;
  final List<SavedWaypoint> waypoints;
  final String? profileId;
  final ProfileTuning tuning;
  final List<String> avoid;
  final int? loopDistanceM;

  /// Opcjonalna geometria — gdy użytkownik zapisał już policzoną trasę.
  final List<LatLng> routePoints;

  bool get isLoop => loopDistanceM != null;
  bool get hasGeometry => routePoints.length >= 2;

  static const _version = 1;

  Map<String, Object?> toJson() => {
        'version': _version,
        'id': id,
        'name': name,
        'savedAt': savedAt.toUtc().toIso8601String(),
        'starred': starred,
        'profileId': profileId,
        'tuning': {
          'curviness': tuning.curviness,
          'detourTolerance': tuning.detourTolerance,
        },
        'avoid': avoid,
        'loopDistanceM': loopDistanceM,
        'waypoints': [for (final w in waypoints) w.toJson()],
        if (routePoints.isNotEmpty)
          'routePoints': [
            for (final p in routePoints) [p.lat, p.lon],
          ],
      };

  factory SavedRoute.fromJson(Map<String, dynamic> json) {
    final version = json['version'] as int? ?? 1;
    if (version > _version) {
      throw FormatException('Nieznany format zapisanej trasy ($version).');
    }
    final tuningRaw = json['tuning'];
    final tuning = tuningRaw is Map
        ? ProfileTuning(
            curviness: (tuningRaw['curviness'] as num?)?.toDouble() ?? 0.5,
            detourTolerance:
                (tuningRaw['detourTolerance'] as num?)?.toDouble() ?? 0.5,
          )
        : ProfileTuning.neutral;

    final wptsRaw = json['waypoints'];
    final waypoints = wptsRaw is List
        ? [
            for (final raw in wptsRaw)
              if (raw is Map<String, Object?>)
                SavedWaypoint.fromJson(raw),
          ]
        : <SavedWaypoint>[];

    final routeRaw = json['routePoints'];
    final routePoints = routeRaw is List
        ? [
            for (final pair in routeRaw)
              if (pair is List && pair.length >= 2)
                LatLng(
                  (pair[0] as num).toDouble(),
                  (pair[1] as num).toDouble(),
                ),
          ]
        : <LatLng>[];

    final savedAtRaw = json['savedAt'] as String?;
    final savedAt = savedAtRaw == null
        ? DateTime.now().toUtc()
        : DateTime.tryParse(savedAtRaw)?.toUtc() ?? DateTime.now().toUtc();

    return SavedRoute(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Trasa',
      savedAt: savedAt,
      starred: json['starred'] as bool? ?? false,
      waypoints: waypoints,
      profileId: json['profileId'] as String?,
      tuning: tuning,
      avoid: [
        for (final a in (json['avoid'] as List?) ?? const [])
          if (a is String) a,
      ],
      loopDistanceM: json['loopDistanceM'] as int?,
      routePoints: routePoints,
    );
  }

  static String encodeList(List<SavedRoute> routes) =>
      jsonEncode({'version': _version, 'routes': [for (final r in routes) r.toJson()]});

  static List<SavedRoute> decodeList(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const [];
    final list = decoded['routes'];
    if (list is! List) return const [];
    final out = <SavedRoute>[];
    for (final item in list) {
      if (item is! Map) continue;
      try {
        out.add(SavedRoute.fromJson(Map<String, dynamic>.from(item)));
      } on FormatException {
        // Uszkodzony wpis nie blokuje reszty biblioteki.
      }
    }
    return out;
  }

  List<Waypoint> toWaypoints() => [
        for (var i = 0; i < waypoints.length; i++)
          Waypoint(
            waypoints[i].position,
            name: waypoints[i].name,
            kind: i == 0
                ? WaypointKind.start
                : (i == waypoints.length - 1
                    ? WaypointKind.finish
                    : WaypointKind.via),
          ),
      ];

  Route? toRoute() {
    if (routePoints.length < 2) return null;
    final distanceM = pathLength(routePoints);
    return Route(
      points: routePoints,
      distanceM: distanceM,
      durationS: (distanceM / (55 / 3.6)).round().clamp(60, 86400),
      profileId: profileId,
    );
  }
}

class SavedWaypoint {
  const SavedWaypoint({
    required this.position,
    this.name,
    this.kind = WaypointKind.via,
  });

  final LatLng position;
  final String? name;
  final WaypointKind kind;

  Map<String, Object?> toJson() => {
        'lat': position.lat,
        'lon': position.lon,
        if (name != null && name!.isNotEmpty) 'name': name,
        'kind': kind.name,
      };

  factory SavedWaypoint.fromJson(Map<String, dynamic> json) {
    final lat = (json['lat'] as num?)?.toDouble();
    final lon = (json['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) {
      throw const FormatException('Brak współrzędnych w zapisanym punkcie.');
    }
    final kindRaw = json['kind'] as String?;
    final kind = WaypointKind.values.firstWhere(
      (k) => k.name == kindRaw,
      orElse: () => WaypointKind.via,
    );
    return SavedWaypoint(
      position: LatLng(lat, lon),
      name: json['name'] as String?,
      kind: kind,
    );
  }
}
