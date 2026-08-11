import '../geo.dart';
import 'poi_source.dart';

/// Kolejność zwiedzania: nearest neighbour + 2-opt.
///
/// Liczona na odległościach **w linii prostej**, nie na realnych trasach.
/// Macierz dla 10 punktów to 45 zapytań do silnika — na telefonie w terenie
/// to minuty czekania, a poprawa kolejności rzadko warta jest więcej niż
/// to, co daje geometria. Trasę i tak liczy potem silnik, przez te punkty.
///
/// Start jest **przypięty**: użytkownik stoi tam, gdzie stoi. Przy pętli
/// przypięta jest też meta (ten sam punkt), więc 2-opt nie ma jak wyprowadzić
/// trasy w jedną stronę i zostawić kogoś 200 km od domu.
class Tour {
  const Tour._();

  /// [stops] w dowolnej kolejności → kolejność jazdy, bez [start].
  static List<Poi> order(
    LatLng start,
    List<Poi> stops, {
    bool roundTrip = false,
  }) {
    if (stops.length < 2) return List.of(stops);

    final route = _nearestNeighbour(start, stops);
    return _twoOpt(start, route, roundTrip: roundTrip);
  }

  static List<Poi> _nearestNeighbour(LatLng start, List<Poi> stops) {
    final left = List.of(stops);
    final out = <Poi>[];
    var here = start;
    while (left.isNotEmpty) {
      var best = 0;
      var bestD = haversine(here, left.first.position);
      for (var i = 1; i < left.length; i++) {
        final d = haversine(here, left[i].position);
        if (d < bestD) {
          best = i;
          bestD = d;
        }
      }
      here = left[best].position;
      out.add(left.removeAt(best));
    }
    return out;
  }

  /// Klasyczne 2-opt: odwracaj odcinki, dopóki skracają trasę.
  ///
  /// Limit przebiegów jest twardy, bo to liczy się na telefonie: przy
  /// kilkunastu punktach zysk po trzecim przebiegu jest w granicach szumu,
  /// a użytkownik czeka.
  static List<Poi> _twoOpt(
    LatLng start,
    List<Poi> route, {
    required bool roundTrip,
    int maxPasses = 4,
  }) {
    var best = List.of(route);
    var bestLength = length(start, best, roundTrip: roundTrip);
    for (var pass = 0; pass < maxPasses; pass++) {
      var improved = false;
      for (var i = 0; i < best.length - 1; i++) {
        for (var j = i + 1; j < best.length; j++) {
          final candidate = List.of(best)
            ..setRange(i, j + 1, best.sublist(i, j + 1).reversed);
          final candidateLength = length(start, candidate, roundTrip: roundTrip);
          // Metr zysku to szum zaokrągleń, nie lepsza trasa.
          if (candidateLength < bestLength - 1) {
            best = candidate;
            bestLength = candidateLength;
            improved = true;
          }
        }
      }
      if (!improved) break;
    }
    return best;
  }

  /// Długość trasy w linii prostej. Wystawione, bo tym samym miernikiem
  /// mierzy się kandydatów w [TripPlanner].
  static double length(LatLng start, List<Poi> route, {bool roundTrip = false}) {
    if (route.isEmpty) return 0;
    var sum = haversine(start, route.first.position);
    for (var i = 1; i < route.length; i++) {
      sum += haversine(route[i - 1].position, route[i].position);
    }
    if (roundTrip) sum += haversine(route.last.position, start);
    return sum;
  }
}
