import 'geo.dart';

/// Pasmo krętości odcinka trasy.
///
/// Progi są **te same**, co w nakładce „mapa krętości”
/// (`assets/style/curvy-overlay.json`) i w `scripts/curvature_index.py`.
/// To nie jest zbieg okoliczności do utrzymania ręcznie: gdyby trasa
/// kolorowała się inaczej niż mapa pod nią, użytkownik czytałby dwie różne
/// odpowiedzi na to samo pytanie. Test pilnuje, żeby progi się nie rozjechały.
enum CurvatureBand {
  /// `curvature > 0.92` — poniżej progu, przy którym `curvature_index.py`
  /// w ogóle uznaje odcinek za kręty. Na mapie krętości nie ma tu nic.
  prosto,

  /// `0.82 < curvature <= 0.92`
  lekko,

  /// `0.70 < curvature <= 0.82`
  krete,

  /// `curvature <= 0.70`
  mocno;

  /// Krętość to linia prosta / długość: **im niżej, tym kręciej**.
  static CurvatureBand of(double curvature) {
    if (curvature <= 0.70) return CurvatureBand.mocno;
    if (curvature <= 0.82) return CurvatureBand.krete;
    if (curvature <= 0.92) return CurvatureBand.lekko;
    return CurvatureBand.prosto;
  }

  /// Identyfikator warstwy w stylu nakładki. Puste dla [prosto], bo takiej
  /// warstwy nie ma — prosta droga to brak koloru, a nie własny kolor.
  String get layerId => switch (this) {
        CurvatureBand.mocno => 'krete-mocno',
        CurvatureBand.krete => 'krete-srednio',
        CurvatureBand.lekko => 'krete-lekko',
        CurvatureBand.prosto => '',
      };
}

/// Kawałek trasy o jednorodnej krętości.
class CurvatureRun {
  const CurvatureRun({
    required this.points,
    required this.curvature,
    required this.lengthM,
  });

  /// Punkty odcinka. Sąsiednie odcinki **dzielą** punkt styku, żeby linia
  /// nie miała dziur na granicy pasm.
  final List<LatLng> points;

  /// Średnia krętość odcinka (linia prosta / długość).
  final double curvature;

  final double lengthM;

  CurvatureBand get band => CurvatureBand.of(curvature);
}

/// Domyślne okno pomiarowe. 250 m, dokładnie jak `--window` w
/// `scripts/curvature_index.py` — ta sama droga ma dostać ten sam kolor
/// niezależnie od tego, czy patrzy się na nią przez kafle, czy przez trasę.
const double curvatureWindowM = 250;

/// Tnie trasę na odcinki o jednorodnej krętości.
///
/// Po co: linia trasy zasłania nakładkę „mapy krętości”, więc po policzeniu
/// trasy nie da się już zobaczyć, którędy właściwie ona idzie — kręto czy
/// prosto. Zamiast odsłaniać warstwę pod spodem (i tak pokazywałaby drogi
/// **obok** trasy), kolorujemy samą trasę tym, czym jest.
///
/// Liczy się to z geometrii, więc działa też bez zasięgu i bez kafli
/// krętości — a to jest ten przypadek, w którym mapa krętości i tak by nie
/// pomogła.
List<CurvatureRun> curvatureRuns(
  List<LatLng> points, {
  double windowM = curvatureWindowM,
}) {
  if (points.length < 2) return const [];

  // 1. Okna o długości >= windowM. Ostatnie bywa krótsze i to jest w porządku
  //    — dosypanie go do poprzedniego rozmyłoby krótki, ale ostry odcinek.
  final okna = <({int from, int to, double len})>[];
  var start = 0;
  var acc = 0.0;
  for (var i = 1; i < points.length; i++) {
    acc += haversine(points[i - 1], points[i]);
    if (acc >= windowM) {
      okna.add((from: start, to: i, len: acc));
      start = i;
      acc = 0;
    }
  }
  if (start < points.length - 1) {
    okna.add((from: start, to: points.length - 1, len: acc));
  }
  if (okna.isEmpty) {
    final len = pathLength(points);
    return [
      CurvatureRun(points: points, curvature: curvature(points), lengthM: len),
    ];
  }

  // 2. Sklejanie sąsiednich okien z tego samego pasma w jeden odcinek.
  final out = <CurvatureRun>[];
  var biegFrom = okna.first.from;
  var biegLen = 0.0;
  var biegWsum = 0.0;
  CurvatureBand? biegBand;

  void zamknij(int to) {
    if (biegLen <= 0) return;
    final pts = points.sublist(biegFrom, to + 1);
    if (pts.length < 2) return;
    out.add(CurvatureRun(
      points: pts,
      // Średnia ważona długością okien — tak samo liczy `curvature_index.py`.
      curvature: biegWsum / biegLen,
      lengthM: biegLen,
    ));
  }

  for (final okno in okna) {
    final c = curvature(points.sublist(okno.from, okno.to + 1));
    final band = CurvatureBand.of(c);
    if (biegBand != null && band != biegBand) {
      zamknij(okno.from);
      biegFrom = okno.from;
      biegLen = 0;
      biegWsum = 0;
    }
    biegBand = band;
    biegLen += okno.len;
    biegWsum += c * okno.len;
  }
  zamknij(okna.last.to);
  return out;
}

/// Udział długości trasy w każdym paśmie — do zdania „60% kręto”.
Map<CurvatureBand, double> curvatureShares(List<CurvatureRun> runs) {
  final total = runs.fold<double>(0, (a, r) => a + r.lengthM);
  if (total <= 0) return const {};
  final out = <CurvatureBand, double>{};
  for (final r in runs) {
    out[r.band] = (out[r.band] ?? 0) + r.lengthM / total;
  }
  return out;
}

/// Próbka profilu krętości wzdłuż trasy.
class CurvatureSample {
  const CurvatureSample({required this.distanceM, required this.twistPct});

  /// Dystans od startu w metrach.
  final double distanceM;

  /// Odwrócona krętość w procentach (0 = prosto, 100 = bardzo kręte).
  final double twistPct;
}

/// Profil krętości: próbka na środku każdego odcinka [curvatureRuns].
List<CurvatureSample> curvatureProfile(List<LatLng> points) {
  final runs = curvatureRuns(points);
  if (runs.isEmpty) return const [];

  final cumulative = List<double>.filled(points.length, 0);
  for (var i = 1; i < points.length; i++) {
    cumulative[i] = cumulative[i - 1] + haversine(points[i - 1], points[i]);
  }

  final out = <CurvatureSample>[];
  for (final run in runs) {
    final mid = run.points[run.points.length ~/ 2];
    final idx = points.indexOf(mid);
    final at = idx >= 0
        ? cumulative[idx]
        : (out.isEmpty ? 0.0 : out.last.distanceM);
    out.add(CurvatureSample(
      distanceM: at,
      twistPct: (1 - run.curvature) * 100,
    ));
  }
  return out;
}
