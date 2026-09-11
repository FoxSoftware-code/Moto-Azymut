import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

OfflineRegion _region(String id, double minLat, double minLon, double maxLat, double maxLon) =>
    OfflineRegion(
      id: id,
      name: id,
      bounds: BBox(minLat, minLon, maxLat, maxLon),
    );

void main() {
  final malopolska = _region('małopolskie', 49.4, 19.2, 50.5, 21.4);
  final podkarpackie = _region('podkarpackie', 49.0, 21.0, 50.9, 23.0);

  const coverage = RegionCoverage();

  test('trasa w środku regionu jest pokryta', () {
    final result = coverage.check(
      [const LatLng(50.0, 20.0), const LatLng(49.8, 20.4)],
      [malopolska],
    );
    expect(result.covered, isTrue);
    expect(result.uncoveredPoints, isEmpty);
    expect(result.usedRegions.single.id, 'małopolskie');
  });

  test('trasa poza pobranymi regionami daje komunikat, nie ciszę', () {
    final result = coverage.check([const LatLng(54.3, 18.6)], [malopolska]);
    expect(result.covered, isFalse);
    expect(result.uncoveredPoints, hasLength(1));
    // Zdanie („Pobierz region…”) składa aplikacja — tutaj pilnujemy tego,
    // z czego je składa: że w ogóle jest o czym mówić i że nie znamy regionu.
    expect(result.usedRegions, isEmpty);
  });

  test('trasa przez dwa pobrane regiony jest pokryta', () {
    final result = coverage.check(
      [const LatLng(50.0, 20.0), const LatLng(49.8, 22.0)],
      [malopolska, podkarpackie],
    );
    expect(result.covered, isTrue);
    expect(result.usedRegions, hasLength(2));
  });

  test('wyjście poza region niesie te regiony, których użyto', () {
    final result = coverage.check(
      [const LatLng(50.0, 20.0), const LatLng(52.2, 21.0)],
      [malopolska],
    );
    expect(result.covered, isFalse);
    // To z tej listy aplikacja składa „Trasa wychodzi poza pobrane regiony
    // (małopolskie)” — bez niej komunikat nie miałby czego wymienić.
    expect(result.usedRegions.single.id, 'małopolskie');
  });

  test('margines ostrzega, zanim trasa dotknie krawędzi wycinka', () {
    // Punkt formalnie w środku, ale 500 m od krawędzi — poza marginesem 2 km.
    final result = coverage.check([const LatLng(50.4955, 20.0)], [malopolska]);
    expect(result.covered, isFalse);
  });

  test('region mniejszy niż margines nie znika przez zapas', () {
    final tiny = _region('mały', 50.0, 20.0, 50.005, 20.005);
    final result = coverage.check([const LatLng(50.002, 20.002)], [tiny]);
    expect(result.covered, isTrue);
  });

  test('podpowiada, co dociągnąć z katalogu', () {
    final result = coverage.check([const LatLng(49.8, 22.5)], [malopolska]);
    final suggestion = coverage.suggest(
      result.uncoveredPoints,
      [malopolska, podkarpackie],
    );
    expect(suggestion.single.id, 'podkarpackie');
  });

  test('pusta trasa jest trywialnie pokryta', () {
    expect(coverage.check(const [], const []).covered, isTrue);
  });
}
