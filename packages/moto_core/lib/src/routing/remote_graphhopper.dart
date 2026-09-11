import 'dart:convert';
import 'dart:math' as math;

import '../geo.dart';
import '../models.dart';
import '../polyline.dart';
import 'blocked_area.dart';
import 'profiles.dart';
import 'route_details.dart';
import 'routing_provider.dart';
import 'routing_reason.dart';

/// Routing przez GraphHoppera na instancji użytkownika.
///
/// Adres bierze się z ustawień (`/instance.json`), nigdy z kodu.
class RemoteGraphHopper implements RoutingProvider {
  RemoteGraphHopper({
    required this.baseUrl,
    required this.transport,
    this.locale = 'pl',
    this.serverProfile = 'moto',
    this.apiKey,
    this.elevation = true,
  });

  /// Adres instancji, np. `https://moto.example.org` albo `http://192.168.1.10:8080`.
  final Uri baseUrl;
  final HttpTransport transport;
  final String locale;

  /// Nazwa profilu bazowego po stronie serwera (patrz graphhopper-config.yml).
  final String serverProfile;
  final String? apiKey;

  /// Czy instancja ma zaimportowane dane wysokościowe. Sterują tym dwie
  /// rzeczy naraz: prośba do silnika i **liczba wartości na punkt
  /// w zakodowanej polilinii**.
  ///
  /// Wartość musi pochodzić z `/instance.json`, bo z samej odpowiedzi
  /// silnika nie da się jej odgadnąć: polilinia 2D odczytana jako 3D daje
  /// mniej punktów, ale wciąż wiarygodne współrzędne (sprawdzone —
  /// przesunięcie rzędu kilometra, żaden warunek sensowności tego nie łapie).
  /// Kontrola niżej wyłapuje tylko rozjazdy skrajne.
  final bool elevation;

  @override
  bool get isOffline => false;

  @override
  bool get supportsRoundTrip => true;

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
    final body = _baseRequest(profile, tuning, blockedAreas)
      ..['points'] = [
        for (final w in points) [w.position.lon, w.position.lat],
      ];
    final json = await _post(body);
    final paths = json['paths'];
    if (paths is! List || paths.isEmpty) {
      throw RoutingException(
        RoutingErrorKind.noConnection,
        const NoRouteReturned(),
      );
    }
    return _parsePath(paths.first as Map<String, Object?>, profile.id);
  }

  @override
  Future<List<Route>> alternatives(
    List<Waypoint> points,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    List<BlockedArea> blockedAreas = const [],
    int maxPaths = 3,
  }) async {
    if (points.length < 2) {
      throw RoutingException(
        RoutingErrorKind.pointNotFound,
        const TooFewPoints(),
      );
    }
    final body = _baseRequest(profile, tuning, blockedAreas)
      ..['points'] = [
        for (final w in points) [w.position.lon, w.position.lat],
      ]
      ..['algorithm'] = 'alternative_route'
      ..['alternative_route.max_paths'] = maxPaths.clamp(2, 5);
    final json = await _post(body);
    final paths = json['paths'];
    if (paths is! List || paths.isEmpty) {
      throw RoutingException(
        RoutingErrorKind.noConnection,
        const NoRouteReturned(),
      );
    }
    return [
      for (final p in paths)
        _parsePath(p as Map<String, Object?>, profile.id),
    ];
  }

  @override
  Future<List<Route>> roundTrip(
    LatLng start,
    int distanceM,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    int? seed,
  }) async {
    // Wbudowany round_trip GraphHoppera jest fallbackiem — bierze losowe
    // punkty na okręgu bez oglądania się na krętość. Właściwy generator
    // (LoopPlanner) snapuje do korytarzy z bazy i ocenia warianty.
    final body = _baseRequest(profile, tuning, const [])
      ..['points'] = [
        [start.lon, start.lat]
      ]
      ..['algorithm'] = 'round_trip'
      ..['round_trip.distance'] = distanceM
      ..['round_trip.seed'] = seed ?? DateTime.now().millisecondsSinceEpoch % 100000;

    final json = await _post(body);
    final paths = json['paths'];
    if (paths is! List || paths.isEmpty) {
      throw RoutingException(
        RoutingErrorKind.noConnection,
        const RoundTripFailed(),
      );
    }
    return [
      for (final p in paths)
        _parsePath(p as Map<String, Object?>, profile.id),
    ];
  }

  Map<String, Object?> _baseRequest(
    RouteProfile profile,
    ProfileTuning tuning,
    List<BlockedArea> blockedAreas,
  ) {
    final model = BlockedArea.mergeIntoModel(
      profile.customModel(tuning),
      blockedAreas,
    );
    return {
      'profile': serverProfile,
      'locale': locale,
      'points_encoded': true,
      'elevation': elevation,
      'instructions': true,
      'calc_points': true,
      // Bez tego serwer policzy trasę wagami zamrożonymi przy imporcie
      // i custom model zostanie zignorowany.
      'ch.disable': true,
      // road_class — scoring pętli; surface i max_speed — warstwa trasy i HUD.
      'details': const ['road_class', 'surface', 'max_speed'],
      'custom_model': model,
    };
  }

  Future<Map<String, Object?>> _post(Map<String, Object?> body) async {
    final url = baseUrl.replace(
      path: _joinPath(baseUrl.path, 'route'),
      queryParameters: apiKey == null ? null : {'key': apiKey},
    );
    HttpReply reply;
    try {
      reply = await transport.post(
        url,
        jsonEncode(body),
        headers: const {'Content-Type': 'application/json'},
      );
    } on Object catch (e) {
      throw RoutingException(
        RoutingErrorKind.network,
        InstanceUnreachable(url),
        details: e,
      );
    }

    Map<String, Object?> json;
    try {
      json = jsonDecode(reply.body) as Map<String, Object?>;
    } on Object catch (e) {
      throw RoutingException(
        RoutingErrorKind.server,
        NotRoutingResponse(reply.statusCode),
        details: e,
      );
    }
    if (!reply.ok) throw _errorFrom(json, reply.statusCode);
    return json;
  }

  /// GraphHopper opisuje przyczynę w `hints`, a nie w kodzie HTTP.
  /// Rozróżnienie ma znaczenie produktowe: „punkt poza regionem” to
  /// podpowiedź, żeby dociągnąć sąsiednie województwo, a nie błąd sieci.
  RoutingException _errorFrom(Map<String, Object?> json, int status) {
    final hints = json['hints'];
    // Surowa treść od silnika. Nie jest tłumaczona i nie ma być — to jedyny
    // ślad po nieznanym błędzie, a zgadnięta kategoria byłaby gorsza.
    final message = json['message'] as String?;
    if (hints is List) {
      for (final h in hints) {
        if (h is! Map) continue;
        final details = '${h['details'] ?? ''}';
        final idx = (h['point_index'] as num?)?.toInt();
        if (details.contains('PointOutOfBoundsException')) {
          return RoutingException(
            RoutingErrorKind.pointOutOfBounds,
            PointOutOfRegion(idx),
            details: details,
          );
        }
        if (details.contains('PointNotFoundException')) {
          return RoutingException(
            RoutingErrorKind.pointNotFound,
            PointOffRoad(idx),
            details: details,
          );
        }
        if (details.contains('ConnectionNotFound')) {
          return RoutingException(
            RoutingErrorKind.noConnection,
            const NoConnectionForProfile(),
            details: details,
          );
        }
      }
    }
    return RoutingException(
      status >= 500 ? RoutingErrorKind.server : RoutingErrorKind.unknown,
      EngineRejected(message),
      details: json,
    );
  }

  Route _parsePath(Map<String, Object?> path, String profileId) {
    final encoded = path['points'];
    List<LatLng> pts;
    if (encoded is String) {
      pts = _decodePoints(encoded);
    } else if (encoded is Map && encoded['coordinates'] is List) {
      pts = [
        for (final c in encoded['coordinates'] as List)
          LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()),
      ];
    } else {
      throw RoutingException(
        RoutingErrorKind.server,
        const ResponseWithoutGeometry(),
      );
    }
    final detailsRaw = path['details'];
    return Route(
      points: pts,
      distanceM: (path['distance'] as num?)?.toDouble() ?? pathLength(pts),
      durationS: (((path['time'] as num?)?.toDouble() ?? 0) / 1000).round(),
      ascendM: (path['ascend'] as num?)?.toDouble(),
      descendM: (path['descend'] as num?)?.toDouble(),
      profileId: profileId,
      instructions: _parseInstructions(path['instructions']),
      majorRoadShare: _majorRoadShare(detailsRaw, pts),
      details: parseRouteDetails(detailsRaw, pts),
      // Trasa z instancji. UI nie musi o tym nic mówić - to jest stan
      // domyslny - ale bez tego pola nie odroznilby jej od offline'owej.
      source: const RouteSource(engine: 'graphhopper', offline: false),
    );
  }

  List<LatLng> _decodePoints(String encoded) {
    final pts = Polyline.decode(encoded, is3d: elevation);
    if (_plausible(pts)) return pts;
    // Najczęstsza przyczyna: instancja zbudowana bez `graph.elevation`,
    // a klient prosi o wysokość (albo odwrotnie). Mówimy to wprost,
    // zamiast rysować trasę przez pół Europy.
    throw RoutingException(
      RoutingErrorKind.server,
      const ElevationMismatch(),
    );
  }

  /// Geometria z routingu jest gęsta — kolejne punkty dzieli zwykle
  /// kilkadziesiąt metrów. Skok liczony w setkach kilometrów oznacza,
  /// że dekodujemy nie to, co przyszło. Próg 100 km zostawia zapas na
  /// najdłuższe krawędzie promowe.
  static const _maxGapM = 100000.0;

  static bool _plausible(List<LatLng> pts) {
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      if (p.lat < -90 || p.lat > 90 || p.lon < -180 || p.lon > 180) return false;
      if (i > 0 && haversine(pts[i - 1], p) > _maxGapM) return false;
    }
    return true;
  }

  static const _majorClasses = {'motorway', 'trunk', 'primary'};

  /// `details` przychodzi jako lista trójek [odIndeksu, doIndeksu, wartość].
  /// Liczymy udział wagą długości, nie liczbą krawędzi — 200 m łącznicy
  /// nie może ważyć tyle samo co 30 km krajowej.
  double? _majorRoadShare(Object? details, List<LatLng> pts) {
    if (details is! Map) return null;
    final entries = details['road_class'];
    if (entries is! List || entries.isEmpty || pts.length < 2) return null;

    final cum = List<double>.filled(pts.length, 0);
    for (var i = 1; i < pts.length; i++) {
      cum[i] = cum[i - 1] + haversine(pts[i - 1], pts[i]);
    }
    final total = cum.last;
    if (total <= 0) return null;

    var major = 0.0;
    for (final e in entries) {
      if (e is! List || e.length < 3) continue;
      final from = (e[0] as num).toInt().clamp(0, pts.length - 1);
      final to = (e[1] as num).toInt().clamp(0, pts.length - 1);
      final value = '${e[2]}'.toLowerCase();
      if (_majorClasses.contains(value)) {
        major += (cum[to] - cum[from]).abs();
      }
    }
    return (major / total).clamp(0.0, 1.0);
  }

  List<Instruction> _parseInstructions(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final i in raw)
        if (i is Map<String, Object?>)
          Instruction(
            sign: (i['sign'] as num?)?.toInt() ?? 0,
            text: (i['text'] as String?) ?? '',
            distanceM: (i['distance'] as num?)?.toDouble() ?? 0,
            durationS: (((i['time'] as num?)?.toDouble() ?? 0) / 1000).round(),
            pointIndex: _firstInterval(i['interval']),
            streetName: i['street_name'] as String?,
            exitNumber: (i['exit_number'] as num?)?.toInt(),
          ),
    ];
  }

  int _firstInterval(Object? interval) =>
      interval is List && interval.isNotEmpty
          ? math.max(0, (interval.first as num).toInt())
          : 0;

  static String _joinPath(String base, String suffix) {
    final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return '$b/$suffix';
  }
}
