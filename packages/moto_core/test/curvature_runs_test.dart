
import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Prosta jak drut: punkty co 50 m wzdłuż jednego azymutu.
List<LatLng> _prosta(int metrow) {
  const start = LatLng(50, 20);
  return [for (var d = 0; d <= metrow; d += 50) destination(start, d.toDouble(), 90)];
}

/// Serpentyna: punkty na okręgu, czyli krętość jak w górskim zjeździe.
List<LatLng> _serpentyna(int punktow, double promienM) {
  const srodek = LatLng(50, 20);
  return [
    for (var i = 0; i < punktow; i++)
      destination(srodek, promienM, (i * 360 / punktow) % 360),
  ];
}

void main() {
  group('CurvatureBand', () {
    // Progi muszą zgadzać się z `assets/style/curvy-overlay.json`
    // i z `scripts/curvature_index.py`. Rozjazd znaczy, że trasa mówi co
    // innego niż mapa pod nią.
    test('progi pasm są te same, co w nakładce', () {
      expect(CurvatureBand.of(0.70), CurvatureBand.mocno);
      expect(CurvatureBand.of(0.69), CurvatureBand.mocno);
      expect(CurvatureBand.of(0.82), CurvatureBand.krete);
      expect(CurvatureBand.of(0.71), CurvatureBand.krete);
      expect(CurvatureBand.of(0.92), CurvatureBand.lekko);
      expect(CurvatureBand.of(0.83), CurvatureBand.lekko);
      expect(CurvatureBand.of(0.93), CurvatureBand.prosto);
      expect(CurvatureBand.of(1.0), CurvatureBand.prosto);
    });

    test('prosto nie ma własnej warstwy w stylu', () {
      expect(CurvatureBand.prosto.layerId, isEmpty);
      expect(CurvatureBand.mocno.layerId, 'krete-mocno');
      expect(CurvatureBand.krete.layerId, 'krete-srednio');
      expect(CurvatureBand.lekko.layerId, 'krete-lekko');
    });
  });

  group('curvatureRuns', () {
    test('prosta droga to jeden odcinek i pasmo „prosto”', () {
      final runs = curvatureRuns(_prosta(3000));
      expect(runs, hasLength(1));
      expect(runs.single.band, CurvatureBand.prosto);
      expect(runs.single.curvature, closeTo(1.0, 0.01));
    });

    // Promień 60 m, a nie 300: przy 250-metrowym oknie łuk o promieniu 300 m
    // jest lokalnie niemal prosty (cięciwa/łuk ≈ 0,97) i to jest poprawna
    // odpowiedź — „kręto” zaczyna się tam, gdzie zakręt mieści się w oknie.
    test('serpentyna ląduje w paśmie „bardzo kręte”', () {
      final runs = curvatureRuns(_serpentyna(64, 60));
      expect(runs, isNotEmpty);
      expect(runs.first.band, CurvatureBand.mocno);
    });

    test('trasa prosta-kręta-prosta rozpada się na odcinki', () {
      final pts = <LatLng>[
        ..._prosta(2000),
        // Zygzak: co 40 m w bok, czyli krętość daleko poniżej 0.7.
        for (var i = 0; i < 40; i++)
          destination(
            destination(const LatLng(50, 20), 2000 + i * 40.0, 90),
            i.isEven ? 120 : -120,
            0,
          ),
      ];
      final runs = curvatureRuns(pts);
      expect(runs.length, greaterThan(1),
          reason: 'zmiana charakteru drogi ma dzielić linię');
      expect(runs.map((r) => r.band).toSet().length, greaterThan(1));
    });

    test('sąsiednie odcinki dzielą punkt styku — linia bez dziur', () {
      final pts = <LatLng>[
        ..._prosta(1500),
        for (var i = 0; i < 30; i++)
          destination(
            destination(const LatLng(50, 20), 1500 + i * 40.0, 90),
            i.isEven ? 120 : -120,
            0,
          ),
      ];
      final runs = curvatureRuns(pts);
      for (var i = 1; i < runs.length; i++) {
        final koniec = runs[i - 1].points.last;
        final poczatek = runs[i].points.first;
        expect(haversine(koniec, poczatek), lessThan(1.0),
            reason: 'przerwa między odcinkami byłaby widoczna jako dziura');
      }
    });

    test('pusta i jednopunktowa trasa nie wywracają liczenia', () {
      expect(curvatureRuns(const []), isEmpty);
      expect(curvatureRuns(const [LatLng(50, 20)]), isEmpty);
    });

    test('trasa krótsza niż okno to nadal jeden odcinek', () {
      final runs = curvatureRuns(_prosta(100));
      expect(runs, hasLength(1));
    });

    test('udziały pasm sumują się do jedynki', () {
      final runs = curvatureRuns(_serpentyna(64, 400));
      final shares = curvatureShares(runs);
      expect(shares.values.fold<double>(0, (a, b) => a + b), closeTo(1.0, 1e-9));
    });
  });
}
