import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  test('filtruje punkty bliżej niż minDistanceM', () {
    final rec = TrackRecorder(minDistanceM: 15);
    rec.start(const LatLng(50.0, 20.0));
    expect(rec.addSample(const LatLng(50.00001, 20.00001)), isFalse);
    expect(rec.points.length, 1);
  });

  test('upraszcza geometrię przy zapisie', () {
    final rec = TrackRecorder(minDistanceM: 1, simplifyToleranceM: 50);
    rec.start(const LatLng(50.0, 20.0));
    for (var i = 1; i <= 20; i++) {
      rec.addSample(LatLng(50.0 + i * 0.001, 20.0 + i * 0.001));
    }
    final track = rec.finish(id: 't1');
    expect(track, isNotNull);
    expect(track!.points.length, lessThan(20));
    expect(track.points.length, greaterThanOrEqualTo(2));
  });

  test('pause i resume zachowują punkty', () {
    final rec = TrackRecorder(minDistanceM: 1);
    rec.start(const LatLng(50.0, 20.0));
    rec.addSample(const LatLng(50.01, 20.01));
    rec.pause();
    expect(rec.isRecording, isFalse);
    expect(rec.isActive, isTrue);
    rec.resume(const LatLng(50.02, 20.02));
    expect(rec.isRecording, isTrue);
    expect(rec.points.length, greaterThanOrEqualTo(3));
  });
}
