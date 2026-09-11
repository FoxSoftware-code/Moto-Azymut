import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/planner/planner_model.dart';

/// Silnik zastępczy z ręczną kontrolą momentu odpowiedzi — bez tego nie da
/// się sprawdzić wyścigu między szybkimi zmianami punktów.
class FakeRouting with DefaultRouteAlternatives implements RoutingProvider {
  FakeRouting();

  final List<Completer<Route>> pending = [];
  int calls = 0;
  RoutingException? failure;

  @override
  bool get isOffline => false;

  @override
  bool get supportsRoundTrip => false;

  @override
  Future<Route> route(List<Waypoint> points, RouteProfile profile,
      {ProfileTuning tuning = ProfileTuning.neutral,
      List<BlockedArea> blockedAreas = const []}) {
    calls++;
    if (failure != null) return Future.error(failure!);
    final c = Completer<Route>();
    pending.add(c);
    return c.future;
  }

  void complete({double distanceM = 1000}) {
    pending.removeAt(0).complete(Route(
          points: [const LatLng(50, 20), const LatLng(50.01, 20.01)],
          distanceM: distanceM,
          durationS: 60,
        ));
  }

  @override
  Future<List<Route>> roundTrip(LatLng start, int distanceM, RouteProfile profile,
          {ProfileTuning tuning = ProfileTuning.neutral, int? seed}) async =>
      throw UnimplementedError();
}

List<RouteProfile> _profiles() => [
      RouteProfile.fromJsonString(
          'curvy', '{"_comment":"c","distance_influence":15,"priority":[]}'),
      RouteProfile.fromJsonString(
          'gravel', '{"_comment":"g","distance_influence":25,"priority":[]}'),
    ];

void main() {
  _loopAndAvoidTests();
  late FakeRouting routing;
  late PlannerModel model;

  setUp(() {
    routing = FakeRouting();
    model = PlannerModel(routing: routing, profiles: _profiles());
  });

  group('punkty', () {
    test('pierwszy to start, drugi to meta', () {
      model.addWaypoint(const LatLng(50, 20));
      model.addWaypoint(const LatLng(51, 21));
      expect(model.waypoints.first.kind, WaypointKind.start);
      expect(model.waypoints.last.kind, WaypointKind.finish);
    });

    test('kolejny punkt wchodzi przed metą, nie za nią', () {
      model.addWaypoint(const LatLng(50, 20));
      model.addWaypoint(const LatLng(52, 22));
      model.addWaypoint(const LatLng(51, 21));
      expect(model.waypoints.map((w) => w.position.lat), [50, 51, 52]);
      expect(model.waypoints[1].kind, WaypointKind.via);
      expect(model.waypoints.last.kind, WaypointKind.finish);
    });

    test('usunięcie środka przenumerowuje role', () {
      for (final lat in [50.0, 51.0, 52.0]) {
        model.addWaypoint(LatLng(lat, 20));
      }
      model.removeWaypoint(1);
      expect(model.waypoints, hasLength(2));
      expect(model.waypoints.first.kind, WaypointKind.start);
      expect(model.waypoints.last.kind, WaypointKind.finish);
    });

    test('zmiana kolejności aktualizuje role', () {
      for (final lat in [50.0, 51.0, 52.0]) {
        model.addWaypoint(LatLng(lat, 20));
      }
      model.reorder(0, 3);
      expect(model.waypoints.last.position.lat, 50);
      expect(model.waypoints.last.kind, WaypointKind.finish);
      expect(model.waypoints.first.kind, WaypointKind.start);
    });

    test('indeksy spoza zakresu są ignorowane, nie wywracają aplikacji', () {
      model.addWaypoint(const LatLng(50, 20));
      model.removeWaypoint(7);
      model.moveWaypoint(-1, const LatLng(0, 0));
      model.reorder(9, 0);
      expect(model.waypoints, hasLength(1));
    });

    test('routing wymaga dwóch punktów', () async {
      expect(model.canRoute, isFalse);
      expect(await model.calculate(), isFalse);
      expect(routing.calls, 0);
    });
  });

  group('liczenie trasy', () {
    setUp(() {
      model
        ..addWaypoint(const LatLng(50, 20))
        ..addWaypoint(const LatLng(51, 21));
    });

    test('sukces zapisuje trasę i gasi wskaźnik pracy', () async {
      final future = model.calculate();
      expect(model.busy, isTrue);
      routing.complete(distanceM: 12345);
      expect(await future, isTrue);
      expect(model.route?.distanceM, 12345);
      expect(model.busy, isFalse);
      expect(model.error, isNull);
    });

    test('błąd silnika ląduje w error jako gotowy komunikat', () async {
      // Rdzeń oddaje sam powód z numerem punktu; zdanie składa warstwa
      // tekstowa aplikacji (`routingMessage`), i to ono ma trafić do UI.
      routing.failure = RoutingException(
          RoutingErrorKind.pointOutOfBounds, const PointOutOfRegion(1));
      expect(await model.calculate(), isFalse);
      expect(model.error, contains('Punkt 2'));
      expect(model.error, contains('poza pobranym regionem'));
      expect(model.route, isNull);
      expect(model.busy, isFalse);
    });

    test('zmiana punktu unieważnia trasę', () async {
      final f = model.calculate();
      routing.complete();
      await f;
      expect(model.route, isNotNull);
      model.addWaypoint(const LatLng(50.5, 20.5));
      expect(model.route, isNull);
    });

    test('spóźniona odpowiedź nie nadpisuje świeższego stanu', () async {
      final first = model.calculate();
      // Użytkownik przesuwa punkt, zanim silnik zdążył odpowiedzieć.
      model.moveWaypoint(1, const LatLng(52, 22));
      routing.complete(distanceM: 999999);
      expect(await first, isFalse);
      expect(model.route, isNull, reason: 'stara trasa nie ma prawa wrócić');
    });

    test('drugie wywołanie w trakcie liczenia jest odrzucane', () async {
      final first = model.calculate();
      expect(await model.calculate(), isFalse);
      expect(routing.calls, 1);
      routing.complete();
      await first;
    });
  });

  group('profil i suwaki', () {
    test('zmiana profilu unieważnia trasę', () async {
      model
        ..addWaypoint(const LatLng(50, 20))
        ..addWaypoint(const LatLng(51, 21));
      final f = model.calculate();
      routing.complete();
      await f;
      model.selectProfile('gravel');
      expect(model.profile.id, 'gravel');
      expect(model.route, isNull);
    });

    test('wybór nieistniejącego profilu nie zmienia niczego', () {
      model.selectProfile('nie-ma-takiego');
      expect(model.profile.id, 'curvy');
    });

    test('suwaki trafiają do custom modelu', () {
      model.setTuning(const ProfileTuning(curviness: 1, detourTolerance: 1));
      final di = model.profile
          .customModel(model.tuning)['distance_influence']! as double;
      expect(di, lessThan(model.profile.baseDistanceInfluence));
    });
  });
}

/// Silnik odpowiadający od ręki. Pętlę składa teraz [LoopPlanner] z rdzenia,
/// czyli kilkanaście zwykłych zapytań o trasę — [FakeRouting] z ręcznym
/// zwalnianiem odpowiedzi nadaje się do wyścigów, ale nie do tego.
class InstantRouting with DefaultRouteAlternatives implements RoutingProvider {
  InstantRouting({this.supportsRoundTrip = false, this.routesFail = false});

  final bool routesFail;
  int routeCalls = 0;
  int roundTripCalls = 0;
  RouteProfile? lastProfile;
  int? lastRoundTripDistanceM;

  @override
  bool get isOffline => false;

  @override
  final bool supportsRoundTrip;

  @override
  Future<Route> route(List<Waypoint> points, RouteProfile profile,
      {ProfileTuning tuning = ProfileTuning.neutral,
      List<BlockedArea> blockedAreas = const []}) async {
    routeCalls++;
    lastProfile = profile;
    if (routesFail) {
      throw RoutingException(
          RoutingErrorKind.pointNotFound, const PointOffRoad());
    }
    // Trasa prowadzi dokładnie przez zadane punkty — dzięki temu scoring
    // dostaje geometrię zależną od kotwic, a nie stałą atrapę.
    final pts = [for (final w in points) w.position];
    return Route(
      points: pts,
      distanceM: pathLength(pts),
      durationS: 3600,
    );
  }

  @override
  Future<List<Route>> roundTrip(LatLng start, int distanceM, RouteProfile profile,
      {ProfileTuning tuning = ProfileTuning.neutral, int? seed}) async {
    roundTripCalls++;
    lastProfile = profile;
    lastRoundTripDistanceM = distanceM;
    return [
      Route(
        points: [for (var i = 0; i <= 20; i++) LatLng(50 + i * 0.01, 20)],
        distanceM: distanceM.toDouble(),
        durationS: 3600,
      ),
    ];
  }
}

void _loopAndAvoidTests() {
  test('zakazy dokładają reguły do profilu, nie podmieniają go', () {
    final profile = RouteProfile.fromJsonString(
        'curvy', '{"distance_influence":15,"priority":[{"if":"curvature < 0.8","multiply_by":"1.0"}]}');
    const avoid = Avoidances(motorways: true, ferries: true);

    final applied = avoid.applyTo(profile);
    final priority = applied.baseModel['priority']! as List;

    expect(applied.id, profile.id);
    expect(priority.length, 3, reason: 'reguła profilu zostaje, dochodzą dwie');
    expect('${priority.last}', contains('FERRY'));
    // Oryginał nie może zostać zmodyfikowany w miejscu — inaczej odznaczenie
    // zakazu zostawiłoby go w profilu na zawsze.
    expect((profile.baseModel['priority']! as List).length, 1);
  });

  test('pusty zestaw zakazów nie rusza profilu', () {
    final profile = RouteProfile.fromJsonString('curvy', '{"priority":[]}');
    expect(const Avoidances().applyTo(profile), same(profile));
  });

  test('zmiana zakazów unieważnia policzoną trasę', () async {
    final routing = FakeRouting();
    final model = PlannerModel(routing: routing, profiles: _profiles())
      ..addWaypoint(const LatLng(50, 20))
      ..addWaypoint(const LatLng(51, 21));
    final calculating = model.calculate();
    routing.complete();
    await calculating;
    expect(model.route, isNotNull);

    model.setAvoid(const Avoidances(unpaved: true));
    expect(model.route, isNull, reason: 'stara trasa nie zna nowych zakazów');
  });

  test('pętla zostawia kotwice, po których da się ją przeliczyć', () async {
    final routing = InstantRouting();
    final model = PlannerModel(routing: routing, profiles: _profiles());

    final ok = await model.planLoop(
        start: const LatLng(50, 20), distanceM: 120000, seed: 7);

    expect(ok, isTrue);
    expect(model.isLoop, isTrue);
    expect(model.waypoints.first.kind, WaypointKind.start);
    expect(model.waypoints.last.kind, WaypointKind.finish);
    expect(model.waypoints.first.position, model.waypoints.last.position,
        reason: 'pętla wraca tam, skąd ruszyła');
    expect(model.canRoute, isTrue, reason: 'pętlę da się przeliczyć jak trasę');
  });

  test('pętla liczy warianty własnym generatorem, nie silnikowym', () async {
    final routing = InstantRouting(supportsRoundTrip: true);
    final model = PlannerModel(routing: routing, profiles: _profiles());

    await model.planLoop(
        start: const LatLng(50, 20), distanceM: 120000, seed: 7);

    // Wbudowany round_trip jest fallbackiem (ARCHITECTURE.md), więc przy
    // działającym silniku nie ma prawa się odezwać.
    expect(routing.roundTripCalls, 0);
    expect(routing.routeCalls, greaterThan(1));
    expect(model.loopVariants.length, greaterThan(1),
        reason: 'użytkownik ma z czego wybierać');
    expect(model.loopVariant, 0);
  });

  test('wybór wariantu podmienia trasę bez liczenia od nowa', () async {
    final routing = InstantRouting();
    final model = PlannerModel(routing: routing, profiles: _profiles());
    await model.planLoop(
        start: const LatLng(50, 20), distanceM: 120000, seed: 7);
    final calls = routing.routeCalls;

    model.selectLoopVariant(1);

    expect(model.loopVariant, 1);
    expect(model.route, same(model.loopVariants[1].route));
    expect(routing.routeCalls, calls, reason: 'wariant jest już policzony');
  });

  test('bez bazy korytarzy pętla mówi wprost, że jest gorsza', () async {
    final model =
        PlannerModel(routing: InstantRouting(), profiles: _profiles());

    await model.planLoop(
        start: const LatLng(50, 20), distanceM: 120000, seed: 7);

    expect(model.loopWarning, contains('krętych dróg'));
  });

  test('pętla dostaje profil z zakazami, a nie goły plik', () async {
    final routing = InstantRouting();
    final model = PlannerModel(routing: routing, profiles: _profiles())
      ..setAvoid(const Avoidances(motorways: true));

    await model.planLoop(
        start: const LatLng(50, 20), distanceM: 50000, seed: 7);

    expect('${routing.lastProfile!.baseModel['priority']}', contains('MOTORWAY'));
  });

  test('gdy własny generator poleci, wchodzi wbudowany round_trip', () async {
    final routing = InstantRouting(supportsRoundTrip: true, routesFail: true);
    final model = PlannerModel(routing: routing, profiles: _profiles());

    final ok = await model.planLoop(
        start: const LatLng(50, 20), distanceM: 50000, seed: 7);

    expect(ok, isTrue);
    expect(routing.roundTripCalls, 1);
    expect(routing.lastRoundTripDistanceM, 50000);
    expect(model.isLoop, isTrue);
    expect(model.loopWarning, contains('wbudowanego'));
  });

  test('silnik bez pętli i bez tras mówi to wprost, zamiast milczeć',
      () async {
    final model = PlannerModel(
        routing: InstantRouting(routesFail: true), profiles: _profiles());

    final ok = await model.planLoop(
        start: const LatLng(50, 20), distanceM: 50000, seed: 7);

    expect(ok, isFalse);
    expect(model.error, contains('pętli'));
    expect(model.isLoop, isFalse);
  });

  test('odwraca kolejność punktów', () {
    final model = PlannerModel(routing: FakeRouting(), profiles: _profiles());
    model.addWaypoint(const LatLng(50.0, 20.0), name: 'Start');
    model.addWaypoint(const LatLng(51.0, 21.0), name: 'Meta');

    model.reverseWaypoints();

    expect(model.waypoints.first.name, 'Meta');
    expect(model.waypoints.last.name, 'Start');
    expect(model.waypoints.first.kind, WaypointKind.start);
    expect(model.waypoints.last.kind, WaypointKind.finish);
    expect(model.route, isNull);
  });

  test('toSavedRoute zachowuje plan i geometrię', () async {
    final routing = FakeRouting();
    final model = PlannerModel(routing: routing, profiles: _profiles());
    model.addWaypoint(const LatLng(50.0, 20.0));
    model.addWaypoint(const LatLng(51.0, 21.0));
    final calc = model.calculate();
    routing.complete();
    await calc;

    final saved = model.toSavedRoute(id: 'abc', name: 'Test');
    expect(saved, isNotNull);
    expect(saved!.waypoints.length, 2);
    expect(saved.routePoints.length, greaterThan(1));
  });
}
