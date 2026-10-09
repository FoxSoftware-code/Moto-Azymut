import 'dart:math' as math;

import '../geo.dart';
import '../geocoding/place_source.dart';
import '../models.dart';
import '../routing/profiles.dart';
import '../routing/routing_provider.dart';
import '../routing/routing_reason.dart';
import 'corridor_source.dart';
import 'loop_scoring.dart';

/// Czym obsadzamy punkty na okręgu.
///
/// To jest wybór **charakteru** pętli, a nie optymalizacji: te same 100 km
/// z tego samego miejsca da trzy różne wycieczki.
enum LoopAnchors {
  /// Kręte korytarze z bazy instancji. Domyślne — po to jest ta baza.
  /// Bez niej planer schodzi do [circle] i mówi o tym wprost.
  corridors,

  /// Miejscowości: miasta, miasteczka i wsie z indeksu geokodera. Pętla
  /// prowadzi wtedy przez miejsca, w których da się zatrzymać i coś zjeść,
  /// kosztem zakrętów — bo drogi między wsiami bywają proste.
  places,

  /// Same punkty na okręgu, bez dociągania do czegokolwiek. Najbliżej
  /// wbudowanego `round_trip` GraphHoppera: nie obiecuje niczego poza
  /// dystansem i tym, że wróci się w to samo miejsce.
  circle,
}

/// Wariant pętli wraz z oceną i uzasadnieniem do pokazania w UI.
class LoopCandidate {
  const LoopCandidate({
    required this.route,
    required this.score,
    required this.anchors,
    this.corridorNames = const [],
    this.placeNames = const [],
    this.overRepeatLimit = false,
  });

  final Route route;
  final LoopScore score;

  /// Punkty, przez które kazaliśmy poprowadzić trasę.
  final List<LatLng> anchors;

  /// Nazwy korytarzy, do których udało się przypiąć punkty — z tego
  /// powstaje zdanie „przez Przełęcz Salomona i drogę na Rabassę”.
  final List<String> corridorNames;

  /// Nazwy miejscowości na trasie w trybie [LoopAnchors.places]. Ten sam
  /// pomysł, co [corridorNames], tylko że pętlę opisuje się wtedy przez
  /// „Chęciny, Bodzentyn, Łagów”, a nie przez nazwy dróg.
  final List<String> placeNames;

  /// Wariant przekroczył próg powtórek, ale został pokazany, bo nie było
  /// nic lepszego. UI ma to powiedzieć wprost, zamiast udawać, że to
  /// normalna propozycja.
  final bool overRepeatLimit;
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
  /// Dawny stały promień snapowania (do faz 0–6). Zostaje jako punkt
  /// odniesienia dla `tool/calibrate_loop.dart --snap 15000`.
  static const double defaultSnapRadiusM = 15000;

  /// Promień snapowania proporcjonalny do promienia okręgu kotwic: połowa
  /// promienia, w granicach 3–15 km.
  ///
  /// Przy stałych 15 km i pętli 100 km (okrąg ~10 km) kotwica potrafi uciec
  /// do korytarza dalej od startu niż sam okrąg — wtedy `k` przestaje
  /// cokolwiek sterować. Pomiar z października 2026 (świętokrzyskie,
  /// 6 startów × 60/100/150 km): przy stałym snapie p90 odchyłki dystansu
  /// wynosiło 70–138% dla **każdego** `k`, przy skalowanym 12–21% w okolicy
  /// optimum. ARCHITECTURE.md → „Trasa pętlowa”.
  static double snapRadiusFor(int distanceM, double circleFactor) =>
      (distanceM / (2 * math.pi) * circleFactor * 0.5).clamp(3000.0, 15000.0);

  LoopPlanner({
    required this.routing,
    this.corridors,
    this.places,
    this.scorer = const LoopScorer(),
    this.circleFactor = 0.55,
    this.snapRadiusM,
    this.candidateCount = 16,
    this.resultCount = 3,
    this.maxRepeatShare = 0.35,
  });

  final RoutingProvider routing;

  /// Indeks miejscowości do trybu [LoopAnchors.places]. `null` albo pusta
  /// odpowiedź znaczy, że instancja tego nie wystawia — tryb jest wtedy
  /// niedostępny, a nie po cichu gorszy.
  final PlaceSource? places;

  /// Sufit udziału odcinków przejechanych dwa razy.
  ///
  /// Sama kara w rankingu nie wystarcza: przy starcie w ślepym końcu doliny
  /// **każdy** wariant ma dużo powtórek i ranking i tak pokaże 48%, bo nie
  /// ma czego pokazać obok. Próg wycina takie warianty z listy, a gdy nie
  /// zostaje nic — wraca najlepszy z [LoopCandidate.overRepeatLimit], żeby
  /// UI mogło powiedzieć „z tego miejsca się nie da”, zamiast podawać złą
  /// pętlę jako dobrą.

  /// Bez bazy korytarzy planer nadal działa — po prostu snapuje do
  /// surowych punktów okręgu. Wynik jest wtedy wyraźnie gorszy i UI
  /// powinno o tym powiedzieć, zamiast udawać, że wszystko gra.
  final CorridorSource? corridors;

  final LoopScorer scorer;

  /// `R = D / (2π) × k`. Współczynnik zbija promień, bo drogi nie
  /// biegną po okręgu — realna trasa jest dłuższa niż obwód.
  ///
  /// 0.55 jest **zmierzone** (`tool/calibrate_loop.dart`, snap skalowany):
  /// mediana odchyłki 5,1%, p90 12,5%, średni znak +5%. Zgadnięte wcześniej
  /// 0.65 dawało niższą medianę (3,2%), ale p90 20,8% — a dla kierowcy
  /// liczy się ogon: pętla o 30 km za długa psuje dzień bardziej, niż
  /// 3 km różnicy w typowym przypadku. Próbka to jedno województwo, więc
  /// pomiar warto powtórzyć na górach i na nizinach. Przy podmianie tej
  /// liczby nie trzeba ruszać testów — czytają ją stąd.
  final double circleFactor;

  final double maxRepeatShare;

  /// Stały promień snapowania. `null` — skalowany z długością pętli
  /// ([snapRadiusFor]), i tak ma być w produkcji.
  final double? snapRadiusM;
  final int candidateCount;
  final int resultCount;

  /// Zwraca [resultCount] najlepszych wariantów, od najlepszego.
  ///
  /// [onProgress] dostaje (policzone, wszystkie) — generowanie pętli to
  /// kilkanaście zapytań do silnika i UI musi mieć co pokazywać.
  /// Pętla na czas: dopasowuje dystans iteracyjnie do docelowego czasu jazdy.
  Future<List<LoopCandidate>> planByDuration({
    required LatLng start,
    required int durationS,
    required RouteProfile profile,
    ProfileTuning tuning = ProfileTuning.neutral,
    LoopAnchors anchors = LoopAnchors.corridors,
    int? seed,
    void Function(int done, int total)? onProgress,
  }) async {
    if (durationS < 1800) {
      throw ArgumentError.value(durationS, 'durationS', 'Poniżej 30 min nie ma sensu');
    }
    // Start: ~55 km/h średnio na krętej trasie.
    var distanceM = (durationS / 3600.0 * 55000).round().clamp(10000, 600000);
    List<LoopCandidate>? last;
    for (var attempt = 0; attempt < 3; attempt++) {
      last = await plan(
        start: start,
        distanceM: distanceM,
        profile: profile,
        tuning: tuning,
        anchors: anchors,
        seed: seed,
        onProgress: onProgress,
      );
      if (last.isEmpty) break;
      final actual = last.first.route.durationS;
      if (actual <= 0) break;
      final err = (actual - durationS).abs() / durationS;
      if (err < 0.12) return last;
      distanceM =
          (distanceM * durationS / actual).round().clamp(10000, 600000);
    }
    if (last != null && last.isNotEmpty) return last;
    throw RoutingException(
      RoutingErrorKind.noConnection,
      const NoLoopFound(),
    );
  }

  Future<List<LoopCandidate>> plan({
    required LatLng start,
    required int distanceM,
    required RouteProfile profile,
    ProfileTuning tuning = ProfileTuning.neutral,
    LoopAnchors anchors = LoopAnchors.corridors,
    int? seed,
    void Function(int done, int total)? onProgress,
  }) async {
    if (distanceM < 10000) {
      throw ArgumentError.value(distanceM, 'distanceM', 'Pętla poniżej 10 km nie ma sensu');
    }
    final rnd = math.Random(seed ?? DateTime.now().millisecondsSinceEpoch);
    final radius = distanceM / (2 * math.pi) * circleFactor;
    final snapRadius = snapRadiusM ?? snapRadiusFor(distanceM, circleFactor);

    final candidates = <LoopCandidate>[];
    var done = 0;
    for (var attempt = 0; attempt < candidateCount; attempt++) {
      final anchorCount = 4 + rnd.nextInt(3); // 4..6
      final offset = rnd.nextDouble() * 360;
      final clockwise = rnd.nextBool();

      final raw = _circlePoints(start, radius, anchorCount, offset, clockwise);
      final snapped = <LatLng>[];
      final names = <String>[];
      // Promień snapowania (15 km) bywa większy niż odstęp sąsiednich
      // punktów okręgu, więc bez pamięci użytych korytarzy dwa punkty
      // trafiają w ten sam środek — i w trasie ląduje ta sama kotwica
      // dwa razy. Pamięć jest per wariant, bo różne warianty mają prawo
      // korzystać z tych samych dróg.
      final used = <int>{};
      final placeNames = <String>[];
      for (final p in raw) {
        final hit = await _snap(p, snapRadius, used, anchors, placeNames);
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
          corridorNames: anchors == LoopAnchors.corridors ? names : const [],
          placeNames: anchors == LoopAnchors.places ? placeNames : const [],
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
        const NoLoopFound(),
      );
    }

    candidates.sort((a, b) => b.score.total.compareTo(a.score.total));

    // Próg powtórek działa PRZED odsiewaniem podobnych: inaczej dwa warianty
    // z 48% wypchnęłyby z listy ten jeden z 20%, bo są od niego wyżej
    // w rankingu i zajęłyby miejsca „różnorodnością”.
    final within =
        candidates.where((c) => c.score.repeatShare <= maxRepeatShare).toList();
    if (within.isNotEmpty) {
      return _diverse(within).take(resultCount).toList();
    }

    // Nic nie zmieściło się w progu — start jest po prostu kiepski na pętlę
    // tej długości. Oddajemy najlepsze, co jest, ale oznaczone.
    return [
      for (final c in _diverse(candidates).take(resultCount))
        LoopCandidate(
          route: c.route,
          score: c.score,
          anchors: c.anchors,
          corridorNames: c.corridorNames,
          placeNames: c.placeNames,
          overRepeatLimit: true,
        ),
    ];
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

  /// Snap do środka najkrętszego jeszcze nieużytego korytarza w promieniu.
  /// Gdy w promieniu nie ma nic krętego albo wszystko poszło już pod inną
  /// kotwicę — zostaje punkt surowy; silnik i tak dociągnie go do
  /// najbliższej drogi, a dwa razy ten sam punkt byłby gorszy niż punkt
  /// mniej kręty.
  Future<(LatLng, String?)> _snap(
    LatLng p,
    double radius,
    Set<int> used,
    LoopAnchors mode,
    List<String> placeNames,
  ) async {
    switch (mode) {
      case LoopAnchors.circle:
        return (p, null);
      case LoopAnchors.places:
        return _snapToPlace(p, radius, used, placeNames);
      case LoopAnchors.corridors:
        return _snapToCorridor(p, radius, used);
    }
  }

  Future<(LatLng, String?)> _snapToCorridor(
      LatLng p, double radius, Set<int> used) async {
    final source = corridors;
    if (source == null) return (p, null);
    final hits = await source.near(p, radius, limit: 8, maxCurvature: 0.92);
    for (final hit in hits) {
      if (!used.add(hit.id)) continue;
      return (hit.mid, hit.name);
    }
    return (p, null);
  }

  /// Snap do najbliższej jeszcze nieużytej miejscowości.
  ///
  /// Pamięć użytych idzie po nazwie, a nie po id: indeks nie ma stabilnych
  /// identyfikatorów między wersjami danych, a dwie różne wsie o tej samej
  /// nazwie w promieniu 15 km i tak byłyby dla kierowcy tym samym punktem
  /// („znowu Wólka”).
  Future<(LatLng, String?)> _snapToPlace(
    LatLng p,
    double radius,
    Set<int> used,
    List<String> placeNames,
  ) async {
    final source = places;
    if (source == null) return (p, null);
    // maxRank 2, a nie 3: przy 3 wchodzą dzielnice („Śródmieście”), przez co
    // kilka kotwic potrafi wylądować w tym samym mieście, a opis pętli mówi
    // o dzielnicach zamiast o miejscowościach. 2 to miasto, miasteczko, wieś.
    final hits = await source.near(p, radius, limit: 12, maxRank: 2);
    for (final hit in hits) {
      if (placeNames.contains(hit.name)) continue;
      placeNames.add(hit.name);
      // Hash nazwy trafia do `used` tylko po to, żeby sygnatura była wspólna
      // z korytarzami — sama pamięć siedzi w `placeNames`.
      used.add(hit.name.hashCode);
      return (hit.position, hit.name);
    }
    return (p, null);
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
