import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  test('parseSurfaceRuns grupuje odcinki', () {
    const pts = [
      LatLng(50.0, 20.0),
      LatLng(50.01, 20.0),
      LatLng(50.02, 20.0),
      LatLng(50.03, 20.0),
    ];
    final details = {
      'surface': [
        [0, 1, 'asphalt'],
        [1, 3, 'gravel'],
      ],
    };
    final runs = parseSurfaceRuns(details, pts);
    expect(runs.length, 2);
    expect(runs.first.band, SurfaceBand.paved);
    expect(runs.last.band, SurfaceBand.gravel);
  });

  test('parseSpeedLimits rozpoznaje km/h i mph', () {
    const pts = [LatLng(50, 20), LatLng(50.01, 20), LatLng(50.02, 20)];
    final details = {
      'max_speed': [
        [0, 1, '50'],
        [1, 2, '30 mph'],
      ],
    };
    final limits = parseSpeedLimits(details, pts);
    expect(limits.first.limitKmh, 50);
    expect(limits.last.limitKmh, 48);
  });

  test('nearestSegment znajduje odcinek', () {
    const pts = [LatLng(50, 20), LatLng(50.01, 20), LatLng(50.02, 20)];
    final hit = nearestSegment(const LatLng(50.005, 20.0001), pts);
    expect(hit.segmentIndex, 0);
    expect(hit.distanceM, lessThan(200));
  });
}
