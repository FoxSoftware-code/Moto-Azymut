import 'dart:math' as math;

import '../geo.dart';
import '../hazards/hazards.dart';
import '../models.dart';
import 'maneuver_text.dart';

/// Stan nawigacji po jednej aktualizacji pozycji.
class NavigationState {
  const NavigationState({
    required this.snapped,
    required this.traveledM,
    required this.remainingM,
    required this.remainingS,
    required this.crossTrackM,
    required this.offRoute,
    required this.arrived,
    this.nextManeuver,
    this.distanceToManeuverM,
    this.nextHazard,
    this.distanceToHazardM,
    this.announcement,
  });

  /// Pozycja rzutowana na trasę — to ją rysujemy, nie surowy GPS.
  final LatLng snapped;
  final double traveledM;
  final double remainingM;

  /// Szacowany czas do celu, przeskalowany proporcjonalnie do pozostałego
  /// dystansu. Prościej niż liczyć po krawędziach i wystarczająco dokładnie,
  /// bo profil prędkości i tak pochodzi z silnika.
  final int remainingS;

  /// Odległość od trasy w metrach.
  final double crossTrackM;

  /// Zjazd z trasy potwierdzony kilkoma pomiarami, nie pojedynczym skokiem GPS.
  final bool offRoute;
  final bool arrived;

  final Instruction? nextManeuver;
  final double? distanceToManeuverM;

  /// Najbliższe ostrzeżenie przed nami — fotoradar albo miejsce
  /// podwyższonego ryzyka. `null`, gdy warstwy nie ma albo nic nie zostało.
  final Hazard? nextHazard;
  final double? distanceToHazardM;

  /// Zdanie do wypowiedzenia **teraz**. `null`, gdy nie ma czego mówić —
  /// warstwa TTS nie ma prawa decydować, kiedy się odezwać.
  final String? announcement;
}

/// Sesja nawigacji turn-by-turn.
///
/// Czysta funkcja stanu: dostaje kolejne pozycje, oddaje [NavigationState].
/// Nie zna GPS-u, nie zna syntezatora mowy, nie zna ekranu — dzięki temu
/// całą logikę (zapowiedzi, zjazd z trasy, dojazd) testuje się bez telefonu.
class NavigationSession {
  NavigationSession({
    required this.route,
    this.text = const ManeuverText(),
    this.hazardText = const HazardText(),
    List<Hazard> hazards = const [],
    this.offRouteThresholdM = 50,
    this.offRouteConfirmations = 3,
    this.arrivalRadiusM = 30,
    this.announceAtM = const [400, 150, 40],
    this.hazardAnnounceAtM = 400,
  })  : assert(route.points.length >= 2, 'trasa bez geometrii'),
        _cumulative = _cumulativeDistances(route.points),
        _totalM = pathLength(route.points),
        _hazards = hazardsAlongRoute(route, hazards);

  final Route route;
  final ManeuverText text;
  final HazardText hazardText;

  /// Ostrzeżenia przypięte do trasy, posortowane po dystansie przejazdu.
  /// Puste, gdy instancja nie daje warstwy albo kierowca ją wyłączył —
  /// filtrowanie jest decyzją wyżej, sesja dostaje gotową listę.
  final List<HazardOnRoute> _hazards;

  List<HazardOnRoute> get hazards => List.unmodifiable(_hazards);

  /// Motocykl potrafi jechać poboczem albo obok osi drogi; 50 m to próg,
  /// który nie łapie tego, a łapie pomylony zjazd.
  final double offRouteThresholdM;

  /// Ile kolejnych pomiarów musi potwierdzić zjazd. Pojedynczy odczyt
  /// w tunelu albo między budynkami potrafi odskoczyć o 200 m.
  final int offRouteConfirmations;

  final double arrivalRadiusM;

  /// Progi zapowiedzi w metrach przed manewrem, od najdalszego.
  final List<int> announceAtM;

  /// Ile metrów przed ostrzeżeniem się odzywamy. Jeden próg, nie trzy:
  /// fotoradar wymaga jednej reakcji, a nie prowadzenia za rękę.
  final int hazardAnnounceAtM;

  final List<double> _cumulative;
  final double _totalM;

  int _offRouteStreak = 0;
  double _maxTraveledM = 0;

  /// Zapowiedzi już wypowiedziane: klucz to indeks manewru i próg.
  final Set<String> _spoken = {};

  bool _arrived = false;

  double get totalDistanceM => _totalM;

  /// Zeruje historię zapowiedzi — po przeliczeniu trasy trzeba mówić od nowa.
  void reset() {
    _offRouteStreak = 0;
    _maxTraveledM = 0;
    _spoken.clear();
    _arrived = false;
  }

  NavigationState update(LatLng position) {
    final hit = closestOnPath(position, route.points);
    final traveled = _distanceAt(hit.segmentIndex, hit.point);

    // Postęp nie cofa się przy skoku GPS-u w tył; inaczej licznik „do celu”
    // skakałby w obie strony i zapowiedzi odpalałyby się po raz drugi.
    final progress = math.max(_maxTraveledM, traveled);
    _maxTraveledM = progress;

    final offRoute = _updateOffRoute(hit.distanceM);
    final remaining = math.max(0.0, _totalM - progress);
    final arrived = _updateArrival(position, remaining);

    final hazard = _nextHazard(progress);
    final next = _nextManeuver(progress);
    final toManeuver = next == null
        ? null
        : math.max(0.0, _cumulative[_clampIndex(next.$2.pointIndex)] - progress);

    return NavigationState(
      snapped: hit.point,
      traveledM: progress,
      remainingM: remaining,
      remainingS: _remainingSeconds(remaining),
      crossTrackM: hit.distanceM,
      offRoute: offRoute,
      arrived: arrived,
      nextManeuver: next?.$2,
      distanceToManeuverM: toManeuver,
      nextHazard: hazard?.hazard,
      distanceToHazardM: hazard == null ? null : hazard.atM - progress,
      announcement:
          _announcementFor(next, toManeuver, offRoute, arrived) ??
              _hazardAnnouncement(hazard, progress),
    );
  }

  bool _updateOffRoute(double crossTrack) {
    if (crossTrack > offRouteThresholdM) {
      _offRouteStreak++;
    } else {
      _offRouteStreak = 0;
    }
    return _offRouteStreak >= offRouteConfirmations;
  }

  bool _updateArrival(LatLng position, double remaining) {
    if (_arrived) return true;
    final toEnd = haversine(position, route.points.last);
    if (toEnd <= arrivalRadiusM || remaining <= arrivalRadiusM) {
      _arrived = true;
    }
    return _arrived;
  }

  int _remainingSeconds(double remaining) {
    if (_totalM <= 0 || route.durationS <= 0) return 0;
    return (route.durationS * (remaining / _totalM)).round();
  }

  /// Najbliższy manewr przed nami. Zwraca też jego indeks, bo to on jest
  /// kluczem historii zapowiedzi.
  (int, Instruction)? _nextManeuver(double progress) {
    for (var i = 0; i < route.instructions.length; i++) {
      final instruction = route.instructions[i];
      final at = _cumulative[_clampIndex(instruction.pointIndex)];
      // Manewr uznajemy za miniony dopiero 15 m za nim — inaczej znika
      // z ekranu w chwili, gdy kierowca dopiero wchodzi w zakręt.
      if (at > progress - 15) return (i, instruction);
    }
    return null;
  }

  String? _announcementFor(
    (int, Instruction)? next,
    double? distance,
    bool offRoute,
    bool arrived,
  ) {
    if (offRoute) {
      return _speakOnce('off-route', 'Zjechałeś z trasy');
    }
    if (arrived) {
      return _speakOnce('arrived', 'Jesteś na miejscu');
    }
    if (next == null || distance == null) return null;

    final (index, instruction) = next;
    for (final threshold in announceAtM) {
      if (distance <= threshold) {
        final key = 'm$index@$threshold';
        if (_spoken.contains(key)) continue;
        // Progi mijane hurtem (np. nawigacja włączona 10 m przed skrętem)
        // nie mają wywołać trzech zapowiedzi pod rząd: wygaszamy **wszystkie**
        // progi, przez które już przejechaliśmy, a nie tylko trafiony.
        _spoken.addAll([
          for (final t in announceAtM)
            if (distance <= t) 'm$index@$t',
        ]);
        return text.announcement(instruction, distance);
      }
    }
    return null;
  }

  /// Najbliższe ostrzeżenie przed nami. Minięte przestają istnieć —
  /// fotoradar za plecami to już nie jest informacja.
  HazardOnRoute? _nextHazard(double progress) {
    for (final hazard in _hazards) {
      if (hazard.atM >= progress - 10) return hazard;
    }
    return null;
  }

  /// Zapowiedź ostrzeżenia. Ustępuje manewrom: „za 150 metrów w prawo”
  /// jest ważniejsze niż fotoradar, a dwa zdania naraz to żadne z nich.
  String? _hazardAnnouncement(HazardOnRoute? next, double progress) {
    if (next == null) return null;
    final distance = next.atM - progress;
    if (distance < 0 || distance > hazardAnnounceAtM) return null;
    return _speakOnce(
      'h${next.atM.round()}',
      hazardText.announcement(next.hazard, distance, text: text),
    );
  }

  String? _speakOnce(String key, String phrase) {
    if (_spoken.contains(key)) return null;
    _spoken.add(key);
    return phrase;
  }

  int _clampIndex(int index) => index.clamp(0, _cumulative.length - 1);

  double _distanceAt(int segmentIndex, LatLng snapped) {
    final base = _cumulative[_clampIndex(segmentIndex)];
    return base + haversine(route.points[_clampIndex(segmentIndex)], snapped);
  }

  static List<double> _cumulativeDistances(List<LatLng> points) {
    final out = List<double>.filled(points.length, 0);
    for (var i = 1; i < points.length; i++) {
      out[i] = out[i - 1] + haversine(points[i - 1], points[i]);
    }
    return out;
  }
}
