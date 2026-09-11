import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  final route = SavedRoute(
    id: 'abc123',
    name: 'Dom → Bieszczady',
    savedAt: DateTime.utc(2026, 8, 10, 12, 0),
    starred: true,
    profileId: 'curvy',
    tuning: const ProfileTuning(curviness: 0.7, detourTolerance: 0.4),
    avoid: const ['motorways'],
    waypoints: const [
      SavedWaypoint(
        position: LatLng(50.0, 20.0),
        name: 'Dom',
        kind: WaypointKind.start,
      ),
      SavedWaypoint(
        position: LatLng(49.5, 22.5),
        kind: WaypointKind.finish,
      ),
    ],
    routePoints: const [
      LatLng(50.0, 20.0),
      LatLng(49.8, 21.0),
      LatLng(49.5, 22.5),
    ],
  );

  test('roundtrip JSON', () {
    final encoded = SavedRoute.encodeList([route]);
    final back = SavedRoute.decodeList(encoded);
    expect(back.length, 1);
    expect(back.first.name, route.name);
    expect(back.first.starred, isTrue);
    expect(back.first.waypoints.length, 2);
    expect(back.first.routePoints.length, 3);
    expect(back.first.tuning.curviness, closeTo(0.7, 0.001));
  });

  test('toWaypoints i toRoute', () {
    expect(route.toWaypoints().length, 2);
    final geometry = route.toRoute();
    expect(geometry, isNotNull);
    expect(geometry!.points.length, 3);
  });
}
