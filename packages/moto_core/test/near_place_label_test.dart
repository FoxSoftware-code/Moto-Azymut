import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  test('isAtPlace blisko — punkt w miejscowości', () {
    const pos = LatLng(50.0, 20.0);
    const hit = RankedPlace(
      place: Place(position: pos, label: 'Strawczyn'),
      rank: 2,
    );
    expect(isAtPlace(pos, hit), isTrue);
  });

  test('isAtPlace dalej — tylko w pobliżu', () {
    const pos = LatLng(50.0, 20.0);
    const hit = RankedPlace(
      place: Place(position: LatLng(50.05, 20.05), label: 'Łopuszno'),
      rank: 2,
    );
    expect(isAtPlace(pos, hit), isFalse);
  });
}
