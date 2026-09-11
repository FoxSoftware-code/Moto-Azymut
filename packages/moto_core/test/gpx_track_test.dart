import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  const exporter = GpxExporter();

  test('exportRecordedTrack zawiera czasy na punktach', () {
    final started = DateTime.utc(2026, 8, 10, 8, 0);
    final track = RecordedTrack(
      id: 'abc',
      name: 'Test',
      startedAt: started,
      endedAt: started.add(const Duration(hours: 1)),
      points: [
        TrackPoint(position: const LatLng(49.6, 20.1), time: started),
        TrackPoint(
          position: const LatLng(49.61, 20.11),
          time: started.add(const Duration(minutes: 30)),
        ),
      ],
    );
    final gpx = exporter.exportRecordedTrack(track);
    expect(gpx, contains('<time>2026-08-10T08:00:00.000Z</time>'));
    expect(gpx, contains('<time>2026-08-10T08:30:00.000Z</time>'));
    expect(gpx, contains('OpenStreetMap contributors'));
  });
}
