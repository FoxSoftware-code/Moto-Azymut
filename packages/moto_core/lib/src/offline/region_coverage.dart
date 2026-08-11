import '../geo.dart';

/// Region pobrany na telefon. Zakres bierze się z metadanych pliku,
/// nie z listy wpisanej w kod — regiony są sprawą instancji, nie aplikacji.
class OfflineRegion {
  const OfflineRegion({
    required this.id,
    required this.name,
    required this.bounds,
    this.sizeBytes,
    this.dataBuilt,
  });

  final String id;
  final String name;
  final BBox bounds;
  final int? sizeBytes;
  final String? dataBuilt;
}

/// Wynik sprawdzenia, czy trasa mieści się w pobranych regionach.
class CoverageResult {
  const CoverageResult({
    required this.covered,
    required this.uncoveredPoints,
    required this.usedRegions,
  });

  final bool covered;

  /// Punkty trasy, dla których nie ma żadnego pobranego regionu.
  final List<LatLng> uncoveredPoints;

  /// Regiony, które faktycznie były potrzebne.
  final List<OfflineRegion> usedRegions;

  /// Komunikat dla użytkownika. ARCHITECTURE mówi wprost: trasa przecinająca
  /// granicę regionu ma dawać **komunikat, nie cichy błąd**.
  String? get message {
    if (covered) return null;
    if (usedRegions.isEmpty) {
      return 'Ta trasa leży poza pobranymi regionami. '
          'Pobierz region obejmujący ten obszar.';
    }
    final names = usedRegions.map((r) => r.name).join(', ');
    return 'Trasa wychodzi poza pobrane regiony ($names). '
        'Pobierz sąsiedni region, żeby jechać dalej bez zasięgu.';
  }
}

/// Sprawdza pokrycie trasy danymi offline.
///
/// Świadomie operuje na prostokątach otaczających, a nie na granicach
/// administracyjnych: pobrany plik i tak jest wycinkiem prostokątnym,
/// a użytkownikowi wystarczy wiedzieć, że **czegoś brakuje**, zanim
/// straci zasięg.
class RegionCoverage {
  const RegionCoverage({this.marginM = 2000});

  /// Zapas przy krawędzi. Trasa biegnąca dokładnie po granicy wycinka
  /// bywa policzona po sąsiedniej stronie, więc lepiej ostrzec wcześniej.
  final double marginM;

  CoverageResult check(List<LatLng> points, List<OfflineRegion> regions) {
    if (points.isEmpty) {
      return const CoverageResult(covered: true, uncoveredPoints: [], usedRegions: []);
    }
    final shrunk = [
      for (final r in regions) (r, _shrink(r.bounds)),
    ];
    final uncovered = <LatLng>[];
    final used = <OfflineRegion>{};

    for (final p in points) {
      OfflineRegion? hit;
      for (final entry in shrunk) {
        if (entry.$2.contains(p)) {
          hit = entry.$1;
          break;
        }
      }
      if (hit == null) {
        uncovered.add(p);
      } else {
        used.add(hit);
      }
    }

    return CoverageResult(
      covered: uncovered.isEmpty,
      uncoveredPoints: uncovered,
      usedRegions: used.toList(),
    );
  }

  /// Zapas nie może wywrócić prostokąta na drugą stronę — przy regionie
  /// mniejszym niż margines zostawiamy jego oryginalny zakres.
  BBox _shrink(BBox b) {
    final shrunk = b.padded(-marginM);
    if (shrunk.minLat >= shrunk.maxLat || shrunk.minLon >= shrunk.maxLon) {
      return b;
    }
    return shrunk;
  }

  /// Które regiony z katalogu warto dociągnąć, żeby trasa się zmieściła.
  List<OfflineRegion> suggest(
    List<LatLng> uncoveredPoints,
    List<OfflineRegion> catalog,
  ) {
    final needed = <OfflineRegion>{};
    for (final p in uncoveredPoints) {
      for (final r in catalog) {
        if (r.bounds.contains(p)) needed.add(r);
      }
    }
    return needed.toList();
  }
}
