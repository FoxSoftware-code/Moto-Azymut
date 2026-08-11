import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  final route = Route(
    points: [
      const LatLng(49.612345, 20.123456),
      const LatLng(49.619990, 20.130010),
      const LatLng(49.625000, 20.120000),
    ],
    distanceM: 12345.6,
    durationS: 5400,
    profileId: 'curvy',
  );

  const exporter = GpxExporter();

  test('nagłówek i struktura GPX 1.1', () {
    final gpx = exporter.export(route, time: DateTime.utc(2026, 8, 10));
    expect(gpx, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
    expect(gpx, contains('version="1.1"'));
    expect(gpx, contains('<trkseg>'));
    expect(gpx.trim(), endsWith('</gpx>'));
    expect('<trkpt'.allMatches(gpx).length, route.points.length);
  });

  test('atrybucja OSM jest w każdym pliku — wymóg ODbL', () {
    final gpx = exporter.export(route);
    expect(gpx, contains('OpenStreetMap contributors'));
    expect(gpx, contains('openstreetmap.org/copyright'));
    expect(gpx, contains('<copyright'));
  });

  test('opis niesie dystans, czas i krętość', () {
    final gpx = exporter.export(route);
    expect(gpx, contains('12.3 km'));
    expect(gpx, contains('1 h 30 min'));
    expect(gpx, contains('krętość'));
  });

  test('waypointy trafiają jako <wpt> z nazwą', () {
    final gpx = exporter.export(route, waypoints: [
      const Waypoint(LatLng(49.6, 20.1), name: 'Start', kind: WaypointKind.start),
      const Waypoint(LatLng(49.62, 20.12), kind: WaypointKind.finish),
    ]);
    expect('<wpt'.allMatches(gpx).length, 2);
    expect(gpx, contains('<name>Start</name>'));
    expect(gpx, contains('<name>Meta</name>'));
  });

  test('znaki specjalne w nazwie nie psują XML-a', () {
    final gpx = exporter.export(route, name: 'Bieszczady <tam & z powrotem>');
    expect(gpx, contains('Bieszczady &lt;tam &amp; z powrotem&gt;'));
    expect(gpx, isNot(contains('<tam')));
  });

  test('współrzędne z sześcioma miejscami po przecinku', () {
    final gpx = exporter.export(route);
    expect(gpx, contains('lat="49.612345"'));
    expect(gpx, isNot(contains('49.6123450000')));
  });

  test('bounds obejmują całą trasę', () {
    final gpx = exporter.export(route);
    expect(gpx, contains('minlat="49.612345"'));
    expect(gpx, contains('maxlat="49.625000"'));
  });

  test('trasa bez punktów nie wywraca eksportu', () {
    final empty = Route(points: const [], distanceM: 0, durationS: 0);
    final gpx = exporter.export(empty);
    expect(gpx, contains('</gpx>'));
    expect(gpx, isNot(contains('<bounds')));
  });
}
