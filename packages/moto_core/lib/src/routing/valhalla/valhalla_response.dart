import 'dart:convert';

import '../../geo.dart';
import '../../models.dart';
import '../../polyline.dart';
import '../routing_reason.dart';
import 'valhalla_errors.dart';
import 'valhalla_maneuvers.dart';

/// Parsuje odpowiedź `/route` Valhalli na [Route] z rdzenia.
///
/// Odpowiednik `_parsePath` z [RemoteGraphHopper]. Różnice wobec niego nie
/// są przypadkowe i każda ma powód opisany przy polu.
Route parseRouteResponse(
  String body, {
  required String profileId,
  RouteSource? source,
}) {
  Map<String, Object?> json;
  try {
    json = jsonDecode(body) as Map<String, Object?>;
  } on Object catch (e) {
    throw RoutingException(
      RoutingErrorKind.server,
      const MalformedResponse(),
      details: e,
    );
  }

  // Warstwa natywna zamienia każdy wyjątek C++ na JSON z `error_code`, więc
  // to jedno miejsce łapie i błędy silnika, i awarie samej biblioteki.
  if (json.containsKey('error_code') || json.containsKey('error')) {
    throw valhallaError(json);
  }

  final trip = json['trip'];
  if (trip is! Map<String, Object?>) {
    throw RoutingException(
      RoutingErrorKind.server,
      const MalformedResponse(),
      details: json,
    );
  }

  final legs = trip['legs'];
  if (legs is! List || legs.isEmpty) {
    throw RoutingException(
      RoutingErrorKind.noConnection,
      const NoRouteReturned(),
    );
  }

  final points = <LatLng>[];
  final instructions = <Instruction>[];
  // Licznik udziału dróg głównych. Zbierany w tej samej pętli co manewry,
  // bo `Instruction` tej flagi nie potrzebuje do niczego innego.
  var maneuverLengthKm = 0.0;
  var highwayLengthKm = 0.0;
  var sawHighwayFlag = false;

  for (final rawLeg in legs) {
    if (rawLeg is! Map<String, Object?>) continue;
    // Etapy sklejamy w jedną polilinię. Ostatni punkt etapu jest pierwszym
    // następnego, więc bez pominięcia duplikatu w trasie siedziałby zerowy
    // odcinek — a `NavigationSession` liczy po nim postęp.
    final shape = rawLeg['shape'];
    final legPoints = shape is String ? _decodeShape(shape) : const <LatLng>[];
    final joins =
        points.isNotEmpty && legPoints.isNotEmpty && points.last == legPoints.first;
    // Indeks 0 tego etapu wskazuje na punkt, który JUŻ jest w trasie, gdy
    // etapy się stykają — stąd przesunięcie o jeden mniej. Bez tego każdy
    // manewr po pierwszym etapie wskazywałby punkt za daleko, a nawigacja
    // zapowiadałaby skręt po jego minięciu.
    final offset = joins ? points.length - 1 : points.length;
    points.addAll(joins ? legPoints.skip(1) : legPoints);

    final maneuvers = rawLeg['maneuvers'];
    if (maneuvers is! List) continue;
    for (final rawManeuver in maneuvers) {
      if (rawManeuver is! Map<String, Object?>) continue;
      instructions.add(_instruction(rawManeuver, offset: offset));

      final lengthKm = (rawManeuver['length'] as num?)?.toDouble() ?? 0;
      maneuverLengthKm += lengthKm;
      final highway = rawManeuver['highway'];
      if (highway is bool) {
        sawHighwayFlag = true;
        if (highway) highwayLengthKm += lengthKm;
      }
    }
  }

  if (points.isEmpty) {
    throw RoutingException(
      RoutingErrorKind.server,
      const ResponseWithoutGeometry(),
    );
  }

  final summary = trip['summary'];
  final lengthKm = summary is Map ? (summary['length'] as num?)?.toDouble() : null;
  final timeS = summary is Map ? (summary['time'] as num?)?.toDouble() : null;

  return Route(
    points: points,
    // `directions_options.units` ustawiamy na kilometry, więc `length` jest
    // w kilometrach — stąd mnożnik. Przy braku podsumowania liczymy
    // z geometrii, jak GraphHopper.
    distanceM: lengthKm != null ? lengthKm * 1000 : pathLength(points),
    durationS: (timeS ?? 0).round(),
    // Valhalla nie zwraca przewyższeń w `/route`. Zero byłoby kłamstwem
    // („płaska trasa”), więc zostaje `null` — UI już to znosi.
    ascendM: null,
    descendM: null,
    profileId: profileId,
    instructions: instructions,
    // Liczone z flagi `highway` manewrów, ważone ich długością. To jest
    // WĘŻSZA definicja niż online: GraphHopper bierze `road_class` i sumuje
    // {motorway, trunk, primary}, a flaga Valhalli obejmuje autostrady
    // i ekspresówki — drogi krajowe z niej nie wynikają. Liczba jest więc
    // porównywalna MIĘDZY trasami offline, ale nie z trasą z instancji;
    // klasy drogi per krawędź nie ma w `/route` (jest w `/trace_attributes`,
    // którego nie wystawiamy przez FFI).
    //
    // `null`, gdy żaden manewr flagi nie miał — starsze kafle albo inny
    // silnik. Zero byłoby wtedy kłamstwem („ani metra po ekspresówce”).
    majorRoadShare: sawHighwayFlag && maneuverLengthKm > 0
        ? highwayLengthKm / maneuverLengthKm
        : null,
    source: source,
  );
}

/// Valhalla koduje polilinię z **sześcioma** miejscami po przecinku,
/// GraphHopper z pięcioma. Piątka na danych Valhalli daje współrzędne
/// dziesięciokrotnie za duże — czyli trasę na oceanie zamiast błędu.
List<LatLng> _decodeShape(String shape) {
  final points = Polyline.decode(shape, precision: 6);
  if (!_plausible(points)) {
    throw RoutingException(
      RoutingErrorKind.server,
      const GeometryUnreadable(),
    );
  }
  return points;
}

/// Ta sama kontrola co w [RemoteGraphHopper]: geometria z routingu jest
/// gęsta, więc skok liczony w setkach kilometrów znaczy, że dekodujemy nie
/// to, co przyszło. Próg zostawia zapas na najdłuższe krawędzie promowe.
const _maxGapM = 100000.0;

bool _plausible(List<LatLng> pts) {
  for (var i = 0; i < pts.length; i++) {
    final p = pts[i];
    if (p.lat < -90 || p.lat > 90 || p.lon < -180 || p.lon > 180) return false;
    if (i > 0 && haversine(pts[i - 1], p) > _maxGapM) return false;
  }
  return true;
}

Instruction _instruction(Map<String, Object?> raw, {required int offset}) {
  final streets = raw['street_names'];
  return Instruction(
    sign: signForManeuverType((raw['type'] as num?)?.toInt()),
    text: (raw['instruction'] as String?) ?? '',
    // Valhalla podaje długość manewru w kilometrach (patrz `units`), a czas
    // w sekundach — inaczej niż GraphHopper, który daje metry i milisekundy.
    distanceM: ((raw['length'] as num?)?.toDouble() ?? 0) * 1000,
    durationS: ((raw['time'] as num?)?.toDouble() ?? 0).round(),
    // Indeksy są liczone w obrębie etapu, a my sklejamy etapy w jedną
    // polilinię — bez przesunięcia manewry z drugiego etapu wskazywałyby
    // na początek trasy.
    pointIndex: offset + ((raw['begin_shape_index'] as num?)?.toInt() ?? 0),
    streetName: streets is List && streets.isNotEmpty ? '${streets.first}' : null,
    exitNumber: (raw['roundabout_exit_count'] as num?)?.toInt(),
  );
}
