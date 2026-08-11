import 'dart:math' as math;

import '../geo.dart';
import '../geocoding/geocoder.dart';
import '../models.dart';
import '../routing/profiles.dart';
import '../routing/routing_provider.dart';
import 'ai_provider.dart';
import 'openai_provider.dart';
import 'poi_source.dart';
import 'tour.dart';

/// Wynik planowania zdaniem. Trasa jest z silnika, punkty z OSM,
/// od modelu językowego pochodzi wyłącznie [Route.description].
class TripPlan {
  const TripPlan({
    required this.route,
    required this.stops,
    required this.intent,
    required this.start,
    this.notes = const [],
  });

  final Route route;

  /// Punkty, przez które faktycznie policzono trasę — w kolejności jazdy.
  final List<Poi> stops;
  final TripIntent intent;
  final LatLng start;

  /// Co poszło inaczej, niż prosił użytkownik. Pokazywane wprost:
  /// „prosiłeś o wodospady, w tej okolicy nie ma ani jednego” jest
  /// informacją, a cicha podmiana na coś innego — nie.
  final List<String> notes;

  List<Waypoint> get waypoints =>
      waypointsFor(start, stops, roundTrip: intent.roundTrip);

  /// Punkty do silnika: start, przystanki, meta.
  ///
  /// Przy pętli metą jest sam start. Przy trasie w jedną stronę metą jest
  /// ostatni przystanek — nie ma go wtedy na liście dwa razy, bo silnik
  /// policzyłby zerowy odcinek i dołożył manewr „dojechałeś” w środku trasy.
  static List<Waypoint> waypointsFor(
    LatLng start,
    List<Poi> stops, {
    required bool roundTrip,
  }) {
    if (stops.isEmpty) {
      return [
        Waypoint(start, kind: WaypointKind.start),
        Waypoint(start, kind: WaypointKind.finish),
      ];
    }
    final middle = roundTrip ? stops : stops.sublist(0, stops.length - 1);
    return [
      Waypoint(start, kind: WaypointKind.start),
      for (final s in middle) Waypoint(s.position, name: s.label),
      if (roundTrip)
        Waypoint(start, kind: WaypointKind.finish)
      else
        Waypoint(stops.last.position,
            name: stops.last.label, kind: WaypointKind.finish),
    ];
  }
}

/// Planowanie językiem naturalnym.
///
/// Kolejność kroków jest tym, co eliminuje halucynacje (ARCHITECTURE.md →
/// „Warstwa AI”):
///
/// 1. model zamienia zdanie na pola — bez współrzędnych, bo nie ma na nie
///    miejsca w schemacie;
/// 2. miejsce startu na pozycję zamienia geokoder, nie model;
/// 3. kandydatów daje baza POI z OSM;
/// 4. kolejność ustala geometria ([Tour]);
/// 5. trasę liczy silnik;
/// 6. dopiero policzoną trasę model opisuje — i widzi wyłącznie jej liczby.
///
/// Model nigdy nie dostaje zadania „podaj współrzędne” i nigdy nie opisuje
/// trasy, której nie policzył silnik.
class TripPlanner {
  const TripPlanner({
    required this.ai,
    required this.poi,
    required this.routing,
    required this.profiles,
    this.geocoder,
    this.maxStops = 10,
  });

  final AiProvider ai;
  final PoiSource poi;
  final RoutingProvider routing;

  /// Profile tej instancji — model wybiera z nich, a nie wymyśla nazwę.
  final List<RouteProfile> profiles;

  /// `null`, gdy instancja nie ma geokodera. Wtedy „z Kielc” nie zadziała
  /// i planujemy od pozycji podanej przez aplikację, mówiąc o tym wprost.
  final Geocoder? geocoder;

  /// Sufit liczby przystanków. Każdy to punkt pośredni w zapytaniu do
  /// silnika, a trasa przez trzydzieści zamków nie jest trasą na weekend.
  final int maxStops;

  /// [near] to punkt odniesienia z aplikacji: pozycja z GPS albo środek
  /// mapy. Używany jako start, gdy zdanie nie nazywa miejsca.
  Future<TripPlan> plan(
    String prompt, {
    required LatLng near,
    ProfileTuning tuning = ProfileTuning.neutral,
    String? fallbackProfileId,
  }) async {
    final intent = await ai.parseIntent(prompt);
    final notes = <String>[];

    final start = await _resolveStart(intent, near, notes);
    final profile = _profileFor(intent, fallbackProfileId);
    final maxKm = intent.maxKm ?? 200;

    final candidates = await poi.near(
      start,
      _searchRadiusM(maxKm, intent.roundTrip),
      categories: intent.poiTags,
      limit: 60,
    );

    if (candidates.isEmpty && intent.poiTags.isNotEmpty) {
      // Zamiast cichej podmiany na „cokolwiek w okolicy”: powiedz, że tego
      // tu nie ma, i spróbuj bez filtra kategorii.
      notes.add(
        'W tej okolicy nie ma nic z kategorii: ${intent.poiTags.join(', ')}.',
      );
      candidates.addAll(await poi.near(
        start,
        _searchRadiusM(maxKm, intent.roundTrip),
        limit: 60,
      ));
    }
    if (candidates.isEmpty) {
      throw AiException(
        'W okolicy nie ma żadnych miejsc w bazie instancji — nie ma z czego '
        'ułożyć trasy.',
      );
    }

    final picked = _spread(candidates, maxKm);
    final ordered = Tour.order(start, picked, roundTrip: intent.roundTrip);

    final route = await routing.route(
      TripPlan.waypointsFor(start, ordered, roundTrip: intent.roundTrip),
      profile,
      tuning: tuning,
    );

    // Opis leci na końcu i jest **opcjonalny**: trasa bez zdania od modelu
    // jest nadal trasą, a padnięty endpoint AI nie ma prawa skasować
    // dziesięciu zapytań do silnika.
    String? description;
    try {
      description = await ai.describeRoute(RouteSummary(
        distanceM: route.distanceM,
        durationS: route.durationS,
        curvature: route.curvatureRatio,
        ascendM: route.ascendM,
        profileId: route.profileId ?? profile.id,
        start: start,
        end: route.points.isEmpty ? null : route.points.last,
        viaNames: [for (final s in ordered) s.label],
      ));
    } on Object catch (_) {
      notes.add('Trasa jest policzona, opisu nie udało się pobrać.');
    }

    if (intent.maxKm != null && route.distanceM > intent.maxKm! * 1000 * 1.25) {
      notes.add(
        'Trasa wyszła dłuższa niż zamówione ${intent.maxKm} km '
        '(${(route.distanceM / 1000).round()} km) — tyle wychodzi przez '
        'te miejsca.',
      );
    }

    return TripPlan(
      route: Route(
        points: route.points,
        distanceM: route.distanceM,
        durationS: route.durationS,
        instructions: route.instructions,
        ascendM: route.ascendM,
        descendM: route.descendM,
        profileId: route.profileId ?? profile.id,
        description: description,
        majorRoadShare: route.majorRoadShare,
      ),
      stops: ordered,
      intent: intent,
      start: start,
      notes: notes,
    );
  }

  Future<LatLng> _resolveStart(
    TripIntent intent,
    LatLng near,
    List<String> notes,
  ) async {
    final query = intent.startQuery;
    if (query == null) return near;
    final coder = geocoder;
    if (coder == null) {
      notes.add('Instancja nie ma wyszukiwarki miejsc — start wzięty '
          'z bieżącej pozycji, a nie z „$query”.');
      return near;
    }
    try {
      final places = await coder.search(query, near: near, limit: 1);
      if (places.isEmpty) {
        notes.add('Nie znalazłem miejsca „$query” — start z bieżącej pozycji.');
        return near;
      }
      return places.first.position;
    } on Object catch (_) {
      notes.add('Wyszukiwarka miejsc nie odpowiedziała — start z bieżącej '
          'pozycji, a nie z „$query”.');
      return near;
    }
  }

  RouteProfile _profileFor(TripIntent intent, String? fallbackId) {
    final wanted = intent.profileId ?? fallbackId;
    return profiles.firstWhere(
      (p) => p.id == wanted,
      orElse: () => profiles.firstWhere(
        (p) => p.id == 'curvy',
        orElse: () => profiles.first,
      ),
    );
  }

  /// Promień szukania kandydatów.
  ///
  /// Pętla o obwodzie D mieści się mniej więcej w kole o promieniu D/(2π),
  /// więc szukanie dalej to szukanie miejsc, których trasa i tak nie
  /// dotknie. Dla trasy w jedną stronę sufitem jest sam dystans.
  static double _searchRadiusM(int maxKm, bool roundTrip) {
    final meters = maxKm * 1000.0;
    final radius = roundTrip ? meters / (2 * math.pi) : meters * 0.6;
    return radius.clamp(5000.0, 150000.0);
  }

  /// Filtr gęstości: dwa zamki po dwóch stronach tej samej ulicy to jeden
  /// przystanek, nie dwa. Bez tego cała trasa potrafi zmieścić się
  /// w jednym mieście, bo tam jest najgęściej.
  List<Poi> _spread(List<Poi> candidates, int maxKm) {
    final minGapM = (maxKm * 1000 / (maxStops * 2)).clamp(1500.0, 25000.0);
    final picked = <Poi>[];
    for (final poi in candidates) {
      if (picked.length >= maxStops) break;
      final tooClose = picked.any(
        (p) => haversine(p.position, poi.position) < minGapM,
      );
      if (!tooClose) picked.add(poi);
    }
    // Wszystko w jednej kupce (gęste stare miasto): lepiej wziąć kilka
    // najbliższych niż nie ułożyć trasy w ogóle.
    if (picked.isEmpty) picked.addAll(candidates.take(3));
    return picked;
  }
}
