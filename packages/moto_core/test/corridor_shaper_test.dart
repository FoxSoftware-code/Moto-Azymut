import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Trasa z zachodu na wschód wzdłuż 50°N. Na tej szerokości stopień
/// długości to ~71,5 km, więc 1° to wygodne ~71 km na testy rozstawu.
const _start = LatLng(50.0, 20.0);
const _end = LatLng(50.0, 21.0);

List<Waypoint> get _prosta => const [
      Waypoint(_start, kind: WaypointKind.start),
      Waypoint(_end, kind: WaypointKind.finish),
    ];

Corridor _corridor(
  int id,
  LatLng mid, {
  double curvature = 0.75,
  String? name,
  String? surface = 'asphalt',
}) =>
    Corridor(
      id: id,
      curvature: curvature,
      lengthM: 1500,
      mid: mid,
      name: name ?? 'Korytarz $id',
      roadClass: 'tertiary',
      surface: surface,
    );

CorridorShaping _config({
  bool enabled = true,
  double spacingM = 20000,
  double radiusM = 15000,
  double maxCurvature = 0.88,
  int maxVia = 8,
  Set<String>? surfaces,
}) =>
    CorridorShaping(
      enabled: enabled,
      spacingM: spacingM,
      radiusM: radiusM,
      maxCurvature: maxCurvature,
      maxVia: maxVia,
      surfaces: surfaces,
    );

/// Baza, która zawsze oddaje ten sam zestaw — do sprawdzania odsiewu.
class _StaleSource implements CorridorSource {
  _StaleSource(this.corridors);

  final List<Corridor> corridors;
  int calls = 0;

  @override
  Future<List<Corridor>> near(
    LatLng center,
    double radiusM, {
    int limit = 20,
    double? maxCurvature,
  }) async {
    calls++;
    return corridors;
  }
}

/// Baza, która wywala się przy każdym pytaniu.
class _BrokenSource implements CorridorSource {
  @override
  Future<List<Corridor>> near(
    LatLng center,
    double radiusM, {
    int limit = 20,
    double? maxCurvature,
  }) async =>
      throw StateError('baza padła');
}

void main() {
  group('CorridorRouteShaper', () {
    test('nie wstrzykuje korytarza, który jest punktem użytkownika', () async {
      // Pętla z LoopPlanner przychodzi tu z kotwicami, które SĄ środkami
      // korytarzy. Na łamanej trasie kotwica z wcześniejszego odcinka
      // rzutuje się w środek odcinka późniejszego — i bez odsiewu wchodzi
      // drugi raz, tym razem jako `through`. Na mapie to zdublowany punkt
      // i pętelka wokół niego.
      const anchor = LatLng(50.0, 20.5);
      const points = [
        Waypoint(_start, kind: WaypointKind.start),
        Waypoint(anchor),
        Waypoint(LatLng(50.2, 20.7)),
        Waypoint(LatLng(50.0, 21.0), kind: WaypointKind.finish),
      ];
      final shaper = CorridorRouteShaper(
        source: _StaleSource([_corridor(1, anchor, name: 'kotwica')]),
      );
      final shaped = await shaper.shape(points, _config());
      expect(shaped.injected, 0);
      final onAnchor = shaped.locations
          .where((l) => haversine(l.position, anchor) < 300)
          .length;
      expect(onAnchor, 1, reason: 'kotwica pojawia się w trasie dwa razy');
    });

    test('przewleka trasę przez korytarze, punkty użytkownika zostają', () async {
      // Trzy korytarze rozłożone wzdłuż trasy, każdy blisko innej próbki.
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          _corridor(1, const LatLng(50.02, 20.25), name: 'Przełęcz'),
          _corridor(2, const LatLng(50.02, 20.50), name: 'Serpentyny'),
          _corridor(3, const LatLng(50.02, 20.75), name: 'Zakręty'),
        ]),
      );

      final shaped = await shaper.shape(_prosta, _config());

      expect(shaped.injected, 3);
      expect(shaped.corridorNames, ['Przełęcz', 'Serpentyny', 'Zakręty']);
      // Pierwszy i ostatni to punkty użytkownika — przystanki, nie przejazdy.
      expect(shaped.locations.first.through, isFalse);
      expect(shaped.locations.first.position, _start);
      expect(shaped.locations.last.through, isFalse);
      expect(shaped.locations.last.position, _end);
      // Wstrzyknięte są przejazdem: nawigacja nie ma ogłaszać przyjazdu
      // do miejsca, o które nikt nie prosił.
      expect(shaped.locations.where((l) => l.through).length, 3);
    });

    test('kolejność wstrzykniętych punktów rośnie wzdłuż trasy', () async {
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          _corridor(3, const LatLng(50.02, 20.75)),
          _corridor(1, const LatLng(50.02, 20.25)),
          _corridor(2, const LatLng(50.02, 20.50)),
        ]),
      );

      final shaped = await shaper.shape(_prosta, _config());
      final lony = [
        for (final l in shaped.locations)
          if (l.through) l.position.lon,
      ];

      expect(lony, orderedEquals([...lony]..sort()));
    });

    test('korytarz cofający trasę jest pomijany', () async {
      // Dwa korytarze o niemal tym samym rzucie na odcinek. Wzięcie obu
      // dałoby na mapie pętelkę, której nikt by nie zrozumiał - Valhalla
      // z punktem `through` posłusznie by ją policzyła.
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          _corridor(1, const LatLng(50.02, 20.50), curvature: 0.70),
          _corridor(2, const LatLng(50.03, 20.499), curvature: 0.71),
        ]),
      );

      final shaped = await shaper.shape(_prosta, _config());

      expect(shaped.injected, 1);
    });

    test('ten sam korytarz nie wchodzi dwa razy', () async {
      final source = _StaleSource([_corridor(7, const LatLng(50.02, 20.30))]);
      final shaper = CorridorRouteShaper(source: source);

      final shaped = await shaper.shape(_prosta, _config());

      expect(source.calls, greaterThan(1), reason: 'próbek miało być kilka');
      expect(shaped.injected, 1);
      expect(shaped.corridorNames, hasLength(1));
    });

    test('sufit max_via ogranicza całe zapytanie', () async {
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          for (var i = 0; i < 20; i++)
            _corridor(i, LatLng(50.02, 20.05 + i * 0.045)),
        ]),
      );

      final shaped = await shaper.shape(_prosta, _config(spacingM: 3000, maxVia: 4));

      // Powyżej ~20 lokalizacji czas Valhalli rośnie zauważalnie.
      expect(shaped.injected, lessThanOrEqualTo(4));
    });

    test('wyłączone korytarze zostawiają punkty użytkownika bez zmian', () async {
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          _corridor(1, const LatLng(50.02, 20.50)),
        ]),
      );

      final shaped = await shaper.shape(_prosta, _config(enabled: false));

      expect(shaped.injected, 0);
      expect(shaped.locations, hasLength(2));
      expect(shaped.corridorNames, isEmpty);
    });

    test('pusta baza daje trasę bez zmian, a nie błąd', () async {
      final shaper = CorridorRouteShaper(source: InMemoryCorridorSource(const []));

      final shaped = await shaper.shape(_prosta, _config());

      // Trasa powstaje, tylko prostsza. UI mówi o tym osobnym zdaniem.
      expect(shaped.injected, 0);
      expect(shaped.locations, hasLength(2));
    });

    test('odcinek krótszy niż rozstaw nie dostaje nic', () async {
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          _corridor(1, const LatLng(50.02, 20.01)),
        ]),
      );

      final shaped = await shaper.shape(
        const [
          Waypoint(LatLng(50.0, 20.0), kind: WaypointKind.start),
          Waypoint(LatLng(50.0, 20.05), kind: WaypointKind.finish),
        ],
        _config(spacingM: 20000),
      );

      // 5 km trasy z korytarzem oddalonym o promień szukania zrobiłoby
      // trasę kilkukrotnie dłuższą, niż użytkownik poprosił.
      expect(shaped.injected, 0);
    });

    test('filtr nawierzchni odsiewa korytarze spoza profilu', () async {
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          _corridor(1, const LatLng(50.02, 20.25), surface: 'asphalt'),
          _corridor(2, const LatLng(50.02, 20.50), surface: 'gravel'),
        ]),
      );

      final shaped = await shaper.shape(
        _prosta,
        _config(surfaces: {'gravel', 'dirt'}),
      );

      expect(shaped.injected, 1);
      expect(shaped.corridorNames.single, 'Korytarz 2');
    });

    test('korytarz bez nawierzchni wypada, gdy profil jej wymaga', () async {
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          _corridor(1, const LatLng(50.02, 20.50), surface: null),
        ]),
      );

      final shaped = await shaper.shape(_prosta, _config(surfaces: {'gravel'}));

      expect(shaped.injected, 0);
    });

    test('kształtuje każdy odcinek trasy wielopunktowej osobno', () async {
      final shaper = CorridorRouteShaper(
        source: InMemoryCorridorSource([
          _corridor(1, const LatLng(50.02, 20.25)),
          _corridor(2, const LatLng(50.02, 20.75)),
        ]),
      );

      final shaped = await shaper.shape(
        const [
          Waypoint(LatLng(50.0, 20.0), kind: WaypointKind.start),
          Waypoint(LatLng(50.0, 20.5)),
          Waypoint(LatLng(50.0, 21.0), kind: WaypointKind.finish),
        ],
        _config(),
      );

      expect(shaped.injected, 2);
      // Punkt pośredni użytkownika zostaje przystankiem, między korytarzami.
      final kinds = [for (final l in shaped.locations) l.through];
      expect(kinds, [false, true, false, true, false]);
    });

    test('awaria bazy nie wywraca planowania', () async {
      // Jak w HttpCorridorSource: kilkanaście zapytań na jedną trasę, więc
      // wyjątek z jednego nie może kosztować całego planowania.
      final shaper = CorridorRouteShaper(source: _BrokenSource());

      final shaped = await shaper.shape(_prosta, _config());

      expect(shaped.injected, 0);
      expect(shaped.locations, hasLength(2));
      expect(shaped.locations.first.position, _start);
      expect(shaped.locations.last.position, _end);
    });

    test('pusta lista punktów nie wybucha', () async {
      final shaper = CorridorRouteShaper(source: InMemoryCorridorSource(const []));

      final shaped = await shaper.shape(const [], _config());

      expect(shaped.locations, isEmpty);
      expect(shaped.injected, 0);
    });
  });
}
