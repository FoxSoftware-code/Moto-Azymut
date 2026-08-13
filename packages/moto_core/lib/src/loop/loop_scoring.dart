import '../geo.dart';
import '../models.dart';

/// Ocena wariantu pętli. Im wyżej, tym lepiej (0..1).
class LoopScore {
  const LoopScore({
    required this.total,
    required this.distancePenalty,
    required this.curvature,
    required this.majorRoadShare,
    required this.repeatShare,
  });

  final double total;
  final double distancePenalty;
  final double curvature;
  final double majorRoadShare;
  final double repeatShare;

  @override
  String toString() => 'LoopScore(${total.toStringAsFixed(3)}: '
      'dyst ${distancePenalty.toStringAsFixed(2)}, '
      'kręt ${curvature.toStringAsFixed(2)}, '
      'główne ${(majorRoadShare * 100).round()}%, '
      'powtórki ${(repeatShare * 100).round()}%)';
}

/// Kryteria z ARCHITECTURE.md: odchyłka dystansu, średnia krętość, udział
/// dróg głównych, kara za powtórzone odcinki.
///
/// Powtórki ważą tyle, co dystans i krętość (0,30), a nie połowę tego, co
/// one (0,15). Przy starej wadze wariant z 48% trasy przejechanej dwa razy
/// potrafił wygrać rankingiem, bo nadrabiał krętością — a pętla, w której
/// prawie połowę drogi widzi się drugi raz, nie jest pętlą, tylko jazdą tam
/// i z powrotem. Samo przeważenie nie wystarcza (patrz `maxRepeatShare`
/// w [LoopPlanner]): przy kiepskim starcie *wszystkie* warianty są słabe
/// i ranking dalej wybiera najmniej zły.
class LoopScorer {
  const LoopScorer({
    this.distanceWeight = 0.30,
    this.curvatureWeight = 0.30,
    this.majorRoadWeight = 0.10,
    this.repeatWeight = 0.30,
    this.cellSizeM = 60,
  });

  final double distanceWeight;
  final double curvatureWeight;
  final double majorRoadWeight;
  final double repeatWeight;

  /// Bok komórki siatki przy wykrywaniu powtórek. 60 m to kompromis:
  /// mniej łapie szum GPS-owy geometrii, więcej gubi zawrotki na tej
  /// samej drodze — a to właśnie one psują pętlę najbardziej.
  final double cellSizeM;

  LoopScore score(Route route, double targetDistanceM) {
    final deviation =
        (route.distanceM - targetDistanceM).abs() / targetDistanceM;
    // 20% odchyłki to jeszcze dobra trasa, 50% to już inna wycieczka.
    final distanceScore = (1 - deviation / 0.5).clamp(0.0, 1.0);

    // curvature: 1.0 = prosta jak drut, 0.5 = solidne zakręty.
    final curvinessScore = (1 - route.curvatureRatio).clamp(0.0, 1.0) / 0.6;

    final major = route.majorRoadShare ?? 0.0;
    final repeat = repeatedShare(route.points);

    final total = distanceWeight * distanceScore +
        curvatureWeight * curvinessScore.clamp(0.0, 1.0) +
        majorRoadWeight * (1 - major) +
        repeatWeight * (1 - repeat);

    return LoopScore(
      total: total.clamp(0.0, 1.0),
      distancePenalty: deviation,
      curvature: route.curvatureRatio,
      majorRoadShare: major,
      repeatShare: repeat,
    );
  }

  /// Udział trasy przejechanej po raz drugi. Punkty wpadają do komórek
  /// siatki metrycznej; komórka odwiedzona ponownie liczy się jako powtórka.
  double repeatedShare(List<LatLng> points) {
    if (points.length < 3) return 0;
    final seen = <String, int>{};
    var repeated = 0.0;
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      final segLen = haversine(points[i - 1], points[i]);
      total += segLen;
      final key = _cell(points[i]);
      final count = (seen[key] ?? 0) + 1;
      seen[key] = count;
      if (count > 1) repeated += segLen;
    }
    if (total == 0) return 0;
    return (repeated / total).clamp(0.0, 1.0);
  }

  String _cell(LatLng p) {
    final y = (p.lat * metersPerDegreeLat / cellSizeM).floor();
    final x = (p.lon * metersPerDegreeLon(p.lat) / cellSizeM).floor();
    return '$x:$y';
  }
}
