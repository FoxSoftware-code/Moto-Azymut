import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/data/route_library_store.dart';

SavedRoute _route(String id, double lat) => SavedRoute(
      id: id,
      name: 'Trasa $id',
      savedAt: DateTime.utc(2026, 10, 9),
      waypoints: [
        SavedWaypoint(position: LatLng(lat, 20.6), kind: WaypointKind.start),
        SavedWaypoint(position: LatLng(lat, 20.9), kind: WaypointKind.finish),
      ],
      profileId: 'curvy',
    );

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('biblioteka'));
  tearDown(() async => dir.delete(recursive: true));

  test('pierwszy zapis na świeżej instalacji, bez pliku biblioteki', () async {
    // Złapane dopiero na symulatorze iOS: pusta biblioteka była stałą
    // `const []`, więc pierwsza policzona trasa wywracała zapis.
    final store = RouteLibraryStore(File('${dir.path}/route_library.json'));
    await store.save(_route('a', 50.8));
    await store.save(_route('b', 50.9));
    await store.delete('a');

    expect((await store.list()).map((r) => r.id), ['b']);
  });

  test('ten sam plan nadpisuje wpis, zamiast dublować', () async {
    final file = File('${dir.path}/route_library.json');
    await RouteLibraryStore(file).save(_route('a', 50.8));

    // Nowy obiekt — lista wczytana z dysku też musi dać się zmieniać.
    final store = RouteLibraryStore(file);
    await store.save(_route('a2', 50.8));

    expect((await store.list()).map((r) => r.id), ['a2']);
  });
}
