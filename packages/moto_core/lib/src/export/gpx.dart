import '../geo.dart';
import '../models.dart';
import '../track/recorded_track.dart';

/// Eksport do GPX 1.1.
///
/// Atrybucja OSM jest **wymogiem licencji ODbL**, nie ozdobą — dlatego
/// siedzi w metadanych każdego pliku i nie da się jej wyłączyć parametrem.
class GpxExporter {
  const GpxExporter({this.creator = 'moto-router'});

  final String creator;

  static const _attribution = '(c) OpenStreetMap contributors, ODbL';
  static const _osmLicenseUrl = 'https://www.openstreetmap.org/copyright';

  String export(
    Route route, {
    String? name,
    List<Waypoint> waypoints = const [],
    DateTime? time,
  }) {
    final sb = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<gpx version="1.1" creator="${_esc(creator)}"')
      ..writeln('     xmlns="http://www.topografix.com/GPX/1/1"')
      ..writeln('     xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"')
      ..writeln('     xsi:schemaLocation="http://www.topografix.com/GPX/1/1 '
          'http://www.topografix.com/GPX/1/1/gpx.xsd">')
      ..writeln('  <metadata>')
      ..writeln('    <name>${_esc(name ?? 'Trasa')}</name>')
      ..writeln('    <desc>${_esc(_describe(route))}</desc>')
      ..writeln('    <time>${(time ?? DateTime.now().toUtc()).toIso8601String()}</time>')
      ..writeln('    <copyright author="OpenStreetMap contributors">')
      ..writeln('      <license>$_osmLicenseUrl</license>')
      ..writeln('    </copyright>')
      ..writeln('    <link href="$_osmLicenseUrl">')
      ..writeln('      <text>$_attribution</text>')
      ..writeln('    </link>');

    if (route.points.isNotEmpty) {
      final b = route.bounds;
      sb.writeln('    <bounds minlat="${_num(b.minLat)}" minlon="${_num(b.minLon)}" '
          'maxlat="${_num(b.maxLat)}" maxlon="${_num(b.maxLon)}"/>');
    }
    sb.writeln('  </metadata>');

    for (final w in waypoints) {
      sb
        ..writeln('  <wpt lat="${_num(w.position.lat)}" lon="${_num(w.position.lon)}">')
        ..writeln('    <name>${_esc(w.name ?? _kindLabel(w.kind))}</name>')
        ..writeln('    <type>${w.kind.name}</type>')
        ..writeln('  </wpt>');
    }

    sb
      ..writeln('  <trk>')
      ..writeln('    <name>${_esc(name ?? 'Trasa')}</name>')
      ..writeln('    <trkseg>');
    for (final p in route.points) {
      sb.writeln('      <trkpt lat="${_num(p.lat)}" lon="${_num(p.lon)}"/>');
    }
    sb
      ..writeln('    </trkseg>')
      ..writeln('  </trk>')
      ..writeln('</gpx>');
    return sb.toString();
  }

  /// Eksport nagranego śladu z opcjonalnymi znacznikami czasu na punktach.
  String exportRecordedTrack(RecordedTrack track) {
    final positions = track.positions;
    final sb = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<gpx version="1.1" creator="${_esc(creator)}"')
      ..writeln('     xmlns="http://www.topografix.com/GPX/1/1"')
      ..writeln('     xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"')
      ..writeln('     xsi:schemaLocation="http://www.topografix.com/GPX/1/1 '
          'http://www.topografix.com/GPX/1/1/gpx.xsd">')
      ..writeln('  <metadata>')
      ..writeln('    <name>${_esc(track.name)}</name>')
      ..writeln('    <desc>${_esc(_describeTrack(track))}</desc>')
      ..writeln('    <time>${track.startedAt.toIso8601String()}</time>')
      ..writeln('    <copyright author="OpenStreetMap contributors">')
      ..writeln('      <license>$_osmLicenseUrl</license>')
      ..writeln('    </copyright>')
      ..writeln('    <link href="$_osmLicenseUrl">')
      ..writeln('      <text>$_attribution</text>')
      ..writeln('    </link>');

    if (positions.isNotEmpty) {
      final b = BBox.of(positions);
      sb.writeln('    <bounds minlat="${_num(b.minLat)}" minlon="${_num(b.minLon)}" '
          'maxlat="${_num(b.maxLat)}" maxlon="${_num(b.maxLon)}"/>');
    }
    sb.writeln('  </metadata>');

    sb
      ..writeln('  <trk>')
      ..writeln('    <name>${_esc(track.name)}</name>')
      ..writeln('    <trkseg>');
    for (final point in track.points) {
      sb.write('      <trkpt lat="${_num(point.position.lat)}" '
          'lon="${_num(point.position.lon)}"');
      final time = point.time;
      if (time != null) {
        sb
          ..writeln('>')
          ..writeln('        <time>${time.toUtc().toIso8601String()}</time>')
          ..writeln('      </trkpt>');
      } else {
        sb.writeln('/>');
      }
    }
    sb
      ..writeln('    </trkseg>')
      ..writeln('  </trk>')
      ..writeln('</gpx>');
    return sb.toString();
  }

  String _describeTrack(RecordedTrack track) {
    final km = (track.computedDistanceM / 1000).toStringAsFixed(1);
    final h = track.durationS ~/ 3600;
    final min = (track.durationS % 3600) ~/ 60;
    final time = h > 0 ? '$h h $min min' : '$min min';
    return '$km km, $time. $_attribution';
  }

  String _describe(Route route) {
    final km = (route.distanceM / 1000).toStringAsFixed(1);
    final h = route.durationS ~/ 3600;
    final min = (route.durationS % 3600) ~/ 60;
    final time = h > 0 ? '$h h $min min' : '$min min';
    // Identyfikatory trzymamy w ASCII - Dart nie przyjmuje polskich znaków
    // w nazwach zmiennych, choć w napisach są jak najbardziej w porządku.
    final curvinessNote = route.points.length > 1
        ? ', krętość ${route.curvatureRatio.toStringAsFixed(2)}'
        : '';
    return '$km km, $time$curvinessNote. $_attribution';
  }

  String _kindLabel(WaypointKind kind) => switch (kind) {
        WaypointKind.start => 'Start',
        WaypointKind.via => 'Punkt pośredni',
        WaypointKind.finish => 'Meta',
      };

  /// GPX toleruje 6 miejsc po przecinku (ok. 10 cm) — więcej to tylko
  /// większy plik i fałszywa precyzja.
  static String _num(double v) => v.toStringAsFixed(6);

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
