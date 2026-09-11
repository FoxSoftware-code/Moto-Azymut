import 'dart:convert';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

const _geojson = '''
{
  "type": "FeatureCollection",
  "attribution": "© OpenStreetMap contributors, ODbL; GITD CANARD, CC0",
  "features": [
    {"type": "Feature",
     "geometry": {"type": "Point", "coordinates": [20.001, 50.0]},
     "properties": {"kind": "speed_camera", "source": "gitd", "name": "74, Kielce", "maxspeed": 70}},
    {"type": "Feature",
     "geometry": {"type": "Point", "coordinates": [20.01, 50.0]},
     "properties": {"kind": "section_control", "end_lat": 50.0, "end_lon": 20.05, "length_m": 2800}},
    {"type": "Feature",
     "geometry": {"type": "Point", "coordinates": [21.0, 51.0]},
     "properties": {"kind": "wormhole"}},
    {"type": "Feature", "geometry": null, "properties": {"kind": "speed_camera"}}
  ]
}
''';

/// Trasa na wschód wzdłuż równoleżnika, co 100 m.
Route _route({int points = 40}) {
  const start = LatLng(50.0, 20.0);
  final pts = [for (var i = 0; i < points; i++) destination(start, i * 100.0, 90)];
  return Route(points: pts, distanceM: pathLength(pts), durationS: 600);
}

void main() {
  group('parsowanie warstwy', () {
    test('czyta punkty, rodzaje i atrybucję', () {
      final decoded = jsonDecode(_geojson);
      final hazards = Hazard.fromGeoJson(decoded);

      // Feature bez geometrii wypada, ale reszta zostaje.
      expect(hazards.length, 3);
      expect(hazards.first.kind, HazardKind.speedCamera);
      expect(hazards.first.maxspeedKmh, 70);
      expect(hazards.first.position.lat, 50.0);
      expect(hazards.first.position.lon, 20.001);
      expect(Hazard.attributionOf(decoded), contains('CC0'));
    });

    test('nieznany rodzaj nie wywraca warstwy', () {
      final hazards = Hazard.fromGeoJson(jsonDecode(_geojson));
      expect(hazards.last.kind, HazardKind.unknown,
          reason: 'instancja może być nowsza niż aplikacja');
    });

    test('odcinkowy pomiar niesie koniec odcinka', () {
      final section = Hazard.fromGeoJson(jsonDecode(_geojson))[1];
      expect(section.isSection, isTrue);
      expect(section.end!.lon, 20.05);
      expect(section.lengthM, 2800);
    });

    test('śmieci zamiast JSON-a dają pustą listę, nie wyjątek', () {
      expect(Hazard.fromGeoJson('nie-json'), isEmpty);
      expect(Hazard.fromGeoJson(null), isEmpty);
    });
  });

  group('przypięcie do trasy', () {
    test('bierze tylko to, co leży na trasie', () {
      final route = _route();
      final onRoute = destination(route.points.first, 1000, 90);
      final aside = destination(onRoute, 300, 0); // 300 m w bok

      final hits = hazardsAlongRoute(route, [
        Hazard(position: onRoute, kind: HazardKind.speedCamera),
        Hazard(position: aside, kind: HazardKind.speedCamera),
      ]);

      expect(hits.length, 1, reason: 'fotoradar przy równoległej drodze nie liczy się');
      expect(hits.single.atM, closeTo(1000, 5));
    });

    test('sortuje po kolejności przejazdu', () {
      final route = _route();
      final far = destination(route.points.first, 2000, 90);
      final near = destination(route.points.first, 500, 90);

      final hits = hazardsAlongRoute(route, [
        Hazard(position: far, kind: HazardKind.speedCamera),
        Hazard(position: near, kind: HazardKind.levelCrossing),
      ]);

      expect(hits.map((h) => h.hazard.kind).toList(),
          [HazardKind.levelCrossing, HazardKind.speedCamera]);
    });
  });

  group('zapowiedzi w sesji', () {
    Route route() => _route();

    test('odzywa się raz, w zasięgu progu', () {
      final r = route();
      final camera = Hazard(
        position: destination(r.points.first, 1000, 90),
        kind: HazardKind.speedCamera,
        maxspeedKmh: 70,
      );
      final session = NavigationSession(route: r, hazards: [camera]);

      // 800 m przed: za daleko, cisza.
      var state = session.update(destination(r.points.first, 200, 90));
      expect(state.announcement, isNull);
      expect(state.nextHazard?.kind, HazardKind.speedCamera);
      expect(state.distanceToHazardM, closeTo(800, 10));

      // 300 m przed: mówi.
      state = session.update(destination(r.points.first, 700, 90));
      // Sesja mówi CO ogłosić; brzmienie („za 300 metrów fotoradar,
      // ograniczenie 70”) testuje warstwa językowa w aplikacji.
      expect(state.announcement, isA<HazardAhead>());
      final ahead = state.announcement! as HazardAhead;
      expect(ahead.hazard.kind, HazardKind.speedCamera);
      expect(ahead.hazard.maxspeedKmh, 70);

      // Kolejna pozycja nie powtarza tego samego zdania.
      state = session.update(destination(r.points.first, 750, 90));
      expect(state.announcement, isNull);
    });

    test('manewr jest ważniejszy niż fotoradar', () {
      final points = _route().points;
      final r = Route(
        points: points,
        distanceM: pathLength(points),
        durationS: 600,
        instructions: const [
          Instruction(
            sign: ManeuverSign.right,
            text: 'Turn right',
            distanceM: 100,
            durationS: 10,
            pointIndex: 8,
            streetName: 'Leśna',
          ),
        ],
      );
      final camera = Hazard(
        position: destination(points.first, 820, 90),
        kind: HazardKind.speedCamera,
      );
      final session = NavigationSession(route: r, hazards: [camera]);

      // 500 m przed skrętem (800 m) i 520 m przed fotoradarem: manewr wygrywa.
      final state = session.update(destination(points.first, 500, 90));
      expect(state.announcement, isA<ManeuverAhead>());
      expect((state.announcement! as ManeuverAhead).instruction.sign,
          ManeuverSign.right);
      expect(state.nextHazard, isNotNull, reason: 'ostrzeżenie nadal jest w stanie');
    });

    test('minięte ostrzeżenie znika ze stanu', () {
      final r = route();
      final camera = Hazard(
        position: destination(r.points.first, 500, 90),
        kind: HazardKind.speedCamera,
      );
      final session = NavigationSession(route: r, hazards: [camera]);

      session.update(destination(r.points.first, 400, 90));
      final state = session.update(destination(r.points.first, 1500, 90));
      expect(state.nextHazard, isNull);
    });

    test('odcinkowy pomiar mówi, ile trwa', () {
      final r = route();
      final section = Hazard(
        position: destination(r.points.first, 600, 90),
        kind: HazardKind.sectionControl,
        end: destination(r.points.first, 3400, 90),
        lengthM: 2800,
      );
      final session = NavigationSession(route: r, hazards: [section]);

      final state = session.update(destination(r.points.first, 300, 90));
      // Długość odcinka jedzie w danych; że zdanie ma ją wymienić,
      // sprawdza test warstwy językowej w aplikacji.
      expect(state.announcement, isA<HazardAhead>());
      final ahead = state.announcement! as HazardAhead;
      expect(ahead.hazard.kind, HazardKind.sectionControl);
      expect(ahead.hazard.lengthM, 2800);
    });

    test('bez warstwy nic się nie zmienia', () {
      final session = NavigationSession(route: route());
      final state = session.update(const LatLng(50.0, 20.0));
      expect(state.nextHazard, isNull);
      expect(state.distanceToHazardM, isNull);
    });
  });
}
