"""Testy serwera krętych korytarzy.

Sprawdzają to, na czym stoi generator pętli: że w promieniu wychodzą
korytarze z promienia (a nie z prostokąta R-tree), że kolejność jest ta
sama, co w rdzeniu (najpierw krętość, przy remisie bliżej), i że złe
parametry dostają 400, a nie 500 w środku wyjazdu.
"""

import json
import os
import sqlite3
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts"))

from corridor_server import Corridors, bbox, haversine, make_handler  # noqa: E402

SCHEMA = """
CREATE TABLE corridors (
  id            INTEGER PRIMARY KEY,
  way_id        INTEGER NOT NULL,
  name          TEXT,
  ref           TEXT,
  road_class    TEXT,
  surface       TEXT,
  length_m      REAL NOT NULL,
  curvature     REAL NOT NULL,
  beeline_ratio REAL NOT NULL,
  mid_lat       REAL NOT NULL,
  mid_lon       REAL NOT NULL,
  geometry      TEXT NOT NULL
);
CREATE VIRTUAL TABLE corridors_rtree USING rtree(
  id, min_lon, max_lon, min_lat, max_lat
);
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
"""

# Kielce i okolica. Odleglosci od (50.86, 20.63):
#   1 Przelecz      ~6 km, kretosc 0.68
#   2 Osiedlowa     ~0 km, kretosc 0.90
#   3 Serpentyna    ~9 km, kretosc 0.68  (remis kretosci, dalej niz 1)
#   4 Daleka      ~130 km, kretosc 0.60  (poza promieniem)
ROWS = [
    (1, 10, "Przelecz", None, "tertiary", "asphalt", 1800.0, 0.68, 0.7, 50.91, 20.63),
    (2, 11, "Osiedlowa", None, "residential", "asphalt", 400.0, 0.90, 0.9, 50.861, 20.631),
    (3, 12, "Serpentyna", None, "tertiary", "gravel", 2400.0, 0.68, 0.7, 50.94, 20.63),
    (4, 13, "Daleka", None, "tertiary", "asphalt", 900.0, 0.60, 0.6, 52.00, 21.00),
]


def build_db(path):
    db = sqlite3.connect(path)
    db.executescript(SCHEMA)
    db.executemany(
        "INSERT INTO corridors VALUES (?,?,?,?,?,?,?,?,?,?,?,'{}')",
        ROWS,
    )
    db.executemany(
        "INSERT INTO corridors_rtree VALUES (?,?,?,?,?)",
        [(r[0], r[10] - 0.02, r[10] + 0.02, r[9] - 0.02, r[9] + 0.02) for r in ROWS],
    )
    db.execute("INSERT INTO meta VALUES ('region', 'test')")
    db.commit()
    db.close()


class TestGeometria(unittest.TestCase):
    def test_prostokat_obejmuje_promien(self):
        min_lat, max_lat, min_lon, max_lon = bbox(50.0, 20.0, 15000)
        # Punkt dokladnie na polnoc o 15 km musi sie zmiescic.
        self.assertLessEqual(50.0 + 15000 / 111320.0, max_lat + 1e-9)
        self.assertGreaterEqual(min_lat, 50.0 - 15000 / 111000.0)
        self.assertGreater(max_lon - min_lon, max_lat - min_lat,
                           msg="okno musi byc szersze niz wyzsze poza rownikiem")

    def test_biegun_nie_wywraca_dzielenia(self):
        # cos(90 st.) == 0. Bez zabezpieczenia byloby dzielenie przez zero.
        min_lat, max_lat, min_lon, max_lon = bbox(90.0, 0.0, 1000)
        self.assertTrue(all(isinstance(v, float) for v in (min_lat, max_lat, min_lon, max_lon)))


class TestZapytanie(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.dir.name, "corr.sqlite")
        build_db(self.path)
        self.corridors = Corridors(self.path)

    def tearDown(self):
        self.dir.cleanup()

    def test_promien_odsiewa_to_co_zostalo_z_prostokata(self):
        hits = self.corridors.near(50.86, 20.63, 15000, 10, 1.0)
        self.assertEqual({h["name"] for h in hits}, {"Przelecz", "Osiedlowa", "Serpentyna"})

    def test_kolejnosc_najpierw_kretosc_potem_odleglosc(self):
        hits = self.corridors.near(50.86, 20.63, 15000, 10, 1.0)
        self.assertEqual([h["name"] for h in hits], ["Przelecz", "Serpentyna", "Osiedlowa"])

    def test_prog_kretosci_wycina_proste_drogi(self):
        hits = self.corridors.near(50.86, 20.63, 15000, 10, 0.8)
        self.assertNotIn("Osiedlowa", [h["name"] for h in hits])

    def test_limit_obcina_wynik(self):
        self.assertEqual(len(self.corridors.near(50.86, 20.63, 15000, 1, 1.0)), 1)

    def test_pusto_gdy_nic_nie_ma_w_poblizu(self):
        self.assertEqual(self.corridors.near(10.0, 10.0, 15000, 5, 1.0), [])

    def test_odleglosc_liczona_haversine(self):
        # Kontrola sanity: 0.05 st. szerokosci to ok. 5,5 km.
        self.assertAlmostEqual(haversine(50.86, 20.63, 50.91, 20.63) / 1000, 5.6, delta=0.3)


class TestHttp(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.TemporaryDirectory()
        path = os.path.join(cls.dir.name, "corr.sqlite")
        build_db(path)
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(Corridors(path)))
        cls.base = "http://127.0.0.1:%d" % cls.server.server_address[1]
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.dir.cleanup()

    def get(self, path):
        with urllib.request.urlopen(self.base + path, timeout=5) as r:
            return r.status, json.loads(r.read().decode("utf-8"))

    def test_zwraca_korytarze(self):
        status, body = self.get("/corridors?lat=50.86&lon=20.63&r=15000")
        self.assertEqual(status, 200)
        self.assertEqual(body["corridors"][0]["name"], "Przelecz")
        self.assertIn("road_class", body["corridors"][0])

    def test_brak_wspolrzednych_to_400(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/corridors?r=15000")
        self.assertEqual(e.exception.code, 400)

    def test_smiec_zamiast_liczby_to_400_a_nie_500(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/corridors?lat=tak&lon=nie")
        self.assertEqual(e.exception.code, 400)

    def test_promien_ponad_sufit_to_400(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/corridors?lat=50.86&lon=20.63&r=999999")
        self.assertEqual(e.exception.code, 400)

    def test_health_mowi_ile_jest_danych(self):
        status, body = self.get("/health")
        self.assertEqual(status, 200)
        self.assertEqual(body["corridors"], len(ROWS))
        self.assertEqual(body["meta"]["region"], "test")

    def test_nieznana_sciezka_to_404(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/cokolwiek")
        self.assertEqual(e.exception.code, 404)


if __name__ == "__main__":
    unittest.main()
