import '../geo.dart';
import '../models.dart';
import 'blocked_area.dart';
import 'profiles.dart';

/// Kontrakt silnika routingu. Aplikacja NIGDY nie woła silnika bezpośrednio —
/// to jest warunek dołożenia iOS bez przepisywania połowy kodu.
///
/// Implementacje: [RemoteGraphHopper] (faza 1), EmbeddedGraphHopper przez
/// MethodChannel (Android, faza 3), ValhallaFfi (iOS, faza 5).
abstract class RoutingProvider {
  Future<Route> route(
    List<Waypoint> points,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    List<BlockedArea> blockedAreas = const [],
  });

  /// Alternatywne trasy A→B. Domyślnie jedna trasa — tylko GraphHopper online.
  Future<List<Route>> alternatives(
    List<Waypoint> points,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    List<BlockedArea> blockedAreas = const [],
    int maxPaths = 3,
  });

  /// Warianty pętli wracającej do punktu startu.
  Future<List<Route>> roundTrip(
    LatLng start,
    int distanceM,
    RouteProfile profile, {
    ProfileTuning tuning,
    int? seed,
  });

  /// Czy działa bez sieci. UI pokazuje to wprost — użytkownik ma wiedzieć,
  /// czy w górach bez zasięgu przeliczy trasę.
  bool get isOffline;

  bool get supportsRoundTrip;
}

/// Domyślna [RoutingProvider.alternatives] — jedna trasa z [route].
mixin DefaultRouteAlternatives implements RoutingProvider {
  @override
  Future<List<Route>> alternatives(
    List<Waypoint> points,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    List<BlockedArea> blockedAreas = const [],
    int maxPaths = 3,
  }) async =>
      [await route(points, profile, tuning: tuning, blockedAreas: blockedAreas)];
}

/// Minimalny kontrakt HTTP. Pakiet rdzeniowy nie zna `package:http` ani
/// `dart:io` — dzięki temu testy nie potrzebują sieci, a ten sam kod
/// zadziała też w przeglądarce i w CLI.
abstract class HttpTransport {
  Future<HttpReply> post(Uri url, String body, {Map<String, String> headers});

  Future<HttpReply> get(Uri url, {Map<String, String> headers});
}

class HttpReply {
  const HttpReply(this.statusCode, this.body);

  final int statusCode;
  final String body;

  bool get ok => statusCode >= 200 && statusCode < 300;
}
