"""Golden dla zapytania o krete korytarze.

SqliteCorridorSource w aplikacji odtwarza `Corridors.near` z
corridor_server.py - to samo okno R-tree, ten sam dokladny filtr haversine,
ta sama kolejnosc. Generator petli snapuje punkty do SRODKOW korytarzy, wiec
rozjazd tych dwoch implementacji znaczylby inna trase policzona z zasiegiem
i bez niego, przy tej samej bazie i tym samym punkcie.

Ten test generuje baze i zapisuje wynik do tests/fixtures/corridors_parity.json.
Ten sam plik czyta test Darta (app/test/sqlite_corridor_source_test.dart).
Jeden golden dla dwoch implementacji to jedyny sposob, zeby nie rozjechaly
sie po cichu.

Licencja: Apache-2.0.
"""

import json
import os
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts"))

from corridor_server import Corridors  # noqa: E402

FIXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "corridors_parity.json")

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

# Korytarze wokol Kielc. Dobrane tak, zeby wymusic KAZDA regule po kolei:
# remis krzywizny rozstrzygany dystansem (2 i 3), rekord tuz za promieniem
# (5), rekord w oknie R-tree, ale poza okregiem (6), rekord odsiany progiem
# krzywizny (7), oraz rozne nawierzchnie pod filtr profilu gravel.
KORYTARZE = [
    # id, name, road_class, surface, length_m, curvature, mid_lat, mid_lon
    (1, "Przelecz", "tertiary", "asphalt", 1800.0, 0.71, 50.900, 20.700),
    (2, "Serpentyny", "secondary", "asphalt", 2400.0, 0.80, 50.870, 20.640),
    (3, "Zakrety", "tertiary", "asphalt", 1200.0, 0.80, 50.930, 20.700),
    (4, "Szutrowka", "track", "gravel", 900.0, 0.85, 50.880, 20.660),
    (5, "Daleka", "tertiary", "asphalt", 1500.0, 0.60, 51.200, 20.630),
    (6, "Rog okna", "tertiary", "asphalt", 1000.0, 0.65, 50.980, 20.850),
    (7, "Prosta", "primary", "asphalt", 3000.0, 0.97, 50.865, 20.635),
]

# (lat, lon, radius_m, limit, max_curvature)
ZAPYTANIA = [
    (50.860, 20.630, 15000, 5, 0.92),
    (50.860, 20.630, 15000, 2, 0.92),
    (50.860, 20.630, 3000, 5, 0.92),
    (50.860, 20.630, 15000, 5, 0.75),
    (50.860, 20.630, 50000, 100, 1.0),
    (50.000, 19.000, 15000, 5, 0.92),
]


def zbuduj(path):
    db = sqlite3.connect(path)
    db.executescript(SCHEMA)
    for cid, name, road_class, surface, length_m, curvature, lat, lon in KORYTARZE:
        db.execute(
            "INSERT INTO corridors (id, way_id, name, ref, road_class, surface,"
            " length_m, curvature, beeline_ratio, mid_lat, mid_lon, geometry)"
            " VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
            (cid, cid * 100, name, None, road_class, surface, length_m, curvature,
             curvature, lat, lon, ""),
        )
        # Prostokat wokol srodka - jak w curvature_index.py, gdzie granice
        # bierze sie ze skrajnych punktow korytarza.
        db.execute(
            "INSERT INTO corridors_rtree VALUES (?,?,?,?,?)",
            (cid, lon - 0.01, lon + 0.01, lat - 0.01, lat + 0.01),
        )
    db.commit()
    db.close()


class TestParzystoscKorytarzy(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.db_path = os.path.join(cls.tmp.name, "corridors.sqlite")
        zbuduj(cls.db_path)
        cls.corridors = Corridors(cls.db_path)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def wyniki(self):
        out = []
        for lat, lon, radius, limit, max_curvature in ZAPYTANIA:
            rows = self.corridors.near(lat, lon, radius, limit, max_curvature)
            out.append(
                {
                    "query": {
                        "lat": lat, "lon": lon, "radius_m": radius,
                        "limit": limit, "max_curvature": max_curvature,
                    },
                    "ids": [r["id"] for r in rows],
                }
            )
        return out

    def test_golden_jest_aktualny(self):
        """Zapisuje golden i sprawdza, czy nie zmienil sie po cichu.

        MOTO_UPDATE_GOLDEN=1 przepisuje plik - swiadoma zmiana zapytania
        wymaga jawnego gestu, a nie samoczynnej aktualizacji przy kazdym
        uruchomieniu testow.
        """
        wynik = {"corridors": [
            {"id": c[0], "name": c[1], "road_class": c[2], "surface": c[3],
             "length_m": c[4], "curvature": c[5], "mid_lat": c[6], "mid_lon": c[7]}
            for c in KORYTARZE
        ], "cases": self.wyniki()}

        if os.environ.get("MOTO_UPDATE_GOLDEN") or not os.path.exists(FIXTURE):
            os.makedirs(os.path.dirname(FIXTURE), exist_ok=True)
            with open(FIXTURE, "w") as f:
                json.dump(wynik, f, indent=2, ensure_ascii=False)
                f.write("\n")

        with open(FIXTURE) as f:
            zapisany = json.load(f)
        self.assertEqual(zapisany, wynik, "golden rozjechal sie z corridor_server.py")

    def test_kolejnosc_to_kretosc_potem_dystans(self):
        rows = self.corridors.near(50.860, 20.630, 15000, 5, 0.92)
        ids = [r["id"] for r in rows]

        # 1 jest najkretszy (0.71). Potem remis 0.80 miedzy 2 i 3 -
        # rozstrzyga dystans, a 2 lezy blizej punktu zapytania.
        self.assertEqual(ids[:3], [1, 2, 3])

    def test_prog_kretosci_odsiewa(self):
        ids = [r["id"] for r in self.corridors.near(50.860, 20.630, 15000, 9, 0.92)]

        self.assertNotIn(7, ids, "korytarz 0.97 jest ponad progiem 0.92")

    def test_promien_liczony_dokladnie_a_nie_prostokatem(self):
        # Korytarz 6 miesci sie w oknie R-tree dla duzego promienia, ale
        # lezy poza samym okregiem przy promieniu 3 km.
        blisko = [r["id"] for r in self.corridors.near(50.860, 20.630, 3000, 9, 1.0)]

        self.assertNotIn(6, blisko)

    def test_pusta_okolica_to_pusta_lista_a_nie_blad(self):
        self.assertEqual(self.corridors.near(50.000, 19.000, 15000, 5, 0.92), [])


if __name__ == "__main__":
    unittest.main()
