import '../../geo.dart';
import '../../loop/corridor_shaper.dart';
import '../../models.dart';
import '../../offline/elevation.dart';
import '../blocked_area.dart';
import '../profiles.dart';
import '../routing_provider.dart';
import '../routing_reason.dart';
import 'offline_profile.dart';
import 'valhalla_actor.dart';
import 'valhalla_request.dart';
import 'valhalla_response.dart';

/// Routing na silniku działającym **na telefonie**.
///
/// Składa trzy rzeczy, z których żadna nie zna Fluttera ani platformy:
/// profil offline ([OfflineProfile]), przewleczenie trasy przez kręte
/// korytarze ([CorridorRouteShaper]) i sam silnik ([ValhallaActor]).
///
/// Czego ta klasa **nie** robi i dlaczego:
/// - nie wybiera między sobą a instancją — to robi `CompositeRoutingProvider`,
///   bo wybór zależy od pokrycia regionem i od trybu z ustawień;
/// - nie ukrywa, że policzyła trasę inaczej — każdy wynik niesie
///   [RouteSource] z nazwami korytarzy i informacją o zejściu profilu.
class ValhallaRoutingProvider
    with DefaultRouteAlternatives
    implements RoutingProvider {
  ValhallaRoutingProvider({
    required this.actor,
    required this.offlineProfiles,
    this.shaper,
    this.elevation,
    this.language = 'pl-PL',
  });

  final ValhallaActor actor;

  /// Profile offline po identyfikatorze — te same identyfikatory, co
  /// w `profiles/`. Walidator w CI pilnuje, żeby komplet się zgadzał.
  final Map<String, OfflineProfile> offlineProfiles;

  /// Źródło krętości. `null`, gdy baza korytarzy nie jest pobrana —
  /// trasa nadal powstaje, tylko prostsza, i [RouteSource.corridorNames]
  /// zostaje puste, żeby UI mogło to powiedzieć.
  final CorridorRouteShaper? shaper;

  /// Raster wysokości z paczki regionu. `null`, gdy nie pobrano — trasa
  /// powstaje tak samo, tylko bez przewyższeń, a UI mówi o tym wprost.
  ///
  /// Valhalla nie zwraca przewyższeń w `/route`, a jej `elevation_interval`
  /// i tak wymagałby danych wysokościowych na telefonie — więc próbkujemy
  /// je sami po gotowej geometrii. Kafle i warstwa natywna zostają nietknięte.
  final ElevationSource? elevation;

  final String language;

  @override
  bool get isOffline => true;

  /// Valhalla nie ma odpowiednika `algorithm=round_trip`.
  ///
  /// To nie jest problem: pętle układa `LoopPlanner`, który woła wyłącznie
  /// [route], a wbudowany round-trip jest w planerze tylko fallbackiem na
  /// wypadek, gdyby generator nie ułożył niczego.
  @override
  bool get supportsRoundTrip => false;

  @override
  Future<Route> route(
    List<Waypoint> points,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    List<BlockedArea> blockedAreas = const [],
  }) async {
    if (points.length < 2) {
      throw RoutingException(
        RoutingErrorKind.pointNotFound,
        const TooFewPoints(),
      );
    }
    if (!actor.ready) {
      throw RoutingException(
        RoutingErrorKind.server,
        const PhoneEngineNotStarted(),
      );
    }

    final resolved = _resolve(profile.id);
    final offlineProfile = resolved.profile;

    final shaped = await _shape(points, offlineProfile, tuning);

    final request = buildRouteRequest(
      locations: shaped.locations,
      profile: offlineProfile,
      tuning: tuning,
      language: language,
    );

    String reply;
    try {
      reply = await actor.route(request);
    } on ValhallaUnavailable catch (e) {
      throw RoutingException(
        RoutingErrorKind.server,
        const PhoneEngineStopped(),
        details: e.message,
      );
    }

    final route = parseRouteResponse(
      reply,
      profileId: profile.id,
      source: RouteSource(
        engine: 'valhalla',
        offline: true,
        corridorNames: shaped.corridorNames,
        degradedFrom: resolved.degradedFrom,
      ),
    );

    final elevation = this.elevation;
    if (elevation == null) return route;
    final gain = elevationGain(route.points, elevation);
    // `null` znaczy „raster nie pokrywa tej trasy" — wtedy zostają
    // przewyższenia z parsera, czyli `null`. Doklejanie zera byłoby
    // dokładnie tym kłamstwem, którego unika parser.
    if (gain == null) return route;
    return route.copyWith(ascendM: gain.ascend, descendM: gain.descend);
  }

  @override
  Future<List<Route>> roundTrip(
    LatLng start,
    int distanceM,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    int? seed,
  }) async =>
      throw RoutingException(
        RoutingErrorKind.unknown,
        const RoundTripNotSupportedByPhone(),
      );

  Future<ShapedRoute> _shape(
    List<Waypoint> points,
    OfflineProfile profile,
    ProfileTuning tuning,
  ) async {
    final config = profile.corridors(tuning);
    final shaper = this.shaper;
    if (shaper == null || !config.enabled) {
      return ShapedRoute(
        locations: [
          for (final w in points) ShapedLocation(w.position, through: false),
        ],
        corridorNames: const [],
        injected: 0,
      );
    }
    // Trasa z wieloma punktami użytkownika (np. pętla z kotwicami od
    // LoopPlanner) jest już ukształtowana — dokładanie pełnego budżetu
    // korytarzy między każdą parą dałoby zapytanie ponad limitem silnika.
    final budget = points.length > 4 ? (config.maxVia / 2).floor() : config.maxVia;
    return shaper.shape(points, config.copyWith(maxVia: budget));
  }

  /// Profil, którym faktycznie policzymy trasę.
  ///
  /// `curvy_hills` schodzi do `curvy`, bo Valhalla nie zna nachyleń, a baza
  /// korytarzy nie ma wysokości — nie ma czym premiować serpentyn. Zejście
  /// nie jest ciche: wraca w [RouteSource.degradedFrom] i UI o nim mówi.
  ({OfflineProfile profile, String? degradedFrom}) _resolve(String profileId) {
    final requested = offlineProfiles[profileId];
    if (requested == null) {
      throw RoutingException(
        RoutingErrorKind.unknown,
        UnknownOfflineProfile(profileId),
      );
    }
    final fallbackId = requested.degradedTo;
    if (fallbackId == null) return (profile: requested, degradedFrom: null);

    final fallback = offlineProfiles[fallbackId];
    if (fallback == null) return (profile: requested, degradedFrom: null);
    return (profile: fallback, degradedFrom: profileId);
  }
}
