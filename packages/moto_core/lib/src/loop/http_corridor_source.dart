import 'dart:convert';

import '../geo.dart';
import '../routing/routing_provider.dart';
import 'corridor_source.dart';

/// Korytarze z instancji (`GET /corridors`).
///
/// Baza `curvy_corridors_<region>.sqlite` waży kilkadziesiąt megabajtów
/// i mieszka na serwerze — telefon jej nie ma, więc pyta o okolicę punktu.
/// Serwuje ją `scripts/corridor_server.py`; zdolność w `instance.json`
/// nazywa się `corridors`.
///
/// Awaria jest **cicha i pusta**, nie wyjątkiem: generator pętli bez
/// korytarzy nadal działa (snapuje do surowych punktów okręgu), a wywalenie
/// się całego planowania dlatego, że instancja nie odpowiedziała na jedno
/// z kilkudziesięciu zapytań, byłoby gorszym wynikiem niż gorsza pętla.
class HttpCorridorSource implements CorridorSource {
  const HttpCorridorSource({
    required this.endpoint,
    required this.transport,
  });

  final Uri endpoint;
  final HttpTransport transport;

  @override
  Future<List<Corridor>> near(
    LatLng center,
    double radiusM, {
    int limit = 20,
    double? maxCurvature,
  }) async {
    final url = endpoint.replace(queryParameters: {
      ...endpoint.queryParameters,
      'lat': '${center.lat}',
      'lon': '${center.lon}',
      'r': '${radiusM.round()}',
      'limit': '$limit',
      if (maxCurvature != null) 'max_curvature': '$maxCurvature',
    });

    try {
      final reply = await transport.get(url);
      if (!reply.ok) return const [];
      return parse(reply.body);
    } on Object catch (_) {
      return const [];
    }
  }

  /// Wystawione osobno, żeby dało się testować bez sieci.
  static List<Corridor> parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    final items = decoded['corridors'];
    if (items is! List) return const [];

    final out = <Corridor>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final lat = (raw['lat'] as num?)?.toDouble();
      final lon = (raw['lon'] as num?)?.toDouble();
      final curvature = (raw['curvature'] as num?)?.toDouble();
      // Bez środka i bez krętości rekord jest bezużyteczny — to do nich
      // snapujemy i po nich sortujemy.
      if (lat == null || lon == null || curvature == null) continue;
      out.add(Corridor(
        id: (raw['id'] as num?)?.toInt() ?? 0,
        curvature: curvature,
        lengthM: (raw['length_m'] as num?)?.toDouble() ?? 0,
        mid: LatLng(lat, lon),
        name: raw['name'] as String?,
        roadClass: raw['road_class'] as String?,
        surface: raw['surface'] as String?,
      ));
    }
    return out;
  }
}
