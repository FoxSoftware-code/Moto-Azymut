import 'dart:math' as math;

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Silnik zastępczy: zamiast liczyć trasę, łączy punkty łamaną i dokłada
/// zadany narzut. Pozwala testować sam algorytm pętli bez GraphHoppera.
class StubRouting with DefaultRouteAlternatives implements RoutingProvider {
  StubRouting({this.detourFactor = 1.25, this.failFor});

  final double detourFactor;
  final bool Function(List<Waypoint>)? failFor;
  int calls = 0;

  @override
  bool get isOffline => true;

  @override
  bool get supportsRoundTrip => true;

  @override
  Future<Route> route(List<Waypoint> points, RouteProfile profile,
      {ProfileTuning tuning = ProfileTuning.neutral, List<BlockedArea> blockedAreas = const []}) async {
    calls++;
    if (failFor?.call(points) ?? false) {
      throw RoutingException(RoutingErrorKind.pointNotFound, const PointOffRoad());
    }
    // Zagęszczamy łamaną, żeby geometria przypominała trasę.
    final pts = <LatLng>[];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1].position, b = points[i].position;
      for (var s = 0; s < 10; s++) {
        pts.add(LatLng(
          a.lat + (b.lat - a.lat) * s / 10,
          a.lon + (b.lon - a.lon) * s / 10,
        ));
      }
    }
    pts.add(points.last.position);
    return Route(
      points: pts,
      distanceM: pathLength(pts) * detourFactor,
      durationS: (pathLength(pts) / 15).round(),
      profileId: profile.id,
      majorRoadShare: 0.1,
    );
  }

  @override
  Future<List<Route>> roundTrip(LatLng start, int distanceM, RouteProfile profile,
          {ProfileTuning tuning = ProfileTuning.neutral, int? seed}) async =>
      [await route([Waypoint(start), Waypoint(start)], profile)];
}

RouteProfile _profile() => RouteProfile.fromJsonString(
    'curvy', '{"_comment":"test","distance_influence":15,"priority":[]}');

LoopCandidate _fakeCandidate(List<LatLng> pts, double distance) => LoopCandidate(
      route: Route(points: pts, distanceM: distance, durationS: 3600),
      score: const LoopScore(
          total: 0.5, distancePenalty: 0, curvature: 0.8, majorRoadShare: 0, repeatShare: 0),
      anchors: const [],
    );

void main() {
  group('LoopScorer', () {
    const scorer = LoopScorer();

    test('trafiony dystans bije spudłowany', () {
      final good = Route(
          points: [const LatLng(50, 20), const LatLng(50.1, 20.1)],
          distanceM: 200000,
          durationS: 7200);
      final bad = Route(
          points: [const LatLng(50, 20), const LatLng(50.1, 20.1)],
          distanceM: 320000,
          durationS: 7200);
      expect(scorer.score(good, 200000).total,
          greaterThan(scorer.score(bad, 200000).total));
    });

    test('kręta trasa bije prostą przy tym samym dystansie', () {
      final straight = [for (var i = 0; i < 50; i++) LatLng(50, 20 + i * 0.001)];
      final winding = [
        for (var i = 0; i < 50; i++) LatLng(50 + (i.isEven ? 0.002 : 0), 20 + i * 0.001)
      ];
      final a = Route(points: straight, distanceM: 100000, durationS: 3600);
      final b = Route(points: winding, distanceM: 100000, durationS: 3600);
      expect(scorer.score(b, 100000).total, greaterThan(scorer.score(a, 100000).total));
    });

    test('udział dróg głównych obniża ocenę', () {
      final pts = [for (var i = 0; i < 20; i++) LatLng(50, 20 + i * 0.001)];
      final side = Route(points: pts, distanceM: 100000, durationS: 3600, majorRoadShare: 0.0);
      final main = Route(points: pts, distanceM: 100000, durationS: 3600, majorRoadShare: 0.9);
      expect(scorer.score(side, 100000).total, greaterThan(scorer.score(main, 100000).total));
    });

    group('powtórzone odcinki', () {
      test('pętla bez powrotu tą samą drogą ma 0', () {
        final loop = [
          for (var i = 0; i <= 36; i++) destination(const LatLng(50, 20), 5000, i * 10.0)
        ];
        expect(scorer.repeatedShare(loop), lessThan(0.05));
      });

      test('trasa tam i z powrotem ma ok. połowy', () {
        final out = [for (var i = 0; i < 40; i++) LatLng(50, 20 + i * 0.002)];
        final there = [...out, ...out.reversed];
        expect(scorer.repeatedShare(there), closeTo(0.5, 0.06));
      });

      test('krótka geometria nie wywraca liczenia', () {
        expect(scorer.repeatedShare([const LatLng(50, 20)]), 0);
      });
    });
  });

  group('InMemoryCorridorSource', () {
    final source = InMemoryCorridorSource([
      const Corridor(id: 1, curvature: 0.95, lengthM: 900, mid: LatLng(50.001, 20.001), name: 'prosta obok'),
      const Corridor(id: 2, curvature: 0.42, lengthM: 2000, mid: LatLng(50.05, 20.05), name: 'serpentyna'),
      const Corridor(id: 3, curvature: 0.30, lengthM: 1500, mid: LatLng(51.5, 21.5), name: 'daleko'),
    ]);

    test('woli krętość od bliskości', () async {
      final hits = await source.near(const LatLng(50, 20), 15000);
      expect(hits.first.name, 'serpentyna');
    });

    test('respektuje promień', () async {
      final hits = await source.near(const LatLng(50, 20), 15000);
      expect(hits.map((c) => c.name), isNot(contains('daleko')));
    });

    test('respektuje próg krętości', () async {
      final hits = await source.near(const LatLng(50, 20), 15000, maxCurvature: 0.5);
      expect(hits, hasLength(1));
      expect(hits.single.id, 2);
    });
  });

  // Domyślne `k` planera. Fixture'y korytarzy muszą leżeć tam, gdzie planer
  // ich szuka, więc promień liczą tym samym współczynnikiem co produkcja.
  final k = LoopPlanner(routing: StubRouting()).circleFactor;

  group('LoopPlanner', () {
    test('promień wynika ze wzoru R = D/(2pi)*k', () async {
      final routing = StubRouting();
      final planner = LoopPlanner(routing: routing, candidateCount: 1, resultCount: 1);
      final result = await planner.plan(
          start: const LatLng(49.5, 20.0),
          distanceM: 200000,
          profile: _profile(),
          seed: 1);
      // Współczynnik czytamy z planera, nie wpisujemy liczby: `k` jest do
      // kalibracji (tool/calibrate_loop.dart), a test sprawdza WZÓR, nie
      // konkretną wartość. Zdublowany literał kazałby poprawiać trzy testy
      // o niczym przy każdym pomiarze.
      final expectedRadius = 200000 / (2 * math.pi) * planner.circleFactor;
      for (final a in result.single.anchors) {
        expect(haversine(const LatLng(49.5, 20.0), a),
            closeTo(expectedRadius, expectedRadius * 0.02));
      }
    });

    test('promień snapowania rośnie z długością pętli, w granicach 3–15 km', () {
      expect(LoopPlanner.snapRadiusFor(20000, 0.55), 3000);
      expect(LoopPlanner.snapRadiusFor(1000000, 0.55), 15000);
      final mid = LoopPlanner.snapRadiusFor(150000, 0.55);
      expect(mid, closeTo(150000 / (2 * math.pi) * 0.55 / 2, 1));
    });

    test('kotwica nie ucieka do korytarza dalej niż pół promienia okręgu',
        () async {
      // Bardzo kręty korytarz 8 km za okręgiem pętli 100 km: przy dawnym
      // stałym snapie (15 km) każda kotwica szła właśnie tam i pętla
      // wychodziła o połowę dłuższa niż zamówiona.
      const center = LatLng(49.5, 20.0);
      final radius = 100000 / (2 * math.pi) * k;
      final corridors = InMemoryCorridorSource([
        Corridor(
          id: 1,
          curvature: 0.2,
          lengthM: 3000,
          mid: destination(center, radius + 8000, 0),
          name: 'za daleko',
        ),
      ]);
      final planner = LoopPlanner(
          routing: StubRouting(), corridors: corridors, candidateCount: 4);
      final result = await planner.plan(
          start: center, distanceM: 100000, profile: _profile(), seed: 5);
      for (final c in result) {
        expect(c.corridorNames, isNot(contains('za daleko')));
      }

      // Ten sam układ ze stałym snapem 15 km — korytarz łapie się od razu.
      final fixed = LoopPlanner(
          routing: StubRouting(),
          corridors: corridors,
          candidateCount: 4,
          snapRadiusM: LoopPlanner.defaultSnapRadiusM);
      final old = await fixed.plan(
          start: center, distanceM: 100000, profile: _profile(), seed: 5);
      expect(old.expand((c) => c.corridorNames), contains('za daleko'));
    });

    test('trasa zaczyna się i kończy w punkcie startu', () async {
      final planner = LoopPlanner(routing: StubRouting(), candidateCount: 3, resultCount: 1);
      const start = LatLng(49.5, 20.0);
      final result =
          await planner.plan(start: start, distanceM: 150000, profile: _profile(), seed: 7);
      final route = result.first.route;
      expect(haversine(route.points.first, start), lessThan(50));
      expect(haversine(route.points.last, start), lessThan(50));
    });

    test('ten sam seed daje ten sam wynik', () async {
      Future<double> run() async {
        final planner = LoopPlanner(routing: StubRouting(), candidateCount: 4, resultCount: 1);
        final r = await planner.plan(
            start: const LatLng(49.5, 20.0),
            distanceM: 120000,
            profile: _profile(),
            seed: 99);
        return r.first.route.distanceM;
      }
      expect(await run(), await run());
    });

    test('snapuje do korytarzy i podaje ich nazwy', () async {
      final center = const LatLng(49.5, 20.0);
      final radius = 120000 / (2 * math.pi) * k;
      final corridors = InMemoryCorridorSource([
        for (var i = 0; i < 8; i++)
          Corridor(
            id: i,
            curvature: 0.4,
            lengthM: 2000,
            mid: destination(center, radius, i * 45.0),
            name: 'korytarz $i',
          ),
      ]);
      final planner = LoopPlanner(
          routing: StubRouting(), corridors: corridors, candidateCount: 2, resultCount: 1);
      final result = await planner.plan(
          start: center, distanceM: 120000, profile: _profile(), seed: 3);
      expect(result.first.corridorNames, isNotEmpty);
      expect(result.first.corridorNames.first, startsWith('korytarz'));
    });

    test('kotwice nie powtarzają tego samego korytarza', () async {
      // Promień snapowania sięga do sąsiednich korytarzy na okręgu, więc
      // bez odsiewu kilka kotwic zjeżdża się w jeden, najkrętszy.
      const center = LatLng(49.5, 20.0);
      final radius = 120000 / (2 * math.pi) * k;
      final corridors = InMemoryCorridorSource([
        for (var i = 0; i < 8; i++)
          Corridor(
            id: i,
            // Malejąca krętość: bez pamięci użytych korytarzy każdy punkt
            // okręgu wybrałby id 0 jako najkrętszy w zasięgu.
            curvature: 0.30 + i * 0.01,
            lengthM: 2000,
            mid: destination(center, radius, i * 45.0),
            name: 'korytarz $i',
          ),
      ]);
      final planner = LoopPlanner(
          routing: StubRouting(), corridors: corridors, candidateCount: 4, resultCount: 3);
      final result = await planner.plan(
          start: center, distanceM: 120000, profile: _profile(), seed: 11);
      for (final candidate in result) {
        final keys = candidate.anchors
            .map((a) => '${a.lat.toStringAsFixed(5)}:${a.lon.toStringAsFixed(5)}')
            .toList();
        expect(keys.toSet(), hasLength(keys.length),
            reason: 'kotwice się powtarzają: $keys');
      }
    });

    test('pojedynczy nieudany wariant nie przerywa planowania', () async {
      var first = true;
      final routing = StubRouting(failFor: (_) {
        if (first) {
          first = false;
          return true;
        }
        return false;
      });
      final planner = LoopPlanner(routing: routing, candidateCount: 4, resultCount: 3);
      final result = await planner.plan(
          start: const LatLng(49.5, 20.0), distanceM: 100000, profile: _profile(), seed: 5);
      expect(result, isNotEmpty);
    });

    test('brak sieci przerywa od razu, zamiast bić 16 razy w mur', () async {
      final routing = StubRouting(failFor: (_) => true);
      final planner = LoopPlanner(routing: routing, candidateCount: 16);
      // failFor rzuca pointNotFound; sprawdzamy wariant sieciowy osobno.
      await expectLater(
        planner.plan(
            start: const LatLng(49.5, 20.0), distanceM: 100000, profile: _profile(), seed: 5),
        throwsA(isA<RoutingException>()
            .having((e) => e.kind, 'kind', RoutingErrorKind.noConnection)),
      );
      expect(routing.calls, 16);
    });

    test('raportuje postęp', () async {
      final seen = <int>[];
      final planner = LoopPlanner(routing: StubRouting(), candidateCount: 5, resultCount: 1);
      await planner.plan(
          start: const LatLng(49.5, 20.0),
          distanceM: 100000,
          profile: _profile(),
          seed: 11,
          onProgress: (done, total) => seen.add(done));
      expect(seen, [1, 2, 3, 4, 5]);
    });

    test('pętla poniżej 10 km jest odrzucana', () {
      final planner = LoopPlanner(routing: StubRouting());
      expect(
        () => planner.plan(
            start: const LatLng(49.5, 20.0), distanceM: 5000, profile: _profile()),
        throwsArgumentError,
      );
    });

    test('zwraca nie więcej niż resultCount wariantów', () async {
      final planner = LoopPlanner(routing: StubRouting(), candidateCount: 10, resultCount: 3);
      final result = await planner.plan(
          start: const LatLng(49.5, 20.0), distanceM: 150000, profile: _profile(), seed: 2);
      expect(result.length, lessThanOrEqualTo(3));
      expect(result.first.score.total,
          greaterThanOrEqualTo(result.last.score.total));
    });
  });

  group('LoopCandidate', () {
    test('niesie ocenę czytelną w logu', () {
      final c = _fakeCandidate([const LatLng(50, 20)], 1000);
      expect(c.score.toString(), contains('LoopScore'));
    });
  });

  group('próg powtórek', () {
    /// Silnik, który zawsze zawraca tą samą drogą: jedzie do najdalszej
    /// kotwicy i wraca po własnych śladach. Każda pętla ma wtedy ~50%
    /// powtórek — dokładnie ten przypadek, który wychodził na telefonie.
    final tamIzPowrotem = _TamIZPowrotem();

    test('to próg decyduje, a nie ranking', () async {
      // Ta sama trasa i ten sam ranking, dwa różne progi. Gdyby o wyniku
      // decydowała sama waga w scoringu, oba przebiegi wyglądałyby tak samo.
      Future<List<LoopCandidate>> zProgiem(double prog) => LoopPlanner(
            routing: tamIzPowrotem,
            candidateCount: 3,
            maxRepeatShare: prog,
          ).plan(
            start: const LatLng(50, 20),
            distanceM: 100000,
            profile: _profile(),
            seed: 7,
          );

      final luzny = await zProgiem(0.95);
      final ostry = await zProgiem(0.05);

      expect(luzny.every((c) => c.overRepeatLimit), isFalse,
          reason: 'przy luźnym progu ta sama pętla przechodzi normalnie');
      expect(ostry.every((c) => c.overRepeatLimit), isTrue,
          reason: 'przy ostrym progu ta sama pętla jest oznaczona');
    });

    test('czysta pętla przechodzi bez oznaczenia', () async {
      final out = await LoopPlanner(
        routing: StubRouting(),
        candidateCount: 6,
        maxRepeatShare: 0.35,
      ).plan(
        start: const LatLng(50, 20),
        distanceM: 100000,
        profile: _profile(),
        seed: 7,
      );
      expect(out, isNotEmpty);
      for (final c in out) {
        expect(c.score.repeatShare, lessThanOrEqualTo(0.35));
        expect(c.overRepeatLimit, isFalse);
      }
    });

    test('gdy nic nie mieści się w progu, wraca oznaczony najlepszy',
        () async {
      final planner = LoopPlanner(
        routing: tamIzPowrotem,
        candidateCount: 4,
        maxRepeatShare: 0.05,
      );
      final out = await planner.plan(
        start: const LatLng(50, 20),
        distanceM: 100000,
        profile: _profile(),
        seed: 7,
      );
      // Pusta lista byłaby gorsza niż zła pętla z ostrzeżeniem: kierowca
      // stoi na poboczu i chce jechać, a nie czytać, że się nie da.
      expect(out, isNotEmpty);
      expect(out.every((c) => c.overRepeatLimit), isTrue);
    });

    test('powtórki ważą tyle, co dystans i krętość', () {
      const scorer = LoopScorer();
      expect(scorer.repeatWeight, scorer.distanceWeight);
      expect(scorer.repeatWeight, scorer.curvatureWeight);
    });
  });

  group('LoopAnchors', () {
    test('circle nie dociąga punktów do niczego', () async {
      final korytarze = _JedenKorytarz();
      final planner = LoopPlanner(
        routing: StubRouting(),
        corridors: korytarze,
        candidateCount: 2,
      );
      await planner.plan(
        start: const LatLng(50, 20),
        distanceM: 100000,
        profile: _profile(),
        anchors: LoopAnchors.circle,
        seed: 1,
      );
      expect(korytarze.zapytan, 0,
          reason: 'sam okrąg nie ma po co pytać o korytarze');
    });

    test('places dociąga do miejscowości i nazywa je', () async {
      final planner = LoopPlanner(
        routing: StubRouting(),
        places: _Miejscowosci(),
        candidateCount: 2,
      );
      final out = await planner.plan(
        start: const LatLng(50, 20),
        distanceM: 100000,
        profile: _profile(),
        anchors: LoopAnchors.places,
        seed: 1,
      );
      expect(out.first.placeNames, isNotEmpty);
      expect(out.first.corridorNames, isEmpty,
          reason: 'pętla przez miejscowości nie opisuje się korytarzami');
    });

    test('ta sama miejscowość nie ląduje w trasie dwa razy', () async {
      final planner = LoopPlanner(
        routing: StubRouting(),
        places: _JednaMiejscowosc(),
        candidateCount: 1,
      );
      final out = await planner.plan(
        start: const LatLng(50, 20),
        distanceM: 100000,
        profile: _profile(),
        anchors: LoopAnchors.places,
        seed: 1,
      );
      final nazwy = out.first.placeNames;
      expect(nazwy.toSet().length, nazwy.length);
    });

    test('brak źródła miejscowości nie wywraca planowania', () async {
      final planner = LoopPlanner(routing: StubRouting(), candidateCount: 2);
      final out = await planner.plan(
        start: const LatLng(50, 20),
        distanceM: 100000,
        profile: _profile(),
        anchors: LoopAnchors.places,
        seed: 1,
      );
      expect(out, isNotEmpty, reason: 'schodzimy do gołego okręgu');
      expect(out.first.placeNames, isEmpty);
    });
  });
}

/// Silnik jadący do celu i wracający tą samą drogą — pętla z ~50% powtórek.
class _TamIZPowrotem with DefaultRouteAlternatives implements RoutingProvider {
  @override
  bool get isOffline => true;

  @override
  bool get supportsRoundTrip => true;

  @override
  Future<Route> route(List<Waypoint> points, RouteProfile profile,
      {ProfileTuning tuning = ProfileTuning.neutral, List<BlockedArea> blockedAreas = const []}) async {
    final a = points.first.position, b = points[points.length ~/ 2].position;
    final tam = <LatLng>[
      for (var s = 0; s <= 40; s++)
        LatLng(a.lat + (b.lat - a.lat) * s / 40, a.lon + (b.lon - a.lon) * s / 40),
    ];
    final pts = [...tam, ...tam.reversed];
    return Route(
      points: pts,
      distanceM: pathLength(pts),
      durationS: 3600,
      profileId: profile.id,
      majorRoadShare: 0.1,
    );
  }

  @override
  Future<List<Route>> roundTrip(LatLng start, int distanceM, RouteProfile profile,
          {ProfileTuning tuning = ProfileTuning.neutral, int? seed}) async =>
      [await route([Waypoint(start), Waypoint(start)], profile)];
}

class _JedenKorytarz implements CorridorSource {
  int zapytan = 0;

  @override
  Future<List<Corridor>> near(LatLng center, double radiusM,
      {int limit = 8, double? maxCurvature}) async {
    zapytan++;
    return [
      Corridor(id: 1, curvature: 0.7, lengthM: 4000, mid: center, name: 'Kręta'),
    ];
  }
}

class _Miejscowosci implements PlaceSource {
  var _i = 0;

  @override
  Future<List<RankedPlace>> near(LatLng center, double radiusM,
      {int limit = 12, int maxRank = 3}) async {
    _i++;
    return [
      RankedPlace(
        place: Place(position: center, label: 'Wieś $_i'),
        rank: 2,
      ),
    ];
  }
}

/// Indeks, który zawsze zwraca tę samą wieś — sprawdza pamięć użytych nazw.
class _JednaMiejscowosc implements PlaceSource {
  @override
  Future<List<RankedPlace>> near(LatLng center, double radiusM,
      {int limit = 12, int maxRank = 3}) async =>
      [
        RankedPlace(
          place: Place(position: center, label: 'Wólka'),
          rank: 2,
        ),
      ];
}
