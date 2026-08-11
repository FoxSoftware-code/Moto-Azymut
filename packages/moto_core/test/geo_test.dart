import 'dart:math' as math;

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  group('haversine', () {
    test('Warszawa - Kraków to ok. 252 km', () {
      final d = haversine(const LatLng(52.2297, 21.0122), const LatLng(50.0647, 19.9450));
      expect(d / 1000, closeTo(252, 5));
    });

    test('zero dla tego samego punktu', () {
      expect(haversine(const LatLng(50, 20), const LatLng(50, 20)), 0);
    });
  });

  group('destination + bearing', () {
    test('są względem siebie odwrotne', () {
      const start = LatLng(49.5, 20.1);
      final target = destination(start, 15000, 137);
      expect(haversine(start, target), closeTo(15000, 1));
      expect(bearing(start, target), closeTo(137, 0.5));
    });

    test('północ zwiększa szerokość, wschód długość', () {
      const start = LatLng(50, 20);
      expect(destination(start, 1000, 0).lat, greaterThan(start.lat));
      expect(destination(start, 1000, 90).lon, greaterThan(start.lon));
    });

    test('pełny obrót wraca do punktu wyjścia', () {
      const start = LatLng(50, 20);
      var p = start;
      for (var i = 0; i < 4; i++) {
        p = destination(p, 1000, i * 90.0);
      }
      expect(haversine(start, p), lessThan(5));
    });
  });

  group('curvature', () {
    test('prosta ma 1.0', () {
      final pts = [for (var i = 0; i < 10; i++) LatLng(50, 20 + i * 0.001)];
      expect(curvature(pts), closeTo(1.0, 0.001));
    });

    test('półokrąg ma 2/pi', () {
      const r = 5000.0;
      const center = LatLng(50, 20);
      final pts = [
        for (var i = 0; i <= 60; i++) destination(center, r, i * 3.0),
      ];
      expect(curvature(pts), closeTo(2 / math.pi, 0.01));
    });

    test('nigdy powyżej 1', () {
      expect(curvature([const LatLng(50, 20), const LatLng(50, 20)]), lessThanOrEqualTo(1.0));
    });
  });

  group('metersPerDegreeLon', () {
    test('kurczy się wraz z szerokością', () {
      expect(metersPerDegreeLon(0), closeTo(111132, 1));
      expect(metersPerDegreeLon(50), closeTo(111132 * 0.6428, 10));
      expect(metersPerDegreeLon(60), lessThan(metersPerDegreeLon(50)));
    });
  });

  group('closestOnPath', () {
    final path = [
      const LatLng(50.000, 20.000),
      const LatLng(50.000, 20.010),
      const LatLng(50.010, 20.010),
    ];

    test('punkt na trasie ma odległość ~0', () {
      final r = closestOnPath(const LatLng(50.000, 20.005), path);
      expect(r.distanceM, lessThan(1));
      expect(r.segmentIndex, 0);
    });

    test('odchyłka od trasy jest mierzona w metrach', () {
      final r = closestOnPath(const LatLng(50.0009, 20.005), path);
      expect(r.distanceM, closeTo(100, 5));
    });

    test('wskazuje właściwy odcinek', () {
      final r = closestOnPath(const LatLng(50.009, 20.0105), path);
      expect(r.segmentIndex, 1);
    });
  });

  group('BBox', () {
    test('obejmuje wszystkie punkty', () {
      final b = BBox.of([const LatLng(50, 20), const LatLng(51, 19), const LatLng(49.5, 21)]);
      expect(b.minLat, 49.5);
      expect(b.maxLon, 21);
      expect(b.contains(const LatLng(50, 20)), isTrue);
      expect(b.contains(const LatLng(48, 20)), isFalse);
    });

    test('padded rozszerza o zadaną liczbę metrów', () {
      final b = BBox.of([const LatLng(50, 20)]).padded(1000);
      expect(haversine(const LatLng(50, 20), LatLng(b.maxLat, 20)), closeTo(1000, 20));
    });
  });
}
