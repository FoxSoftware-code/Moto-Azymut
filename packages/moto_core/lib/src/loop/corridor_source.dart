import '../geo.dart';

/// Odcinek kręty z bazy `curvy_corridors_<region>.sqlite`.
/// Ten sam rekord, który wypluwa `scripts/curvature_index.py`.
class Corridor {
  const Corridor({
    required this.id,
    required this.curvature,
    required this.lengthM,
    required this.mid,
    this.name,
    this.roadClass,
    this.surface,
  });

  final int id;

  /// Linia prosta / długość. **Im niżej, tym kręciej.**
  final double curvature;
  final double lengthM;

  /// Środek korytarza — to do niego snapujemy punkt okręgu.
  final LatLng mid;
  final String? name;
  final String? roadClass;
  final String? surface;
}

/// Dostęp do bazy korytarzy. Implementacja z SQLite siedzi w aplikacji
/// (rdzeń nie zna `sqflite`), a testy podstawiają wersję pamięciową.
abstract class CorridorSource {
  Future<List<Corridor>> near(
    LatLng center,
    double radiusM, {
    int limit,
    double? maxCurvature,
  });
}

/// Implementacja pamięciowa — do testów i do małych regionów.
class InMemoryCorridorSource implements CorridorSource {
  InMemoryCorridorSource(this.corridors);

  final List<Corridor> corridors;

  @override
  Future<List<Corridor>> near(
    LatLng center,
    double radiusM, {
    int limit = 20,
    double? maxCurvature,
  }) async {
    final hits = <(double, Corridor)>[];
    for (final c in corridors) {
      if (maxCurvature != null && c.curvature > maxCurvature) continue;
      final d = haversine(center, c.mid);
      if (d <= radiusM) hits.add((d, c));
    }
    // Najpierw krętość, przy remisie bliżej. Odwrotna kolejność dawałaby
    // zawsze to samo osiedle pod domem zamiast drogi w górach.
    hits.sort((a, b) {
      final byCurve = a.$2.curvature.compareTo(b.$2.curvature);
      return byCurve != 0 ? byCurve : a.$1.compareTo(b.$1);
    });
    return [for (final h in hits.take(limit)) h.$2];
  }
}
