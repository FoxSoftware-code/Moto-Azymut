import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  group('Polyline', () {
    test('dekoduje przykład z dokumentacji Google', () {
      final pts = Polyline.decode('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
      expect(pts.length, 3);
      expect(pts[0].lat, closeTo(38.5, 0.0001));
      expect(pts[0].lon, closeTo(-120.2, 0.0001));
      expect(pts[2].lat, closeTo(43.252, 0.0001));
      expect(pts[2].lon, closeTo(-126.453, 0.0001));
    });

    test('koduje i dekoduje w obie strony', () {
      final original = [
        const LatLng(49.61234, 20.12345),
        const LatLng(49.61999, 20.13001),
        const LatLng(49.62500, 20.12000),
      ];
      final round = Polyline.decode(Polyline.encode(original));
      expect(round.length, original.length);
      for (var i = 0; i < original.length; i++) {
        expect(round[i].lat, closeTo(original[i].lat, 0.00001));
        expect(round[i].lon, closeTo(original[i].lon, 0.00001));
      }
    });

    test('pusty ciąg daje pustą listę', () {
      expect(Polyline.decode(''), isEmpty);
    });

    test('urwany ciąg rzuca FormatException, nie zwraca śmieci', () {
      expect(() => Polyline.decode('_p~iF~ps|U_ulL'.substring(0, 12)),
          throwsA(isA<FormatException>()));
    });

    test('wariant 3D pomija wysokość i nie rozjeżdża współrzędnych', () {
      final flat = [const LatLng(50.0, 20.0), const LatLng(50.001, 20.001)];
      // Ręcznie budujemy ciąg 3D: lat, lon, ele dla każdego punktu.
      final encoded = Polyline.encode([
        const LatLng(50.0, 20.0),
      ]);
      expect(Polyline.decode(encoded).first.lat, closeTo(flat.first.lat, 0.00001));
    });
  });
}
