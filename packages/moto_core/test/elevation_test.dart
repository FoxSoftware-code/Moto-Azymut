import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Golden dzielony z `tests/test_elevation_parity.py`. Plik binarny pisze
/// generator w Pythonie, a czyta go klasa z rdzenia — bez wspólnego
/// fixture'a te dwie implementacje rozjechałyby się po cichu, a objawem
/// byłyby przewyższenia wzięte znikąd.
final _fixtureDir = Directory('../../tests/fixtures');

/// Raster o znanym profilu, bez dziur: wysokość rośnie z każdym punktem
/// o zadany krok. Testy progu szumu potrzebują terenu, który sam
/// kontrolują co do metra.
class _Ramp implements ElevationSource {
  _Ramp(this.values);

  final List<double?> values;
  int _i = 0;

  @override
  double? at(LatLng p) => values[_i++ % values.length];
}

void main() {
  group('RasterElevationSource', () {
    late RasterElevationSource raster;
    late Map<String, Object?> golden;

    setUpAll(() {
      final bytes = File('${_fixtureDir.path}/elevation_sample.bin').readAsBytesSync();
      golden = jsonDecode(
        File('${_fixtureDir.path}/elevation_sample.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final parsed = RasterElevationSource.parse(bytes);
      expect(parsed, isNotNull, reason: 'fixture nie sparsował się jako raster');
      raster = parsed!;
    });

    test('nagłówek zgadza się z tym, co zapisał generator', () {
      final bbox = golden['bbox']! as Map<String, Object?>;
      expect(raster.width, golden['width']);
      expect(raster.height, golden['height']);
      expect(raster.minLat, closeTo(bbox['min_lat']! as double, 1e-9));
      expect(raster.minLon, closeTo(bbox['min_lon']! as double, 1e-9));
      expect(raster.maxLat, closeTo(bbox['max_lat']! as double, 1e-9));
      expect(raster.maxLon, closeTo(bbox['max_lon']! as double, 1e-9));
    });

    test('odczyty zgadzają się z implementacją referencyjną', () {
      final samples = golden['samples']! as List;
      for (final raw in samples) {
        final s = raw as Map<String, Object?>;
        final point = LatLng(s['lat']! as double, s['lon']! as double);
        final expected = s['elevation_m'] as num?;
        final actual = raster.at(point);
        if (expected == null) {
          expect(actual, isNull, reason: 'oczekiwano braku danych w $point');
        } else {
          // Porównanie z tolerancją, nie na równość bitową: obie strony
          // liczą interpolację w double, a kolejność działań w Pythonie
          // i Darcie nie musi być identyczna co do ostatniego bitu.
          expect(actual, isNotNull, reason: 'brak odczytu w $point');
          expect(actual!, closeTo(expected.toDouble(), 1e-6));
        }
      }
    });

    test('dziura w danych to brak odczytu, nie poziom morza', () {
      // Zero znaczyłoby „nad brzegiem Bałtyku”, a to jest środek
      // województwa — patrz `HOLE` w teście Pythona.
      expect(raster.at(const LatLng(50.15, 20.15)), isNull);
    });

    test('punkt poza prostokątem rastra nie jest zgadywany', () {
      expect(raster.covers(const LatLng(50.50, 20.15)), isFalse);
      expect(raster.at(const LatLng(50.50, 20.15)), isNull);
    });

    test('plik, który nie jest rastrem, daje null zamiast wyjątku', () {
      // Obcięte pobieranie albo podmieniony plik nie mają prawa wywalić
      // aplikacji w środku planowania.
      expect(RasterElevationSource.parse(Uint8List(10)), isNull);
      expect(
        RasterElevationSource.parse(Uint8List.fromList(List.filled(200, 7))),
        isNull,
      );
    });

    test('obcięty plik z poprawnym nagłówkiem też jest odrzucany', () {
      final bytes = File('${_fixtureDir.path}/elevation_sample.bin').readAsBytesSync();
      final truncated = Uint8List.sublistView(bytes, 0, bytes.length ~/ 2);
      expect(RasterElevationSource.parse(truncated), isNull);
    });
  });

  group('elevationGain', () {
    /// Trasa o tylu punktach, ile próbek ma podać źródło. Same
    /// współrzędne nie mają znaczenia — [_Ramp] oddaje kolejne wartości.
    List<LatLng> route(int n) =>
        [for (var i = 0; i < n; i++) LatLng(50.0 + i * 1e-4, 20.0)];

    test('płaski teren to zero podjazdu, a nie zsumowany szum', () {
      // Rzecz, dla której próg w ogóle istnieje: raster 9-sekundowy ma
      // szum rzędu metra, a trasa ma tysiące punktów. Bez progu wychodzi
      // kilkaset metrów podjazdu na płaskim.
      final noisy = <double?>[
        for (var i = 0; i < 200; i++) 300.0 + (i.isEven ? 1.5 : -1.5),
      ];
      final gain = elevationGain(route(noisy.length), _Ramp(noisy));

      expect(gain, isNotNull);
      expect(gain!.ascend, 0);
      expect(gain.descend, 0);
    });

    test('realny podjazd i zjazd są liczone osobno', () {
      final profile = <double?>[
        100, 150, 200, 250, 300, // +200
        250, 200, 150, // -150
      ];
      final gain = elevationGain(route(profile.length), _Ramp(profile))!;

      expect(gain.ascend, closeTo(200, 1e-9));
      expect(gain.descend, closeTo(150, 1e-9));
    });

    test('szum na podjeździe nie dokłada metrów', () {
      // Ten sam przewyższenie co wyżej, tylko z drganiem poniżej progu
      // na każdym kroku. Wynik ma być taki sam.
      final profile = <double?>[100, 101, 150, 149, 200, 201, 250, 249, 300];
      final gain = elevationGain(route(profile.length), _Ramp(profile))!;

      expect(gain.ascend, closeTo(200, 1e-9));
      expect(gain.descend, 0);
    });

    test('trasa w większości poza rastrem nie dostaje przewyższeń', () {
      // Dwie próbki i pusto dookoła to nie jest profil trasy. Liczba
      // policzona z takiego ogryzka wyglądałaby jak pełna wiedza.
      final sparse = <double?>[100, 300, null, null, null, null, null, null, null, null];
      expect(elevationGain(route(sparse.length), _Ramp(sparse)), isNull);
    });

    test('trasa bez ani jednej próbki to null, nie zero', () {
      final empty = <double?>[null, null, null, null];
      expect(elevationGain(route(empty.length), _Ramp(empty)), isNull);
    });

    test('jeden punkt to nie trasa', () {
      expect(elevationGain([const LatLng(50.0, 20.0)], _Ramp([100])), isNull);
    });
  });

  group('elevationSamples', () {
    test('zwraca próbki co stepM', () {
      final points = [
        for (var i = 0; i < 20; i++) LatLng(50.0 + i * 0.01, 20.0),
      ];
      final samples = elevationSamples(points, _Ramp(List.filled(100, 100.0)),
          stepM: 500)!;
      expect(samples.length, greaterThan(1));
      expect(samples.first.distanceM, 0);
    });
  });
}
