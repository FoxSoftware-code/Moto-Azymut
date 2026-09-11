import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/navigation/navigation_controller.dart';
import 'package:moto_router/src/navigation/position_source.dart';

class RecordingSpeaker implements Speaker {
  final List<String> said = [];
  int stops = 0;

  @override
  Future<void> say(String phrase) async => said.add(phrase);

  @override
  Future<void> stop() async => stops++;
}

Route _route() {
  const start = LatLng(50.0, 20.0);
  final points = [for (var i = 0; i <= 30; i++) destination(start, i * 100.0, 90)];
  return Route(
    points: points,
    distanceM: pathLength(points),
    durationS: 300,
    instructions: [
      const Instruction(
          sign: ManeuverSign.right,
          text: 'Turn right',
          distanceM: 1000,
          durationS: 60,
          pointIndex: 20,
          streetName: 'Leśna'),
      const Instruction(
          sign: ManeuverSign.finish,
          text: 'Arrive',
          distanceM: 0,
          durationS: 0,
          pointIndex: 30),
    ],
  );
}

void main() {
  late StreamController<DevicePosition> feed;
  late RecordingSpeaker speaker;
  late Route route;

  setUp(() {
    feed = StreamController<DevicePosition>.broadcast();
    speaker = RecordingSpeaker();
    route = _route();
  });

  tearDown(() => feed.close());

  NavigationController controller({
    bool permission = true,
    Future<Route?> Function(LatLng, List<Waypoint>)? onReroute,
  }) =>
      NavigationController(
        route: route,
        positions: StreamPositionSource(feed.stream, permission: permission),
        speaker: speaker,
        onReroute: onReroute,
      );

  Future<void> push(double metersAlong, {double offsetM = 0}) async {
    var p = destination(route.points.first, metersAlong, 90);
    if (offsetM != 0) p = destination(p, offsetM, 0);
    feed.add(DevicePosition(position: p));
    await Future<void>.delayed(Duration.zero);
  }

  test('bez zgody na lokalizację nawigacja nie startuje i mówi dlaczego', () async {
    final c = controller(permission: false);
    expect(await c.start(), isFalse);
    expect(c.error, contains('lokalizacji'));
    c.dispose();
  });

  test('aktualizuje stan z pozycji', () async {
    final c = controller();
    await c.start();
    await push(500);
    expect(c.state, isNotNull);
    expect(c.state!.traveledM, closeTo(500, 20));
    expect(c.state!.remainingM, closeTo(2500, 30));
    c.dispose();
  });

  test('wypowiada zapowiedzi z sesji', () async {
    final c = controller();
    await c.start();
    await push(1650);
    expect(speaker.said, isNotEmpty);
    expect(speaker.said.first, contains('w prawo'));
    c.dispose();
  });

  test('wyciszenie milczy i zatrzymuje bieżącą wypowiedź', () async {
    final c = controller();
    await c.start();
    c.toggleMute();
    expect(c.muted, isTrue);
    expect(speaker.stops, 1);
    await push(1650);
    expect(speaker.said, isEmpty);
    c.dispose();
  });

  test('potwierdzony zjazd z trasy uruchamia przeliczenie', () async {
    var calls = 0;
    final fresh = _route();
    final c = controller(onReroute: (from, remaining) async {
      calls++;
      return fresh;
    });
    await c.start();
    for (var i = 0; i < 3; i++) {
      await push(500, offsetM: 300);
    }
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1, reason: 'jedno przeliczenie, nie jedno na pomiar');
    expect(c.route, same(fresh));
    c.dispose();
  });

  test('po przeliczeniu zapowiedzi lecą od nowa', () async {
    final fresh = _route();
    final c = controller(onReroute: (from, remaining) async => fresh);
    await c.start();
    await push(1650); // pierwsza zapowiedź manewru
    final before = speaker.said.length;
    for (var i = 0; i < 3; i++) {
      await push(1700, offsetM: 300);
    }
    await Future<void>.delayed(Duration.zero);
    await push(1650);
    expect(speaker.said.length, greaterThan(before));
    c.dispose();
  });

  test('nieudane przeliczenie zostawia starą trasę i komunikat', () async {
    final original = route;
    final c = controller(onReroute: (from, remaining) async {
      throw RoutingException(
          RoutingErrorKind.network, InstanceUnreachable(Uri.parse('http://x')));
    });
    await c.start();
    for (var i = 0; i < 3; i++) {
      await push(500, offsetM: 300);
    }
    await Future<void>.delayed(Duration.zero);
    expect(c.route, same(original));
    expect(c.error, contains('Brak połączenia'));
    expect(c.rerouting, isFalse);
    c.dispose();
  });

  test('bez obsługi przeliczania kontroler nie wywraca się na zjeździe', () async {
    final c = controller();
    await c.start();
    for (var i = 0; i < 3; i++) {
      await push(500, offsetM: 300);
    }
    expect(c.state!.offRoute, isTrue);
    expect(c.error, isNull);
    c.dispose();
  });

  test('błąd strumienia pozycji jest komunikatem, nie wyjątkiem', () async {
    final c = controller();
    await c.start();
    feed.addError(Exception('GPS padł'));
    await Future<void>.delayed(Duration.zero);
    expect(c.error, contains('sygnał'));
    c.dispose();
  });
}
