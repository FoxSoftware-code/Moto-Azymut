import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_azymut/src/data/sqlite_corridor_source.dart';
import 'package:sqlite3/sqlite3.dart';

/// Parzystość z instancją.
///
/// Ten sam golden czyta `tests/test_corridor_parity.py`, który generuje go
/// z `corridor_server.Corridors.near`. Aplikacja snapuje punkty do środków
/// korytarzy, więc inna kolejność wyników tutaj znaczyłaby inną trasę
/// policzoną z zasięgiem i bez niego — przy tej samej bazie i tym samym
/// punkcie. Jeden plik dla dwóch implementacji to jedyny sposób, żeby nie
/// rozjechały się po cichu.
const _goldenPath = '../tests/fixtures/corridors_parity.json';

/// Schemat 1:1 z `scripts/curvature_index.py`.
const _schema = '''
CREATE TABLE corridors (
  id            INTEGER PRIMARY KEY,
  way_id        INTEGER NOT NULL,
  name          TEXT,
  ref           TEXT,
  road_class    TEXT,
  surface       TEXT,
  length_m      REAL NOT NULL,
  curvature     REAL NOT NULL,
  beeline_ratio REAL NOT NULL,
  mid_lat       REAL NOT NULL,
  mid_lon       REAL NOT NULL,
  geometry      TEXT NOT NULL
);
CREATE VIRTUAL TABLE corridors_rtree USING rtree(
  id, min_lon, max_lon, min_lat, max_lat
);
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
''';

Map<String, Object?> _golden() {
  final file = File(_goldenPath);
  if (!file.existsSync()) {
    fail('brak goldena $_goldenPath — uruchom '
        'MOTO_UPDATE_GOLDEN=1 python3 -m unittest tests.test_corridor_parity');
  }
  return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
}

String _buildDb(Directory dir, List<Object?> corridors) {
  final path = '${dir.path}/corridors.sqlite';
  final db = sqlite3.open(path);
  db.execute(_schema);
  for (final raw in corridors) {
    final c = raw as Map<String, Object?>;
    final lat = (c['mid_lat'] as num).toDouble();
    final lon = (c['mid_lon'] as num).toDouble();
    db.execute(
      'INSERT INTO corridors (id, way_id, name, ref, road_class, surface,'
      ' length_m, curvature, beeline_ratio, mid_lat, mid_lon, geometry)'
      ' VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        c['id'],
        (c['id'] as int) * 100,
        c['name'],
        null,
        c['road_class'],
        c['surface'],
        c['length_m'],
        c['curvature'],
        c['curvature'],
        lat,
        lon,
        '',
      ],
    );
    db.execute('INSERT INTO corridors_rtree VALUES (?,?,?,?,?)',
        [c['id'], lon - 0.01, lon + 0.01, lat - 0.01, lat + 0.01]);
  }
  db.dispose();
  return path;
}

void main() {
  late Directory dir;
  late String dbPath;
  late Map<String, Object?> golden;
  late SqliteCorridorSource source;

  setUpAll(() {
    golden = _golden();
    dir = Directory.systemTemp.createTempSync('moto_corridors_test');
    dbPath = _buildDb(dir, golden['corridors'] as List<Object?>);
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  setUp(() => source = SqliteCorridorSource.open(dbPath));
  tearDown(() => source.close());

  test('R-tree jest dostępny w SQLite, z którym idzie aplikacja', () {
    // Systemowy SQLite Androida nie gwarantuje SQLITE_ENABLE_RTREE - stąd
    // sqlite3_flutter_libs zamiast sqflite. Gdyby ta zależność się zmieniła,
    // ten test padnie tutaj, a nie na czyimś telefonie w Bieszczadach.
    expect(source.count, (golden['corridors'] as List).length);
  });

  test('wyniki zgadzają się z instancją co do kolejności', () async {
    for (final raw in golden['cases'] as List<Object?>) {
      final testCase = raw as Map<String, Object?>;
      final query = testCase['query'] as Map<String, Object?>;
      final oczekiwane = [
        for (final id in testCase['ids'] as List<Object?>) id as int,
      ];

      final hits = await source.near(
        LatLng(
          (query['lat'] as num).toDouble(),
          (query['lon'] as num).toDouble(),
        ),
        (query['radius_m'] as num).toDouble(),
        limit: query['limit'] as int,
        maxCurvature: (query['max_curvature'] as num).toDouble(),
      );

      expect(
        [for (final c in hits) c.id],
        oczekiwane,
        reason: 'zapytanie $query rozjechało się z corridor_server.py',
      );
    }
  });

  test('rekord niesie pola, których używa generator pętli', () async {
    final hits = await source.near(const LatLng(50.86, 20.63), 15000);

    final first = hits.first;
    expect(first.id, 1);
    expect(first.name, 'Przelecz');
    expect(first.roadClass, 'tertiary');
    expect(first.surface, 'asphalt');
    expect(first.curvature, closeTo(0.71, 1e-9));
    expect(first.lengthM, closeTo(1800.0, 1e-9));
    // Środek korytarza — do niego snapuje LoopPlanner.
    expect(first.mid.lat, closeTo(50.900, 1e-9));
    expect(first.mid.lon, closeTo(20.700, 1e-9));
  });

  test('domyślny próg krętości jest ten sam co na instancji', () async {
    // corridor_server.py: max_curvature domyślnie 0.92.
    final hits = await source.near(const LatLng(50.86, 20.63), 50000, limit: 100);

    expect([for (final c in hits) c.id], isNot(contains(7)),
        reason: 'korytarz 0.97 jest ponad domyślnym progiem');
  });

  test('sufity argumentów są te same co na instancji', () async {
    // Promień ponad MAX_RADIUS_M i limit ponad MAX_LIMIT mają być przycięte,
    // a nie odrzucone - inaczej to samo wywołanie działałoby przez HTTP,
    // a padało lokalnie.
    final hits = await source.near(
      const LatLng(50.86, 20.63),
      999999,
      limit: 9999,
      maxCurvature: 1.0,
    );

    expect(hits, isNotEmpty);
    expect(hits.length, lessThanOrEqualTo(100));
  });

  test('pusta okolica to pusta lista, nie wyjątek', () async {
    expect(await source.near(const LatLng(50.0, 19.0), 15000), isEmpty);
  });

  test('plik, który nie jest bazą korytarzy, mówi to wprost', () {
    final obcy = '${dir.path}/obca.sqlite';
    sqlite3.open(obcy)
      ..execute('CREATE TABLE cokolwiek (x INTEGER)')
      ..dispose();

    // Wołający ma zostać przy źródle z instancji zamiast dostawać pustkę
    // nieodróżnialną od „nie ma tu krętych dróg”.
    expect(
      () => SqliteCorridorSource.open(obcy),
      throwsA(isA<CorridorDatabaseException>()),
    );
  });

  test('zamknięte źródło nie wywraca planowania', () async {
    source.close();

    expect(await source.near(const LatLng(50.86, 20.63), 15000), isEmpty);
    source.close(); // powtórne zamknięcie jest bez skutków
  });
}
