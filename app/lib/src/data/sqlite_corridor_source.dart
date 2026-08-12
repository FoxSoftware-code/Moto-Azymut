import 'dart:math' as math;

import 'package:moto_core/moto_core.dart';
import 'package:sqlite3/sqlite3.dart';

/// Krete korytarze z bazy leżącej **na telefonie**.
///
/// Ta sama baza, którą instancja serwuje przez `/corridors`, tylko w wersji
/// mobilnej (`curvy_corridors_<region>_mobile.sqlite`, bez kolumny
/// `geometry`). Odpowiednik [HttpCorridorSource] bez sieci.
///
/// Zapytanie jest **odtworzeniem** `Corridors.near` ze
/// `scripts/corridor_server.py` — łącznie ze stałymi w [_bbox], kolejnością
/// sortowania i sufitami. To nie jest przesada: generator pętli snapuje
/// punkty do środków korytarzy, więc rozjazd tutaj oznaczałby inną trasę
/// policzoną z zasięgiem i bez niego, przy tej samej bazie i tym samym
/// punkcie. Golden fixture w testach pilnuje, żeby obie implementacje nie
/// rozjechały się po cichu.
class SqliteCorridorSource implements CorridorSource {
  SqliteCorridorSource._(this._db, this._near);

  /// Otwiera bazę tylko do odczytu.
  ///
  /// Rzuca [SqliteException] albo [CorridorDatabaseException], gdy pliku nie
  /// da się otworzyć albo nie wygląda on jak baza korytarzy — wołający ma
  /// wtedy zostać przy źródle z instancji, zamiast dostawać pustkę
  /// nieodróżnialną od „w tej okolicy nie ma krętych dróg”.
  factory SqliteCorridorSource.open(String path) {
    // `mode=ro` jak w corridor_server.py: pipeline może podmienić plik pod
    // spodem, ale aplikacja nie ma prawa go tknąć.
    final db = sqlite3.open('file:$path?mode=ro', uri: true);
    try {
      // R-tree bywa nieobecny w systemowym SQLite — dlatego ten pakiet
      // kompiluje własny. Sprawdzamy to przy otwarciu, a nie przy pierwszym
      // planowaniu trasy w terenie.
      db.select('SELECT id FROM corridors_rtree LIMIT 1');
      db.select('SELECT id, curvature, mid_lat, mid_lon FROM corridors LIMIT 1');
    } on SqliteException catch (e) {
      db.dispose();
      throw CorridorDatabaseException(path, e.message);
    }
    // Zapytanie przygotowane raz: LoopPlanner robi ich kilkadziesiąt na
    // jedną pętlę, a każde parsowanie SQL-a to koszt liczony w tym samym
    // rzędzie, co samo wyszukanie po R-tree.
    final near = db.prepare('''
      SELECT c.id, c.curvature, c.length_m, c.mid_lat, c.mid_lon,
             c.name, c.road_class, c.surface
        FROM corridors_rtree r
        JOIN corridors c ON c.id = r.id
       WHERE r.max_lat >= ? AND r.min_lat <= ?
         AND r.max_lon >= ? AND r.min_lon <= ?
         AND c.curvature <= ?
    ''');
    return SqliteCorridorSource._(db, near);
  }

  final Database _db;
  final PreparedStatement _near;

  /// Sufity z `corridor_server.py`. Instancja pilnuje ich, bo jest usługą
  /// publiczną; tutaj chodzi o to, żeby te same argumenty dawały te same
  /// wyniki po obu stronach.
  static const _maxLimit = 100;
  static const _maxRadiusM = 50000.0;
  static const _defaultMaxCurvature = 0.92;

  bool _closed = false;

  /// Ile korytarzy ma ta baza. Do ekranu regionów i do diagnostyki.
  int get count =>
      _db.select('SELECT count(*) AS n FROM corridors').first['n'] as int;

  @override
  Future<List<Corridor>> near(
    LatLng center,
    double radiusM, {
    int limit = 20,
    double? maxCurvature,
  }) async {
    if (_closed) return const [];
    final radius = radiusM.clamp(1.0, _maxRadiusM);
    final take = limit.clamp(1, _maxLimit);
    final curvature = maxCurvature ?? _defaultMaxCurvature;

    final box = _bbox(center, radius);
    final rows = _near.select([
      box.minLat,
      box.maxLat,
      box.minLon,
      box.maxLon,
      curvature,
    ]);

    // R-tree odsiewa gruby materiał prostokątem; dokładny dystans liczymy
    // dopiero dla trafień. `haversine` z rdzenia, nie własny — obie strony
    // mają mierzyć tak samo.
    final hits = <(double, double, Row)>[];
    for (final row in rows) {
      final mid = LatLng(row['mid_lat'] as double, row['mid_lon'] as double);
      final d = haversine(center, mid);
      if (d <= radius) hits.add((row['curvature'] as double, d, row));
    }
    // Najpierw krętość, przy remisie bliżej — jak w InMemoryCorridorSource
    // i w corridor_server.py. Odwrotna kolejność zawsze wygrywałaby
    // osiedlem pod domem zamiast drogą w górach.
    hits.sort((a, b) {
      final byCurve = a.$1.compareTo(b.$1);
      return byCurve != 0 ? byCurve : a.$2.compareTo(b.$2);
    });

    return [
      for (final hit in hits.take(take))
        Corridor(
          id: hit.$3['id'] as int,
          curvature: hit.$1,
          lengthM: (hit.$3['length_m'] as num).toDouble(),
          mid: LatLng(
            hit.$3['mid_lat'] as double,
            hit.$3['mid_lon'] as double,
          ),
          name: hit.$3['name'] as String?,
          roadClass: hit.$3['road_class'] as String?,
          surface: hit.$3['surface'] as String?,
        ),
    ];
  }

  /// Prostokąt otaczający okrąg — te same stałe co `bbox()` w
  /// `corridor_server.py`, łącznie z podłogą na cosinusie.
  static _BBox _bbox(LatLng center, double radiusM) {
    const degPerMeter = 111320.0;
    final dLat = radiusM / degPerMeter;
    // Na biegunie cos(lat) → 0 i szerokość okna leci do nieskończoności.
    // Nikt tam nie jeździ motocyklem, ale dzielenie przez zero i tak boli.
    final scale = _cos(center.lat).clamp(0.01, 1.0);
    final dLon = radiusM / (degPerMeter * scale);
    return _BBox(
      center.lat - dLat,
      center.lat + dLat,
      center.lon - dLon,
      center.lon + dLon,
    );
  }

  static double _cos(double degrees) => math.cos(degrees * math.pi / 180);

  void close() {
    if (_closed) return;
    _closed = true;
    _near.dispose();
    _db.dispose();
  }
}

class _BBox {
  const _BBox(this.minLat, this.maxLat, this.minLon, this.maxLon);

  final double minLat;
  final double maxLat;
  final double minLon;
  final double maxLon;
}

/// Plik jest, ale nie jest bazą korytarzy — albo SQLite nie ma R-tree.
class CorridorDatabaseException implements Exception {
  const CorridorDatabaseException(this.path, this.reason);

  final String path;
  final String reason;

  @override
  String toString() => 'Baza korytarzy $path jest nieczytelna: $reason';
}
