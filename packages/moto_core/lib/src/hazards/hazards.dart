import '../geo.dart';
import '../models.dart';
import '../navigation/maneuver_text.dart';

/// Rodzaj ostrzeżenia. Kolejność ma znaczenie tylko dla czytelności — o tym,
/// co usłyszy kierowca, decyduje [HazardText].
enum HazardKind {
  speedCamera,
  sectionControl,
  redLight,
  levelCrossing,
  sharpCurve,
  dangerousJunction,
  animalCrossing,
  looseGravel,
  slippery,
  unknown;

  /// Nazwy z warstwy budowanej przez `scripts/hazards.py`. Nieznany rodzaj
  /// nie jest błędem: instancja może być nowsza od aplikacji i dokładać
  /// kategorie, o których ta wersja jeszcze nie wie.
  static HazardKind parse(String? raw) => switch (raw) {
        'speed_camera' => HazardKind.speedCamera,
        'section_control' => HazardKind.sectionControl,
        'red_light' => HazardKind.redLight,
        'level_crossing' => HazardKind.levelCrossing,
        'sharp_curve' => HazardKind.sharpCurve,
        'dangerous_junction' => HazardKind.dangerousJunction,
        'animal_crossing' => HazardKind.animalCrossing,
        'loose_gravel' => HazardKind.looseGravel,
        'slippery' => HazardKind.slippery,
        _ => HazardKind.unknown,
      };

  /// Czy to kontrola prędkości. Prawo nie wszędzie pozwala o niej ostrzegać
  /// (np. Niemcy, §23 ust. 1c StVO), więc te rodzaje muszą dać się wyciąć
  /// niezależnie od reszty.
  bool get isEnforcement =>
      this == HazardKind.speedCamera ||
      this == HazardKind.sectionControl ||
      this == HazardKind.redLight;
}

/// Punkt ostrzegawczy: fotoradar albo miejsce podwyższonego ryzyka.
class Hazard {
  const Hazard({
    required this.position,
    required this.kind,
    this.name,
    this.source,
    this.maxspeedKmh,
    this.end,
    this.lengthM,
  });

  final LatLng position;
  final HazardKind kind;

  /// Krótki opis miejsca („74, Kielce”). Do pokazania, nie do czytania
  /// na głos — w ruchu liczy się rodzaj i odległość.
  final String? name;

  /// `osm` albo `gitd`. Trzymamy, bo atrybucja jest wymogiem licencji,
  /// a nie ozdobą.
  final String? source;

  final int? maxspeedKmh;

  /// Koniec odcinka przy pomiarze odcinkowym.
  final LatLng? end;
  final int? lengthM;

  bool get isSection => kind == HazardKind.sectionControl && end != null;

  /// Parsuje FeatureCollection z `/hazards.geojson`.
  ///
  /// Uszkodzony obiekt jest pomijany, a nie wywraca całej warstwy: brak
  /// jednego fotoradaru to mniejszy problem niż nawigacja, która nie wstaje.
  static List<Hazard> fromGeoJson(Object? decoded) {
    if (decoded is! Map) return const [];
    final features = decoded['features'];
    if (features is! List) return const [];
    final out = <Hazard>[];
    for (final raw in features) {
      final hazard = _feature(raw);
      if (hazard != null) out.add(hazard);
    }
    return out;
  }

  /// Atrybucja warstwy, tak jak zapisał ją generator. ODbL wymaga jej
  /// pokazania wszędzie tam, gdzie widać dane.
  static String? attributionOf(Object? decoded) =>
      decoded is Map ? decoded['attribution'] as String? : null;

  static Hazard? _feature(Object? raw) {
    if (raw is! Map) return null;
    final geometry = raw['geometry'];
    if (geometry is! Map) return null;
    final coords = geometry['coordinates'];
    if (coords is! List || coords.length < 2) return null;
    final lon = (coords[0] as num?)?.toDouble();
    final lat = (coords[1] as num?)?.toDouble();
    if (lat == null || lon == null) return null;

    final props = raw['properties'] is Map
        ? (raw['properties'] as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final endLat = (props['end_lat'] as num?)?.toDouble();
    final endLon = (props['end_lon'] as num?)?.toDouble();

    return Hazard(
      position: LatLng(lat, lon),
      kind: HazardKind.parse(props['kind'] as String?),
      name: props['name'] as String?,
      source: props['source'] as String?,
      maxspeedKmh: (props['maxspeed'] as num?)?.round(),
      end: endLat != null && endLon != null ? LatLng(endLat, endLon) : null,
      lengthM: (props['length_m'] as num?)?.round(),
    );
  }
}

/// Ostrzeżenie przypięte do trasy: gdzie leży w kilometrach przejazdu.
class HazardOnRoute {
  const HazardOnRoute({
    required this.hazard,
    required this.atM,
    required this.offsetM,
  });

  final Hazard hazard;

  /// Dystans od startu trasy do rzutu ostrzeżenia na trasę.
  final double atM;

  /// Jak daleko od trasy leży sam punkt. Przydatne do sortowania, gdy dwa
  /// fotoradary stoją po obu stronach ronda.
  final double offsetM;
}

/// Wybiera z warstwy te ostrzeżenia, które faktycznie leżą na trasie.
///
/// Bez tego kierowca dostawałby zapowiedź fotoradaru stojącego przy
/// równoległej drodze albo na sąsiednim wiadukcie.
List<HazardOnRoute> hazardsAlongRoute(
  Route route,
  Iterable<Hazard> hazards, {
  double corridorM = 40,
}) {
  final points = route.points;
  if (points.length < 2) return const [];

  final cumulative = List<double>.filled(points.length, 0);
  for (var i = 1; i < points.length; i++) {
    cumulative[i] = cumulative[i - 1] + haversine(points[i - 1], points[i]);
  }

  // Odsiew po prostokącie trasy. Bez tego każdy punkt warstwy (a jest ich
  // w regionie ponad tysiąc) przechodziłby przez rzut na całą geometrię —
  // milion działań na nic, bo 99% leży kilkadziesiąt kilometrów dalej.
  final bounds = BBox.of(points);
  final margin = corridorM / 111000; // stopnie, z zapasem na długość geogr.
  final out = <HazardOnRoute>[];
  for (final hazard in hazards) {
    final p = hazard.position;
    if (p.lat < bounds.minLat - margin ||
        p.lat > bounds.maxLat + margin ||
        p.lon < bounds.minLon - margin * 2 ||
        p.lon > bounds.maxLon + margin * 2) {
      continue;
    }
    final hit = closestOnPath(p, points);
    if (hit.distanceM > corridorM) continue;
    final index = hit.segmentIndex.clamp(0, points.length - 1);
    final at = cumulative[index] + haversine(points[index], hit.point);
    out.add(HazardOnRoute(hazard: hazard, atM: at, offsetM: hit.distanceM));
  }
  out.sort((a, b) => a.atM.compareTo(b.atM));
  return out;
}

/// Zamiana ostrzeżenia na zdanie do wypowiedzenia.
class HazardText {
  const HazardText();

  String label(HazardKind kind) => switch (kind) {
        HazardKind.speedCamera => 'Fotoradar',
        HazardKind.sectionControl => 'Odcinkowy pomiar prędkości',
        HazardKind.redLight => 'Kontrola czerwonego światła',
        HazardKind.levelCrossing => 'Przejazd kolejowy',
        HazardKind.sharpCurve => 'Ostry zakręt',
        HazardKind.dangerousJunction => 'Niebezpieczne skrzyżowanie',
        HazardKind.animalCrossing => 'Przejście dla zwierząt',
        HazardKind.looseGravel => 'Luźny żwir',
        HazardKind.slippery => 'Śliska nawierzchnia',
        HazardKind.unknown => 'Uwaga',
      };

  /// „Za 400 metrów fotoradar, ograniczenie 70”.
  ///
  /// Odległość idzie na początek, bo to ona decyduje, czy hamować teraz,
  /// czy dopiero za chwilę.
  String announcement(Hazard hazard, double distanceM, {ManeuverText? text}) {
    final distance = (text ?? const ManeuverText()).distance(distanceM);
    final base = 'Za $distance ${label(hazard.kind).toLowerCase()}';
    if (hazard.kind == HazardKind.sectionControl && hazard.lengthM != null) {
      final km = (hazard.lengthM! / 1000).toStringAsFixed(1);
      return '$base, $km kilometra';
    }
    if (hazard.maxspeedKmh != null) {
      return '$base, ograniczenie ${hazard.maxspeedKmh}';
    }
    return base;
  }
}
