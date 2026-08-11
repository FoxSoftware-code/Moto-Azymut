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
        sign: ManeuverText.signContinue,
        text: 'Continue',
        distanceM: 2000,
        durationS: 200,
        pointIndex: 0,
        streetName: 'Wojewódzka 969',
      ),
      const Instruction(
        sign: ManeuverText.signRight,
        text: 'Turn right',
        distanceM: 1000,
        durationS: 100,
        pointIndex: 20,
        streetName: 'Leśna',
      ),
      const Instruction(
        sign: ManeuverText.signFinish,
        text: 'Arrive',
        distanceM: 0,
        durationS: 0,
        pointIndex: 30,
      ),
    ],
  );
}

void main() {
  group('ManeuverText — odmiana odległości', () {
    const t = ManeuverText();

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

  group('ManeuverText — manewry', () {
    const t = ManeuverText();

    test('skręt z nazwą ulicy', () {
      expect(
        t.maneuver(const Instruction(
            sign: ManeuverText.signRight,
            text: '',
            distanceM: 0,
            durationS: 0,
            pointIndex: 0,
            streetName: 'Kwiatowa')),
        'w prawo w Kwiatowa',
      );
    });

    test('rondo mówi numer zjazdu', () {
      expect(
        t.maneuver(const Instruction(
            sign: ManeuverText.signRoundabout,
            text: '',
            distanceM: 0,
            durationS: 0,
            pointIndex: 0,
            exitNumber: 3)),
        'na rondzie 3. zjazd',
      );
    });

    test('cel nie dokleja nazwy ulicy', () {
      expect(
        t.maneuver(const Instruction(
            sign: ManeuverText.signFinish,
            text: '',
            distanceM: 0,
            durationS: 0,
            pointIndex: 0,
            streetName: 'Kwiatowa')),
        'jesteś na miejscu',
      );
    });

    test('nieznany kod nie ucina zdania — wraca tekst z silnika', () {
      expect(
        t.maneuver(const Instruction(
            sign: 99, text: 'Wjedź na prom', distanceM: 0, durationS: 0, pointIndex: 0)),
        'Wjedź na prom',
      );
    });

    test('zapowiedź składa odległość z manewrem', () {
      const instruction = Instruction(
          sign: ManeuverText.signRight,
          text: '',
          distanceM: 0,
          durationS: 0,
          pointIndex: 0,
          streetName: 'Leśna');
      expect(t.announcement(instruction, 300), 'za 300 metrów w prawo w Leśna');
      expect(t.announcement(instruction, 12), 'teraz w prawo w Leśna');
    });
  });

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
      expect(session.update(far).announcement, 'Zjechałeś z trasy');
      expect(session.update(far).announcement, isNull);
    });
  });

  group('NavigationSession — zapowiedzi', () {
    test('manewr zapowiadany na kolejnych progach', () {
      final route = _route();
      final session = NavigationSession(route: route);
      final spoken = <String>[];
      // Podjeżdżamy do skrętu w prawo na 2. km.
      for (final d in [1000.0, 1600.0, 1850.0, 1975.0]) {
        final s = session.update(destination(route.points.first, d, 90));
        if (s.announcement != null) spoken.add(s.announcement!);
      }
      expect(spoken, hasLength(3));
      expect(spoken[0], contains('400 metrów'));
      expect(spoken[1], contains('w prawo'));
      expect(spoken.last, startsWith('teraz'));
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
      expect(state.announcement, 'Jesteś na miejscu');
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
      expect(state.nextManeuver?.sign, ManeuverText.signRight);
      expect(state.distanceToManeuverM, closeTo(1000, 30));
    });
  });
}
