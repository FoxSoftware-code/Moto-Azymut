import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  test('formatNearPlaceLabel blisko — sama nazwa', () {
    const pos = LatLng(50.0, 20.0);
    const hit = RankedPlace(
      place: Place(position: pos, label: 'Strawczyn'),
      rank: 2,
    );
    expect(formatNearPlaceLabel(pos, hit), 'Strawczyn');
  });

  test('formatNearPlaceLabel dalej — k. miejscowości', () {
    const pos = LatLng(50.0, 20.0);
    const hit = RankedPlace(
      place: Place(position: LatLng(50.05, 20.05), label: 'Łopuszno'),
      rank: 2,
    );
    expect(formatNearPlaceLabel(pos, hit), 'k. Łopuszno');
  });

  test('waypointDisplayLabel bez nazwy — rola', () {
    expect(
      waypointDisplayLabel(
        const Waypoint(LatLng(50, 20), kind: WaypointKind.start),
        1,
      ),
      'Start',
    );
  });
}
