"""Testy serwera POI.

Sprawdzają to, na czym stoi warstwa AI: że współrzędne kandydatów biorą
się z bazy (a nie z modelu językowego), że promień odsiewa to, co zostało
z prostokąta R-tree, że nienazwane POI nie zapychają wyniku i że złe
parametry dostają 400, a nie 500 w środku planowania.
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

from poi_server import Poi, make_handler  # noqa: E402

SCHEMA = """
CREATE TABLE poi (
  id        INTEGER PRIMARY KEY,
  osm_type  TEXT NOT NULL,
  osm_id    INTEGER NOT NULL,
  category  TEXT NOT NULL,
  name      TEXT,
  lat       REAL NOT NULL,
  lon       REAL NOT NULL,
  elevation REAL,
  tags      TEXT NOT NULL
);
CREATE VIRTUAL TABLE poi_rtree USING rtree(id, min_lon, max_lon, min_lat, max_lat);
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
"""

# Kielce i okolica. Odleglosci od (50.86, 20.63):
#   1 Zamek w Checinach ~11 km
#   2 Punkt widokowy     ~6 km
#   3 Bezimienny         ~1 km  (bez nazwy - nie do zapowiedzenia)
#   4 Zamek w Malborku ~350 km  (poza promieniem)
ROWS = [
    (1, "w", 100, "zamek", "Zamek w Checinach", 50.80, 20.46, 350.0, '{"name": "Zamek w Checinach"}'),
    (2, "n", 101, "widok", "Punkt widokowy", 50.91, 20.63, 400.0, '{}'),
    (3, "n", 102, "widok", None, 50.865, 20.635, None, '{}'),
    (4, "w", 103, "zamek", "Zamek w Malborku", 54.04, 19.03, 20.0, '{}'),
]


def build_db(path):
    db = sqlite3.connect(path)
    db.executescript(SCHEMA)
    db.executemany("INSERT INTO poi VALUES (?,?,?,?,?,?,?,?,?)", ROWS)
    db.executemany(
        "INSERT INTO poi_rtree VALUES (?,?,?,?,?)",
        [(r[0], r[6] - 0.01, r[6] + 0.01, r[5] - 0.01, r[5] + 0.01) for r in ROWS],
    )
    db.execute("INSERT INTO meta VALUES ('region', 'test')")
    db.commit()
    db.close()


class TestZapytanie(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.dir.name, "poi.sqlite")
        build_db(self.path)
        self.poi = Poi(self.path)

    def tearDown(self):
        self.dir.cleanup()

    def test_promien_odsiewa_to_co_zostalo_z_prostokata(self):
        hits = self.poi.near(50.86, 20.63, 20000, [], 10)
        self.assertEqual(
            {h["name"] for h in hits},
            {"Zamek w Checinach", "Punkt widokowy"},
        )

    def test_kolejnosc_od_najblizszego(self):
        hits = self.poi.near(50.86, 20.63, 20000, [], 10)
        self.assertEqual(hits[0]["name"], "Punkt widokowy")

    def test_kategoria_zawezasa_wynik(self):
        hits = self.poi.near(50.86, 20.63, 20000, ["zamek"], 10)
        self.assertEqual([h["name"] for h in hits], ["Zamek w Checinach"])

    def test_nieznana_kategoria_daje_pusto_a_nie_blad(self):
        # Model jezykowy potrafi wymyslic kategorie, ktorej nie ma w bazie.
        self.assertEqual(self.poi.near(50.86, 20.63, 20000, ["zamki_krzyzackie"], 10), [])

    def test_bez_nazwy_nie_wchodzi_do_wyniku(self):
        hits = self.poi.near(50.86, 20.63, 20000, [], 10)
        self.assertNotIn(3, [h["id"] for h in hits])

    def test_dystans_wraca_z_wynikiem(self):
        hits = self.poi.near(50.86, 20.63, 20000, ["widok"], 10)
        self.assertAlmostEqual(hits[0]["distance_m"] / 1000, 5.6, delta=0.5)

    def test_tagi_wracaja_jako_obiekt_a_nie_napis(self):
        hits = self.poi.near(50.86, 20.63, 20000, ["zamek"], 10)
        self.assertEqual(hits[0]["tags"]["name"], "Zamek w Checinach")

    def test_limit_obcina_wynik(self):
        self.assertEqual(len(self.poi.near(50.86, 20.63, 20000, [], 1)), 1)

    def test_kategorie_z_licznikami(self):
        self.assertEqual(self.poi.categories(), {"widok": 2, "zamek": 2})


class TestHttp(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.TemporaryDirectory()
        path = os.path.join(cls.dir.name, "poi.sqlite")
        build_db(path)
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(Poi(path)))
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

    def test_zwraca_poi(self):
        status, body = self.get("/poi?lat=50.86&lon=20.63&r=20000")
        self.assertEqual(status, 200)
        self.assertEqual(body["poi"][0]["name"], "Punkt widokowy")

    def test_atrybucja_jedzie_z_kazda_odpowiedzia(self):
        # ODbL: POI trafiaja na mape i do GPX-a, wiec atrybucja nie moze
        # zostac w dokumentacji.
        _, body = self.get("/poi?lat=50.86&lon=20.63&r=20000")
        self.assertIn("OpenStreetMap", body["attribution"])

    def test_brak_wspolrzednych_to_400(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/poi?r=20000")
        self.assertEqual(e.exception.code, 400)

    def test_smiec_zamiast_liczby_to_400_a_nie_500(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/poi?lat=tak&lon=nie")
        self.assertEqual(e.exception.code, 400)

    def test_promien_ponad_sufit_to_400(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/poi?lat=50.86&lon=20.63&r=9999999")
        self.assertEqual(e.exception.code, 400)

    def test_kategorie_pod_wlasna_sciezka(self):
        status, body = self.get("/poi/categories")
        self.assertEqual(status, 200)
        self.assertEqual(body["categories"]["zamek"], 2)

    def test_health_mowi_ile_jest_danych(self):
        status, body = self.get("/health")
        self.assertEqual(status, 200)
        self.assertEqual(body["poi"], len(ROWS))
        self.assertEqual(body["meta"]["region"], "test")

    def test_nieznana_sciezka_to_404(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/cokolwiek")
        self.assertEqual(e.exception.code, 404)


if __name__ == "__main__":
    unittest.main()
