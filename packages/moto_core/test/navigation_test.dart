import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Prosta trasa: 2 km na wschód, skręt w prawo, 1 km na południe.
Route _route() {
  const start = LatLng(50.0, 20.0);
  final leg1 = [
    for (var i = 0; i <= 20; i++) destination(start, i * 100.0, 90),
  ];
  final corner = leg1.last;
  final leg2 = [
    for (var i = 1; i <= 10; i++) destination(corner, i * 100.0, 180),
  ];
  final points = [...leg1, ...leg2];
  return Route(
    points: points,
    distanceM: pathLength(points),
    durationS: 300,
    instructions: [
      const Instruction(
        sign: ManeuverSign.straight,
        text: 'Continue',
        distanceM: 2000,
        durationS: 200,
        pointIndex: 0,
        streetName: 'Wojewódzka 969',
      ),
      const Instruction(
        sign: ManeuverSign.right,
        text: 'Turn right',
        distanceM: 1000,
        durationS: 100,
        pointIndex: 20,
        streetName: 'Leśna',
      ),
      const Instruction(
        sign: ManeuverSign.finish,
        text: 'Arrive',
        distanceM: 0,
        durationS: 0,
        pointIndex: 30,
      ),
    ],
  );
}

void main() {
  group('NavigationSession — postęp', () {
    test('rzutuje pozycję na trasę i liczy pozostały dystans', () {
      final route = _route();
      final session = NavigationSession(route: route);
      // 500 m od startu, 30 m obok osi drogi.
      final off = destination(destination(route.points.first, 500, 90), 30, 0);
      final state = session.update(off);

      expect(state.traveledM, closeTo(500, 20));
      expect(state.crossTrackM, closeTo(30, 5));
      expect(state.remainingM, closeTo(session.totalDistanceM - 500, 20));
      expect(state.offRoute, isFalse);
    });

    test('skok GPS-u w tył nie cofa licznika', () {
      final route = _route();
      final session = NavigationSession(route: route);
      session.update(destination(route.points.first, 800, 90));
      final back = session.update(destination(route.points.first, 400, 90));
      expect(back.traveledM, closeTo(800, 30));
    });

    test('czas do celu maleje proporcjonalnie', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final half = session.update(route.points[15]);
      expect(half.remainingS, lessThan(route.durationS));
      expect(half.remainingS, greaterThan(0));
    });
  });

  group('NavigationSession — zjazd z trasy', () {
    test('pojedynczy odskok nie jest zjazdem', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final far = destination(route.points[5], 300, 0);
      expect(session.update(far).offRoute, isFalse);
    });

    test('trzy potwierdzenia z rzędu to zjazd', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final far = destination(route.points[5], 300, 0);
      session.update(far);
      session.update(far);
      expect(session.update(far).offRoute, isTrue);
    });

    test('powrót na trasę kasuje licznik', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final far = destination(route.points[5], 300, 0);
      session.update(far);
      session.update(far);
      session.update(route.points[6]); // wróciliśmy
      expect(session.update(far).offRoute, isFalse);
    });

    test('zjazd zapowiadany raz, nie przy każdym pomiarze', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final far = destination(route.points[5], 300, 0);
      session.update(far);
      session.update(far);
      expect(session.update(far).announcement, isA<OffRoute>());
      expect(session.update(far).announcement, isNull);
    });
  });

  group('NavigationSession — zapowiedzi', () {
    test('manewr zapowiadany na kolejnych progach', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final spoken = <ManeuverAhead>[];
      // Podjeżdżamy do skrętu w prawo na 2. km.
      for (final d in [1000.0, 1600.0, 1850.0, 1975.0]) {
        final s = session.update(destination(route.points.first, d, 90));
        if (s.announcement != null) spoken.add(s.announcement! as ManeuverAhead);
      }
      // Sesja decyduje KIEDY się odezwać, nie CO powiedzieć: sprawdzamy
      // progi i manewr, a brzmienie zdania testuje warstwa językowa
      // w aplikacji (app/test/phrases_test.dart).
      expect(spoken, hasLength(3));
      expect(spoken[0].distanceM, closeTo(400, 60));
      expect(spoken[1].instruction.sign, ManeuverSign.right);
      expect(spoken.last.distanceM, lessThan(30));
    });

    test('ten sam próg nie odzywa się dwa razy', () {
      final route = _route();
      final session = NavigationSession(route: route);
      session.update(destination(route.points.first, 1650, 90));
      final second = session.update(destination(route.points.first, 1660, 90));
      expect(second.announcement, isNull);
    });

    test('start tuż przed manewrem nie wyrzuca trzech zdań pod rząd', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final first = session.update(destination(route.points.first, 1990, 90));
      final second = session.update(destination(route.points.first, 1995, 90));
      expect(first.announcement, isNotNull);
      expect(second.announcement, isNull);
    });

    test('reset po przeliczeniu trasy pozwala mówić od nowa', () {
      final route = _route();
      final session = NavigationSession(route: route);
      session.update(destination(route.points.first, 1650, 90));
      session.reset();
      final again = session.update(destination(route.points.first, 1650, 90));
      expect(again.announcement, isNotNull);
    });
  });

  group('NavigationSession — dojazd', () {
    test('meta w promieniu 30 m kończy nawigację', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final state = session.update(route.points.last);
      expect(state.arrived, isTrue);
      expect(state.announcement, isA<Arrived>());
    });

    test('po dojeździe stan zostaje, nawet gdy GPS odskoczy', () {
      final route = _route();
      final session = NavigationSession(route: route);
      session.update(route.points.last);
      final after = session.update(destination(route.points.last, 200, 0));
      expect(after.arrived, isTrue);
    });

    test('kolejny manewr wskazuje właściwy skręt', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final state = session.update(destination(route.points.first, 1000, 90));
      expect(state.nextManeuver?.sign, ManeuverSign.right);
      expect(state.distanceToManeuverM, closeTo(1000, 30));
    });
  });
}
