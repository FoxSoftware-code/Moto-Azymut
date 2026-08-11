import 'dart:math' as math;

import '../geo.dart';
import '../models.dart';
import '../routing/profiles.dart';
import '../routing/routing_provider.dart';
import 'corridor_source.dart';
import 'loop_scoring.dart';

/// Wariant pętli wraz z oceną i uzasadnieniem do pokazania w UI.
class LoopCandidate {
  const LoopCandidate({
    required this.route,
    required this.score,
    required this.anchors,
    this.corridorNames = const [],
  });

  final Route route;
  final LoopScore score;

  /// Punkty, przez które kazaliśmy poprowadzić trasę.
  final List<LatLng> anchors;

  /// Nazwy korytarzy, do których udało się przypiąć punkty — z tego
  /// powstaje zdanie „przez Przełęcz Salomona i drogę na Rabassę”.
  final List<String> corridorNames;
}

/// Generator pętli. Wbudowany `algorithm=round_trip` GraphHoppera jest
/// fallbackiem — losuje punkty na okręgu, nie oglądając się na to, czy
/// prowadzi tamtędy coś ciekawego.
///
/// Algorytm (ARCHITECTURE.md → „Trasa pętlowa”):
/// 1. `R = D / (2π) × k`
/// 2. 4–6 punktów na okręgu, losowy offset kąta startowego
/// 3. **snap do krętego korytarza**, nie do najbliższej drogi
/// 4. routing przez punkty wybranym profilem
/// 5. scoring: dystans, krętość, udział dróg głównych, powtórki
/// 6. kilkanaście kandydatów → trzy najlepsze
class LoopPlanner {
  LoopPlanner({
    required this.routing,
    this.corridors,
    this.scorer = const LoopScorer(),
    this.circleFactor = 0.65,
    this.snapRadiusM = 15000,
    this.candidateCount = 16,
    this.resultCount = 3,
  });

  final RoutingProvider routing;

  /// Bez bazy korytarzy planer nadal działa — po prostu snapuje do
  /// surowych punktów okręgu. Wynik jest wtedy wyraźnie gorszy i UI
  /// powinno o tym powiedzieć, zamiast udawać, że wszystko gra.
  final CorridorSource? corridors;

  final LoopScorer scorer;

  /// `R = D / (2π) × k`. Współczynnik zbija promień, bo drogi nie
  /// biegną po okręgu — realna trasa jest dłuższa niż obwód. 0.65 to
  /// wartość wyjściowa do kalibracji empirycznej.
  final double circleFactor;

  final double snapRadiusM;
  final int candidateCount;
  final int resultCount;

  /// Zwraca [resultCount] najlepszych wariantów, od najlepszego.
  ///
  /// [onProgress] dostaje (policzone, wszystkie) — generowanie pętli to
  /// kilkanaście zapytań do silnika i UI musi mieć co pokazywać.
  Future<List<LoopCandidate>> plan({
    required LatLng start,
    required int distanceM,
    required RouteProfile profile,
    ProfileTuning tuning = ProfileTuning.neutral,
    int? seed,
    void Function(int done, int total)? onProgress,
  }) async {
    if (distanceM < 10000) {
      throw ArgumentError.value(distanceM, 'distanceM', 'Pętla poniżej 10 km nie ma sensu');
    }
    final rnd = math.Random(seed ?? DateTime.now().millisecondsSinceEpoch);
    final radius = distanceM / (2 * math.pi) * circleFactor;

    final candidates = <LoopCandidate>[];
    var done = 0;
    for (var attempt = 0; attempt < candidateCount; attempt++) {
      final anchorCount = 4 + rnd.nextInt(3); // 4..6
      final offset = rnd.nextDouble() * 360;
      final clockwise = rnd.nextBool();

      final raw = _circlePoints(start, radius, anchorCount, offset, clockwise);
      final snapped = <LatLng>[];
      final names = <String>[];
      for (final p in raw) {
        final hit = await _snap(p);
        snapped.add(hit.$1);
        final name = hit.$2;
        if (name != null && !names.contains(name)) names.add(name);
      }

      final waypoints = <Waypoint>[
        Waypoint(start, kind: WaypointKind.start),
        for (final p in snapped) Waypoint(p),
        Waypoint(start, kind: WaypointKind.finish),
      ];

      try {
        final route = await routing.route(waypoints, profile, tuning: tuning);
        candidates.add(LoopCandidate(
          route: route,
          score: scorer.score(route, distanceM.toDouble()),
          anchors: snapped,
          corridorNames: names,
        ));
      } on RoutingException catch (e) {
        // Pojedynczy nieudany wariant to normalka — punkt mógł wylądować
        // za zamkniętym szlabanem. Przerywamy dopiero, gdy problem jest
        // systemowy (brak sieci, region bez danych).
        if (e.kind == RoutingErrorKind.network ||
            e.kind == RoutingErrorKind.pointOutOfBounds ||
            e.kind == RoutingErrorKind.cancelled) {
          rethrow;
        }
      } finally {
        onProgress?.call(++done, candidateCount);
      }
    }

    if (candidates.isEmpty) {
      throw RoutingException(
        RoutingErrorKind.noConnection,
        'Nie udało się ułożyć żadnej pętli z tego miejsca. '
        'Spróbuj innego dystansu albo luźniejszego profilu.',
      );
    }

    candidates.sort((a, b) => b.score.total.compareTo(a.score.total));
    return _diverse(candidates).take(resultCount).toList();
  }

  /// Punkty na okręgu. `clockwise` odwraca kierunek objazdu — ta sama
  /// pętla przejechana w drugą stronę bywa zupełnie inną trasą.
  List<LatLng> _circlePoints(
    LatLng center,
    double radiusM,
    int count,
    double offsetDeg,
    bool clockwise,
  ) {
    final step = 360 / count;
    return [
      for (var i = 0; i < count; i++)
        destination(
          center,
          radiusM,
          (offsetDeg + (clockwise ? 1 : -1) * i * step) % 360,
        ),
    ];
  }

  /// Snap do środka najkrętszego korytarza w promieniu. Gdy w promieniu
  /// nie ma nic krętego — zostaje punkt surowy; silnik i tak dociągnie
  /// go do najbliższej drogi.
  Future<(LatLng, String?)> _snap(LatLng p) async {
    final source = corridors;
    if (source == null) return (p, null);
    final hits = await source.near(p, snapRadiusM, limit: 5, maxCurvature: 0.92);
    if (hits.isEmpty) return (p, null);
    return (hits.first.mid, hits.first.name);
  }

  /// Odsiewa warianty, które są w praktyce tą samą trasą. Bez tego
  /// „trzy propozycje” potrafią różnić się jednym skrętem.
  List<LoopCandidate> _diverse(List<LoopCandidate> sorted) {
    final out = <LoopCandidate>[];
    for (final c in sorted) {
      final duplicate = out.any((kept) =>
          _similarity(kept.route.points, c.route.points) > 0.6);
      if (!duplicate) out.add(c);
      if (out.length >= resultCount) break;
    }
    // Gdyby wszystko okazało się podobne, lepiej pokazać cokolwiek
    // niż pustą listę.
    if (out.length < resultCount) {
      for (final c in sorted) {
        if (!out.contains(c)) out.add(c);
        if (out.length >= resultCount) break;
      }
    }
    return out;
  }

  /// Udział wspólnych komórek siatki — tania miara „to ta sama trasa”.
  double _similarity(List<LatLng> a, List<LatLng> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    Set<String> cells(List<LatLng> pts) => {
          for (final p in pts)
            '${(p.lon * metersPerDegreeLon(p.lat) / 200).floor()}:'
                '${(p.lat * metersPerDegreeLat / 200).floor()}',
        };
    final ca = cells(a), cb = cells(b);
    final common = ca.intersection(cb).length;
    return common / math.min(ca.length, cb.length);
  }
}
