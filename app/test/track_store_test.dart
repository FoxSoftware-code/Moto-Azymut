import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/data/track_store.dart';

void main() {
  test('round-trip zapisu i odczytu nagrania', () async {
    final dir = await Directory.systemTemp.createTemp('tracks_test');
    final store = TrackStore(dir);
    final started = DateTime.utc(2026, 8, 10, 9, 0);
    final track = RecordedTrack(
      id: 't1',
      name: 'Test',
      startedAt: started,
      endedAt: started.add(const Duration(hours: 1)),
      points: [
        TrackPoint(position: const LatLng(50.0, 20.0), time: started),
        TrackPoint(
          position: const LatLng(50.01, 20.01),
          time: started.add(const Duration(minutes: 30)),
        ),
      ],
    );
    expect(await store.save(track), isNull);
    final loaded = await store.byId('t1');
    expect(loaded, isNotNull);
    expect(loaded!.points.length, 2);
    final grid1 = await store.visitedGrid();
    expect(grid1.isEmpty, isFalse);
    await store.delete('t1');
    store.invalidateGrid();
    final grid2 = await store.visitedGrid();
    expect(grid2.isEmpty, isTrue);
    await dir.delete(recursive: true);
  });
}
