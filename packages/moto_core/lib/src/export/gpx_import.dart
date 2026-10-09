import '../geo.dart';
import '../models.dart';

/// Wynik wczytania pliku GPX.
class GpxDocument {
  const GpxDocument({
    this.name,
    this.waypoints = const [],
    this.trackPoints = const [],
  });

  final String? name;
  final List<GpxWaypoint> waypoints;
  final List<LatLng> trackPoints;

  bool get hasWaypoints => waypoints.length >= 2;
  bool get hasTrack => trackPoints.length >= 2;
  bool get isUsable => hasWaypoints || hasTrack;
}

class GpxWaypoint {
  const GpxWaypoint({required this.position, this.name});

  final LatLng position;
  final String? name;
}

/// Co jest nie tak z plikiem GPX. Rdzeń nie składa zdań — robi to UI.
enum GpxProblem { empty, notGpx, noPoints, tooFewPoints }

/// Plik GPX nie nadaje się do wczytania. Nadal [FormatException], żeby
/// kod łapiący ogólny błąd formatu działał bez zmian; [message] jest
/// techniczne, do logu.
class GpxImportException extends FormatException {
  const GpxImportException(this.problem) : super('GPX: ');

  final GpxProblem problem;

  @override
  String get message => 'GPX: ${problem.name}';
}

/// Import GPX 1.x bez zewnętrznego parsera XML.
///
/// Obsługuje `<wpt>` i `<trkpt>`. Inne elementy są ignorowane — wystarczy
/// do plików z Kurvigera, OsmAnda i własnego eksportu.
class GpxImporter {
  const GpxImporter();

  GpxDocument parse(String xml) {
    final trimmed = xml.trim();
    if (trimmed.isEmpty) {
      throw const GpxImportException(GpxProblem.empty);
    }
    if (!trimmed.contains('<gpx')) {
      throw const GpxImportException(GpxProblem.notGpx);
    }

    final name = _firstTag(trimmed, 'name');
    final wpts = _collectWaypoints(trimmed);
    final track = _collectTrackPoints(trimmed);

    if (wpts.length < 2 && track.length < 2) {
      throw const GpxImportException(GpxProblem.noPoints);
    }

    return GpxDocument(name: name, waypoints: wpts, trackPoints: track);
  }

  /// Punkty trasy gotowe do planera: `<wpt>` albo próbka ze śladu.
  List<Waypoint> toPlannerWaypoints(GpxDocument doc, {int maxPoints = 12}) {
    if (doc.hasWaypoints) {
      return [
        for (var i = 0; i < doc.waypoints.length; i++)
          Waypoint(
            doc.waypoints[i].position,
            name: doc.waypoints[i].name,
            kind: i == 0
                ? WaypointKind.start
                : (i == doc.waypoints.length - 1
                    ? WaypointKind.finish
                    : WaypointKind.via),
          ),
      ];
    }
    return _sampleWaypoints(doc.trackPoints, maxPoints: maxPoints);
  }

  /// Trasa z geometrii śladu — do nawigacji „po linii”, bez przeliczania.
  Route toTrackRoute(GpxDocument doc, {double avgSpeedKmh = 55}) {
    final points = doc.hasTrack ? doc.trackPoints : [
      for (final w in doc.waypoints) w.position,
    ];
    if (points.length < 2) {
      throw const GpxImportException(GpxProblem.tooFewPoints);
    }
    final distanceM = pathLength(points);
    final durationS =
        (distanceM / (avgSpeedKmh / 3.6)).round().clamp(60, 86400);
    return Route(
      points: points,
      distanceM: distanceM,
      durationS: durationS,
      profileId: 'imported',
    );
  }

  List<Waypoint> _sampleWaypoints(List<LatLng> track, {required int maxPoints}) {
    final cap = maxPoints.clamp(2, 24);
    if (track.length <= cap) {
      return [
        for (var i = 0; i < track.length; i++)
          Waypoint(
            track[i],
            kind: i == 0
                ? WaypointKind.start
                : (i == track.length - 1
                    ? WaypointKind.finish
                    : WaypointKind.via),
          ),
      ];
    }
    final indices = <int>{0, track.length - 1};
    final step = (track.length - 1) / (cap - 1);
    for (var i = 1; i < cap - 1; i++) {
      indices.add((step * i).round().clamp(0, track.length - 1));
    }
    final sorted = indices.toList()..sort();
    return [
      for (var i = 0; i < sorted.length; i++)
        Waypoint(
          track[sorted[i]],
          kind: i == 0
              ? WaypointKind.start
              : (i == sorted.length - 1
                  ? WaypointKind.finish
                  : WaypointKind.via),
        ),
    ];
  }

  List<GpxWaypoint> _collectWaypoints(String xml) {
    final out = <GpxWaypoint>[];
    final re = RegExp(
      r'<wpt\b([^>]*)>(.*?)</wpt>',
      dotAll: true,
      caseSensitive: false,
    );
    for (final m in re.allMatches(xml)) {
      final point = _readLatLon(m.group(1)!);
      if (point == null) continue;
      out.add(GpxWaypoint(
        position: point,
        name: _firstTag(m.group(2)!, 'name'),
      ));
    }
    return out;
  }

  List<LatLng> _collectTrackPoints(String xml) {
    final out = <LatLng>[];
    final re = RegExp(r'<trkpt\b([^>/]*)/?>', caseSensitive: false);
    for (final m in re.allMatches(xml)) {
      final point = _readLatLon(m.group(1)!);
      if (point != null) out.add(point);
    }
    return out;
  }

  LatLng? _readLatLon(String attrs) {
    final lat = double.tryParse(
      RegExp(r'lat="([^"]+)"', caseSensitive: false).firstMatch(attrs)?.group(1) ?? '',
    );
    final lon = double.tryParse(
      RegExp(r'lon="([^"]+)"', caseSensitive: false).firstMatch(attrs)?.group(1) ?? '',
    );
    if (lat == null || lon == null) return null;
    return LatLng(lat, lon);
  }

  String? _firstTag(String xml, String tag) {
    final re = RegExp(
      '<$tag(?:\\s[^>]*)?>([^<]*)</$tag>',
      caseSensitive: false,
    );
    final m = re.firstMatch(xml);
    if (m == null) return null;
    final raw = m.group(1)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return _decodeXml(raw);
  }

  String _decodeXml(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}
