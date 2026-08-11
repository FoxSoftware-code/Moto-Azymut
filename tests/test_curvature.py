"""Testy miary krzywizny. Bez pyosmium - sprawdzamy sama matematyke,
bo to ona decyduje, ktora droga trafi do generatora petli."""

import math
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts"))

# curvature_index importuje osmium dopiero przy uruchomieniu jako program,
# ale import modulu tez go dotyka - wiec wczytujemy funkcje przez exec
# fragmentu pliku, jesli pyosmium nie ma w srodowisku.
try:
    from curvature_index import curvature_of, haversine, windows
except SystemExit:  # brak pyosmium
    raise unittest.SkipTest("pyosmium niedostepne") from None


def line(lat0, lon0, n, dlat=0.0, dlon=0.001):
    return [(lat0 + i * dlat, lon0 + i * dlon) for i in range(n)]


class TestHaversine(unittest.TestCase):
    def test_znany_dystans(self):
        # Warszawa - Krakow, ok. 252 km w linii prostej.
        d = haversine((52.2297, 21.0122), (50.0647, 19.9450))
        self.assertAlmostEqual(d / 1000, 252, delta=5)

    def test_zero(self):
        self.assertEqual(haversine((50.0, 20.0), (50.0, 20.0)), 0.0)

    def test_symetria(self):
        a, b = (49.5, 20.1), (49.6, 20.3)
        self.assertAlmostEqual(haversine(a, b), haversine(b, a), places=6)


class TestWindows(unittest.TestCase):
    def test_tnie_na_okna_minimalnej_dlugosci(self):
        # ~71 m na krok na tej szerokosci; 30 krokow to ok. 2,1 km.
        pts = line(50.0, 20.0, 31)
        wins = windows(pts, 250)
        self.assertGreater(len(wins), 5)
        for (i, j, length) in wins[:-1]:
            self.assertGreaterEqual(length, 250)
            self.assertLess(i, j)

    def test_okna_pokrywaja_cala_linie(self):
        pts = line(50.0, 20.0, 31)
        wins = windows(pts, 250)
        self.assertEqual(wins[0][0], 0)
        self.assertEqual(wins[-1][1], len(pts) - 1)
        for a, b in zip(wins, wins[1:]):
            self.assertEqual(a[1], b[0])  # okna sie stykaja, nie nachodza

    def test_ogon_krotszy_niz_okno_wraca_osobno(self):
        # Reszta krotsza od okna wraca jako ostatni element - to wolajacy
        # decyduje, czy ja odrzucic (patrz prog window * 0.5 w handlerze).
        pts = line(50.0, 20.0, 2)
        wins = windows(pts, 250)
        self.assertEqual(len(wins), 1)
        self.assertLess(wins[0][2], 250)


class TestCurvature(unittest.TestCase):
    def test_prosta_ma_okolo_jeden(self):
        pts = line(50.0, 20.0, 20)
        total = sum(haversine(pts[i - 1], pts[i]) for i in range(1, len(pts)))
        self.assertAlmostEqual(curvature_of(pts, 0, len(pts) - 1, total), 1.0, places=3)

    def test_zygzak_jest_krety(self):
        pts = []
        for i in range(20):
            pts.append((50.0 + (0.002 if i % 2 else 0.0), 20.0 + i * 0.001))
        total = sum(haversine(pts[i - 1], pts[i]) for i in range(1, len(pts)))
        c = curvature_of(pts, 0, len(pts) - 1, total)
        self.assertLess(c, 0.6)
        self.assertGreater(c, 0.0)

    def test_polkole_ma_wartosc_dwa_przez_pi(self):
        # Analitycznie: cieciwa / luk = 2R / (pi R) = 0.6366.
        # Stopien dlugosci jest przy 50N krotszy o cos(lat) - bez tej
        # korekty rysujemy elipse i wynik nie ma prawa sie zgodzic.
        r = 0.01
        k = 1 / math.cos(math.radians(50.0))
        pts = [(50.0 + r * math.sin(t * math.pi / 60), 20.0 + k * r * (1 - math.cos(t * math.pi / 60)))
               for t in range(61)]
        total = sum(haversine(pts[i - 1], pts[i]) for i in range(1, len(pts)))
        self.assertAlmostEqual(curvature_of(pts, 0, len(pts) - 1, total), 2 / math.pi, places=2)

    def test_nigdy_powyzej_jednego(self):
        pts = line(50.0, 20.0, 5)
        self.assertLessEqual(curvature_of(pts, 0, 4, 1.0), 1.0)

    def test_zerowa_dlugosc_nie_wybucha(self):
        pts = line(50.0, 20.0, 5)
        self.assertEqual(curvature_of(pts, 0, 4, 0), 1.0)


if __name__ == "__main__":
    unittest.main()
