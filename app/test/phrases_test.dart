import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/src/text/pl_phrases.dart';

core.Instruction _i({
  required int sign,
  String text = '',
  String? streetName,
  int? exitNumber,
}) =>
    core.Instruction(
      sign: sign,
      text: text,
      distanceM: 0,
      durationS: 0,
      pointIndex: 0,
      streetName: streetName,
      exitNumber: exitNumber,
    );

void main() {
  // Te testy przyszły z rdzenia razem ze zdaniami. Rdzeń mówi teraz KIEDY
  // się odezwać i CZEGO dotyczy zapowiedź; brzmienie jest sprawą tej warstwy.
  group('PlManeuverPhrases — odmiana odległości', () {
    const t = PlManeuverPhrases();

    test('metry zaokrąglane tak, jak mówi człowiek', () {
      expect(t.distance(287), '300 metrów');
      expect(t.distance(120), '100 metrów');
      expect(t.distance(46), '50 metrów');
    });

    test('polska odmiana przez liczbę', () {
      expect(t.distance(1000), '1 kilometr');
      expect(t.distance(2000), '2 kilometry');
      expect(t.distance(5000), '5 kilometrów');
      // 12 i 22 to klasyczna pułapka: 22 kilometry, ale 12 kilometrów.
      expect(t.distance(12000), '12 kilometrów');
      expect(t.distance(22000), '22 kilometry');
      expect(t.distance(20), '20 metrów');
      expect(t.distance(100), '100 metrów');
    });

    test('połówki kilometra poniżej 10 km', () {
      expect(t.distance(1500), '1,5 kilometra');
      expect(t.distance(3400), '3,5 kilometra');
    });
  });

  group('PlManeuverPhrases — manewry', () {
    const t = PlManeuverPhrases();

    test('skręt z nazwą ulicy', () {
      expect(
        t.maneuver(_i(sign: core.ManeuverSign.right, streetName: 'Kwiatowa')),
        'w prawo w Kwiatowa',
      );
    });

    test('rondo mówi numer zjazdu', () {
      expect(
        t.maneuver(_i(sign: core.ManeuverSign.roundabout, exitNumber: 3)),
        'na rondzie 3. zjazd',
      );
    });

    test('cel nie dokleja nazwy ulicy', () {
      expect(
        t.maneuver(_i(sign: core.ManeuverSign.finish, streetName: 'Kwiatowa')),
        'jesteś na miejscu',
      );
    });

    test('nieznany kod nie ucina zdania — wraca tekst z silnika', () {
      expect(t.maneuver(_i(sign: 99, text: 'Wjedź na prom')), 'Wjedź na prom');
    });

    test('zapowiedź składa odległość z manewrem', () {
      final instruction = _i(sign: core.ManeuverSign.right, streetName: 'Leśna');
      expect(t.maneuverAhead(instruction, 300), 'za 300 metrów w prawo w Leśna');
      expect(t.maneuverAhead(instruction, 12), 'teraz w prawo w Leśna');
    });
  });

  group('Phrases — zapowiedzi z sesji', () {
    test('każdy rodzaj zapowiedzi ma zdanie', () {
      expect(plPhrases.announcement(const core.OffRoute()), 'Zjechałeś z trasy');
      expect(plPhrases.announcement(const core.Arrived()), 'Jesteś na miejscu');
      expect(
        plPhrases.announcement(core.ManeuverAhead(
            _i(sign: core.ManeuverSign.left, streetName: 'Polna'), 150)),
        'za 150 metrów w lewo w Polna',
      );
    });

    test('ostrzeżenie z ograniczeniem i z długością odcinka', () {
      expect(
        plPhrases.announcement(const core.HazardAhead(
          core.Hazard(
            position: core.LatLng(50, 20),
            kind: core.HazardKind.speedCamera,
            maxspeedKmh: 70,
          ),
          400,
        )),
        'Za 400 metrów fotoradar, ograniczenie 70',
      );
      expect(
        plPhrases.announcement(const core.HazardAhead(
          core.Hazard(
            position: core.LatLng(50, 20),
            kind: core.HazardKind.sectionControl,
            lengthM: 2800,
          ),
          300,
        )),
        'Za 300 metrów odcinkowy pomiar prędkości, 2.8 kilometra',
      );
    });
  });

  group('PlMessagePhrases.routing', () {
    test('numer punktu przeżywa drogę z rdzenia do zdania', () {
      // `point_index` jest liczony od zera, a użytkownik liczy od jedynki.
      expect(const PlMessagePhrases().routing(const core.PointOutOfRegion(1)), contains('Punkt 2'));
      expect(const PlMessagePhrases().routing(const core.PointOffRoad(0)), contains('Punkt 1'));
    });

    test('brak numeru punktu daje zdanie bez numeru, a nie „Punkt null”', () {
      // Valhalla nie podaje indeksu — zmyślony wskazywałby na zły punkt.
      // Zdanie ma być pełne, tylko bez liczby.
      for (final reason in [
        const core.PointOutOfRegion(),
        const core.PointOffRoad(),
      ]) {
        final text = const PlMessagePhrases().routing(reason);
        expect(text, isNot(contains('null')));
        expect(text, isNot(matches(RegExp(r'\d'))));
        expect(text, endsWith('.'));
      }
    });

    test('treść od silnika przechodzi nietknięta', () {
      expect(const PlMessagePhrases().routing(const core.EngineRejected('coś nowego')),
          contains('coś nowego'));
      expect(const PlMessagePhrases().routing(const core.EngineRejected()), isNot(contains('null')));
    });
  });
}
