import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  group('RouteSummary', () {
    test('to jedyne, co dostaje model językowy — bez surowej geometrii', () {
      final route = Route(
        points: [const LatLng(49.6, 20.1), const LatLng(49.7, 20.2)],
        distanceM: 187400,
        durationS: 12600,
        ascendM: 2140,
        profileId: 'curvy_hills',
      );
      final json = route.summary.toJson();
      expect(json['distance_km'], '187.4');
      expect(json['duration_min'], 210);
      expect(json['profile'], 'curvy_hills');
      expect(json['ascend_m'], 2140);
      // Współrzędne trasy nie mogą wyciec do promptu jako materiał
      // do „poprawiania” przez model.
      expect(json.keys, isNot(contains('points')));
    });
  });

  group('TripIntent', () {
    test('parsuje strukturę zwróconą przez model', () {
      final intent = TripIntent.fromJson({
        'max_km': 250,
        'days': 2,
        'poi_tags': ['zamek', 'widok'],
        'avoid': ['motorway'],
        'profile': 'curvy',
        'round_trip': true,
      });
      expect(intent.maxKm, 250);
      expect(intent.days, 2);
      expect(intent.poiTags, ['zamek', 'widok']);
      expect(intent.roundTrip, isTrue);
    });

    test('braki w odpowiedzi modelu nie wywracają parsowania', () {
      final intent = TripIntent.fromJson({});
      expect(intent.days, 1);
      expect(intent.poiTags, isEmpty);
      expect(intent.start, isNull);
    });
  });

  group('NoopAiProvider', () {
    test('jest wyłączony i mówi o tym wprost', () async {
      const ai = NoopAiProvider();
      expect(ai.isEnabled, isFalse);
      expect(() => ai.parseIntent('cokolwiek'), throwsStateError);
    });
  });

  group('Route', () {
    test('krętość liczona z geometrii', () {
      final straight = Route(
          points: [for (var i = 0; i < 10; i++) LatLng(50, 20 + i * 0.001)],
          distanceM: 700,
          durationS: 60);
      expect(straight.curvatureRatio, closeTo(1.0, 0.01));
    });
  });
}
