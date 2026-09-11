import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  const importer = GpxImporter();

  const sample = '''
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1">
  <metadata><name>Bieszczady</name></metadata>
  <wpt lat="49.612345" lon="20.123456"><name>Start</name></wpt>
  <wpt lat="49.700000" lon="20.200000"><name>Meta</name></wpt>
  <trk>
    <trkseg>
      <trkpt lat="49.612345" lon="20.123456"/>
      <trkpt lat="49.650000" lon="20.150000"/>
      <trkpt lat="49.700000" lon="20.200000"/>
    </trkseg>
  </trk>
</gpx>
''';

  test('wczytuje nazwę, waypointy i ślad', () {
    final doc = importer.parse(sample);
    expect(doc.name, 'Bieszczady');
    expect(doc.waypoints.length, 2);
    expect(doc.trackPoints.length, 3);
  });

  test('plan z waypointów GPX', () {
    final doc = importer.parse(sample);
    final wpts = importer.toPlannerWaypoints(doc);
    expect(wpts.length, 2);
    expect(wpts.first.kind, WaypointKind.start);
    expect(wpts.last.kind, WaypointKind.finish);
    expect(wpts.first.name, 'Start');
  });

  test('trasa ze śladu ma dystans i czas', () {
    final doc = importer.parse(sample);
    final route = importer.toTrackRoute(doc);
    expect(route.points.length, 3);
    expect(route.distanceM, greaterThan(0));
    expect(route.durationS, greaterThan(0));
  });

  test('pusty plik rzuca FormatException', () {
    expect(() => importer.parse(''), throwsFormatException);
  });

  test('próbkuje długi ślad do punktów planera', () {
    final pts = [
      for (var i = 0; i < 100; i++) LatLng(49.6 + i * 0.001, 20.1 + i * 0.001),
    ];
    final doc = GpxDocument(trackPoints: pts);
    final wpts = importer.toPlannerWaypoints(doc, maxPoints: 8);
    expect(wpts.length, lessThanOrEqualTo(8));
    expect(wpts.first.kind, WaypointKind.start);
    expect(wpts.last.kind, WaypointKind.finish);
  });
}
