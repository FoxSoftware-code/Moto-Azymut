import '../geo.dart';
import '../models.dart';
import '../offline/region_coverage.dart';
import 'blocked_area.dart';
import 'profiles.dart';
import 'routing_provider.dart';
import 'routing_reason.dart';

/// Czym liczyć trasy.
enum RoutingMode {
  /// Instancja, a bez zasięgu telefon. Domyślne.
  auto,

  /// Telefon wszędzie, gdzie ma kafle. Dla jadących z wyłączonym transferem.
  preferOffline,

  /// Tylko instancja — pełna jakość profili, także w kiepskim zasięgu.
  onlineOnly,
}

/// Wybiera silnik: instancja czy telefon.
///
/// Planer widzi zwykły [RoutingProvider] i nie wie, że są dwa — to jest cała
/// nagroda za abstrakcję z ARCHITECTURE.md. Wybór zależy od trzech rzeczy:
/// trybu z ustawień, pokrycia trasy pobranym **grafem** (nie mapą!) i tego,
/// czy instancja odpowiada.
///
/// Każda trasa wraca z [RouteSource], więc UI zawsze wie, co pokazać —
/// żaden wybór nie jest cichy.
class CompositeRoutingProvider implements RoutingProvider {
  CompositeRoutingProvider({
    required this.remote,
    required this.offline,
    required this.offlineRegions,
    this.mode = RoutingMode.auto,
    this.coverage = const RegionCoverage(),
  });

  /// Routing przez instancję. `null`, gdy użytkownik żadnej nie podłączył.
  final RoutingProvider? remote;

  /// Routing na telefonie. `null`, gdy silnik nie wstał.
  final RoutingProvider? offline;

  /// Regiony z pobranym **grafem routingu**. Funkcja, a nie lista, bo
  /// użytkownik dociąga i kasuje regiony w trakcie życia providera.
  final List<OfflineRegion> Function() offlineRegions;

  final RoutingMode mode;
  final RegionCoverage coverage;

  /// Czy trasa policzy się bez zasięgu.
  ///
  /// Wymaga **obu** rzeczy naraz: silnika, który wstał, i pobranego grafu.
  /// Sam silnik bez kafli nie policzy niczego, a sama mapa bez grafu daje
  /// tylko tło — i to jest dokładnie ta różnica, którą ekran regionów
  /// musi umieć nazwać.
  @override
  bool get isOffline =>
      offline != null && mode != RoutingMode.onlineOnly && offlineRegions().isNotEmpty;

  /// Pętle układa instancja: silnik na telefonie nie ma `round_trip`.
  @override
  bool get supportsRoundTrip => remote?.supportsRoundTrip ?? false;

  @override
  Future<Route> route(
    List<Waypoint> points,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    List<BlockedArea> blockedAreas = const [],
  }) async {
    final positions = [for (final w in points) w.position];

    return switch (mode) {
      RoutingMode.onlineOnly =>
        _remoteOnly(points, profile, tuning, blockedAreas),
      RoutingMode.preferOffline =>
        _preferOffline(points, profile, tuning, positions, blockedAreas),
      RoutingMode.auto =>
        _auto(points, profile, tuning, positions, blockedAreas),
    };
  }

  @override
  Future<List<Route>> alternatives(
    List<Waypoint> points,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    List<BlockedArea> blockedAreas = const [],
    int maxPaths = 3,
  }) async {
    final remote = this.remote;
    if (remote == null) {
      return [
        await route(points, profile,
            tuning: tuning, blockedAreas: blockedAreas),
      ];
    }
    return remote.alternatives(
      points,
      profile,
      tuning: tuning,
      blockedAreas: blockedAreas,
      maxPaths: maxPaths,
    );
  }

  @override
  Future<List<Route>> roundTrip(
    LatLng start,
    int distanceM,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    int? seed,
  }) async {
    final remote = this.remote;
    if (remote == null) {
      throw RoutingException(
        RoutingErrorKind.network,
        const RoundTripNeedsInstance(),
      );
    }
    return remote.roundTrip(start, distanceM, profile, tuning: tuning, seed: seed);
  }

  Future<Route> _remoteOnly(
    List<Waypoint> points,
    RouteProfile profile,
    ProfileTuning tuning,
    List<BlockedArea> blockedAreas,
  ) async {
    final remote = this.remote;
    if (remote == null) {
      throw RoutingException(
        RoutingErrorKind.network,
        const OnlineOnlyButOffline(),
      );
    }
    return remote.route(points, profile,
        tuning: tuning, blockedAreas: blockedAreas);
  }

  Future<Route> _preferOffline(
    List<Waypoint> points,
    RouteProfile profile,
    ProfileTuning tuning,
    List<LatLng> positions,
    List<BlockedArea> blockedAreas,
  ) async {
    final offline = this.offline;
    if (offline != null && _covered(positions)) {
      return offline.route(points, profile, tuning: tuning);
    }
    final remote = this.remote;
    if (remote == null) {
      throw _noEngine();
    }
    // Wyszliśmy poza graf, więc liczy instancja — ale użytkownik wybrał
    // tryb „licz na telefonie” i ma prawo wiedzieć, że tym razem tak nie było.
    return _withNote(
      await remote.route(points, profile,
          tuning: tuning, blockedAreas: blockedAreas),
      RouteNote.outOfGraphUsedInstance,
    );
  }

  Future<Route> _auto(
    List<Waypoint> points,
    RouteProfile profile,
    ProfileTuning tuning,
    List<LatLng> positions,
    List<BlockedArea> blockedAreas,
  ) async {
    final remote = this.remote;
    final offline = this.offline;

    if (remote == null) {
      if (offline != null && _covered(positions)) {
        return offline.route(points, profile, tuning: tuning);
      }
      throw _noEngine();
    }

    try {
      return await remote.route(points, profile,
          tuning: tuning, blockedAreas: blockedAreas);
    } on RoutingException catch (e) {
      // Tylko awaria SIECI uzasadnia drugie podejście. „Punkt bez drogi
      // w pobliżu” czy „brak połączenia przy tym profilu” to odpowiedzi
      // silnika, a nie usterka łącza — przeliczenie ich drugim silnikiem
      // zamydliłoby powód i dałoby ten sam wynik.
      if (e.kind != RoutingErrorKind.network) rethrow;
      if (offline == null || !_covered(positions)) rethrow;

      return _withNote(
        await offline.route(points, profile, tuning: tuning),
        RouteNote.instanceUnreachableUsedPhone,
      );
    }
  }

  bool _covered(List<LatLng> positions) {
    final regions = offlineRegions();
    if (regions.isEmpty) return false;
    return coverage.check(positions, regions).covered;
  }

  RoutingException _noEngine() => RoutingException(
        RoutingErrorKind.network,
        const NoEngineAvailable(),
      );

  /// Dokleja zdanie o okolicznościach, zachowując resztę [RouteSource].
  static Route _withNote(Route route, RouteNote note) {
    final source = route.source;
    return Route(
      points: route.points,
      distanceM: route.distanceM,
      durationS: route.durationS,
      instructions: route.instructions,
      ascendM: route.ascendM,
      descendM: route.descendM,
      profileId: route.profileId,
      description: route.description,
      majorRoadShare: route.majorRoadShare,
      source: RouteSource(
        engine: source?.engine ?? 'nieznany',
        offline: source?.offline ?? false,
        corridorNames: source?.corridorNames ?? const [],
        degradedFrom: source?.degradedFrom,
        note: note,
      ),
      details: route.details,
    );
  }
}
