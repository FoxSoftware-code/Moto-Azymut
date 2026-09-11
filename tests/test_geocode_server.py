"""Testy geokodera instancji.

Sprawdzaja to, na czym stoi wyszukiwarka w plannerze: ze „checiny" bez
ogonkow znajduje Chęciny, ze miasto wygrywa z przystankiem o tej samej
nazwie, ze bliskie wyniki sa wyzej niz dalekie, ze jedna ulica to jeden
wynik, i ze odpowiedz ma ksztalt, ktory umie przeczytac `PhotonGeocoder`
z rdzenia (bo dla aplikacji to ma byc ten sam endpoint).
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

from geocode_server import Places, fold, make_handler, tokens  # noqa: E402

SCHEMA = """
CREATE TABLE place (
  id       INTEGER PRIMARY KEY,
  name     TEXT NOT NULL,
  kind     TEXT NOT NULL,
  osm_type TEXT NOT NULL,
  osm_id   INTEGER NOT NULL,
  osm_key  TEXT,
  osm_value TEXT,
  lat      REAL NOT NULL,
  lon      REAL NOT NULL,
  rank     INTEGER NOT NULL,
  city     TEXT,
  population INTEGER
);
CREATE VIRTUAL TABLE place_fts USING fts5(
  name, city, content='place', content_rowid='id',
  tokenize="unicode61 remove_diacritics 2");
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
"""

# Kielce i okolica. Kolumny: id, nazwa, rodzaj, typ, osm_id, klucz, wartosc,
# lat, lon, ranga, miejscowosc, populacja.
ROWS = [
    (1, "Kielce", "place", "n", 1, "place", "city", 50.87, 20.63, 0, None, 194000),
    (2, "Chęciny", "place", "n", 2, "place", "town", 50.80, 20.46, 1, None, 4400),
    (3, "Kielce Herbskie", "poi", "n", 3, "railway", "station", 50.88, 20.60, 6, "Kielce", None),
    # Ta sama ulica pocieta przez OSM na odcinki w dwoch komorkach indeksu.
    (4, "Henryka Sienkiewicza", "street", "w", 4, "highway", "pedestrian", 50.869, 20.633, 8, "Kielce", None),
    (5, "Henryka Sienkiewicza", "street", "w", 5, "highway", "pedestrian", 50.872, 20.622, 8, "Kielce", None),
    # Ta sama nazwa, dwie wsie: bliska ma byc wyzej, gdy znamy pozycje.
    (6, "Nowa Wieś", "place", "n", 6, "place", "village", 50.90, 20.70, 2, None, None),
    (7, "Nowa Wieś", "place", "n", 7, "place", "village", 51.60, 21.90, 2, None, None),
    # Ten sam obiekt dwa razy: OSM zna Święty Krzyż i jako osade, i jako droge.
    (8, "Święty Krzyż", "place", "n", 8, "place", "isolated_dwelling", 50.8594, 21.0517, 5, None, None),
    (9, "Święty Krzyż", "street", "w", 9, "highway", "living_street", 50.8595, 21.0515, 8, None, None),
    # Adresy z `geocode_index.py --addresses`: nazwa jest pelna, bo to po
    # niej liczy sie ranking.
    (10, "Henryka Sienkiewicza 12", "address", "n", 10, "addr:housenumber", "12", 50.8701, 20.6301, 9, "Kielce", None),
    (11, "Henryka Sienkiewicza 40", "address", "n", 11, "addr:housenumber", "40", 50.8705, 20.6320, 9, "Kielce", None),
]


def build_db(path, state="świętokrzyskie", country="Polska"):
    db = sqlite3.connect(path)
    db.executescript(SCHEMA)
    db.executemany("INSERT INTO place VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", ROWS)
    db.execute(
        "INSERT INTO place_fts(rowid, name, city) SELECT id, name, coalesce(city, '') FROM place"
    )
    db.executemany(
        "INSERT INTO meta VALUES (?, ?)",
        [("state", state), ("country", country), ("count", str(len(ROWS)))],
    )
    db.commit()
    db.close()


class TestNormalizacja(unittest.TestCase):
    def test_ogonki_znikaja(self):
        self.assertEqual(fold("Chęciny"), "checiny")

    def test_tokeny_bez_interpunkcji(self):
        self.assertEqual(tokens("Kielce, Sienkiewicza!"), ["kielce", "sienkiewicza"])

    def test_puste_zapytanie_nie_daje_tokenow(self):
        self.assertEqual(tokens("   ,, "), [])


class TestSzukanie(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.dir.name, "geocode.sqlite")
        build_db(self.path)
        self.places = Places(self.path)

    def tearDown(self):
        self.dir.cleanup()

    def names(self, *args, **kwargs):
        return [r["name"] for r in self.places.search(*args, **kwargs)]

    def test_bez_ogonkow_znajduje_z_ogonkami(self):
        # Nikt nie pisze „Chęciny" z ogonkami na klawiaturze w rekawicy.
        self.assertEqual(self.names("checiny")[0], "Chęciny")

    def test_prefiks_dziala_w_trakcie_pisania(self):
        self.assertIn("Chęciny", self.names("chec"))

    def test_miasto_przed_obiektem_o_tej_samej_nazwie(self):
        # „Kielce" to miasto, a nie stacja Kielce Herbskie.
        self.assertEqual(self.names("kielce")[0], "Kielce")

    def test_blizej_wyzej_gdy_znamy_pozycje(self):
        # „Nowa Wies" bez kontekstu jest w Polsce bezuzyteczna.
        wyniki = self.places.search("Nowa Wieś", near=(50.90, 20.70), limit=5)
        self.assertEqual(wyniki[0]["osm_id"], 6)
        wyniki = self.places.search("Nowa Wieś", near=(51.60, 21.90), limit=5)
        self.assertEqual(wyniki[0]["osm_id"], 7)

    def test_jedna_ulica_to_jeden_wynik(self):
        wyniki = self.places.search("Sienkiewicza", limit=10)
        ulice = [r for r in wyniki if r["kind"] == "street"]
        self.assertEqual(len(ulice), 1)

    def test_ten_sam_punkt_pod_dwoma_rodzajami_to_jeden_wynik(self):
        # „Święty Krzyż" jest w OSM i osada, i droga - w liscie ma byc raz.
        wyniki = self.places.search("swiety krzyz", limit=10)
        self.assertEqual(len(wyniki), 1)
        self.assertEqual(wyniki[0]["kind"], "place")

    def test_dwie_rozne_wsie_o_tej_samej_nazwie_zostaja(self):
        # Deduplikacja nie ma prawa skleic dwoch „Nowych Wsi" oddalonych
        # o 100 km - to sa rozne miejsca, nie powtorzenie.
        wyniki = self.places.search("Nowa Wieś", limit=10)
        self.assertEqual(len(wyniki), 2)

    def test_nazwa_plus_miejscowosc(self):
        self.assertIn("Henryka Sienkiewicza", self.names("sienkiewicza kielce"))

    def test_puste_zapytanie_to_pusty_wynik(self):
        self.assertEqual(self.places.search("   "), [])

    def test_smiec_nie_wywala_fts(self):
        # Cudzyslowy i operatory FTS5 wpisane w pole wyszukiwania nie moga
        # konczyc sie wyjatkiem w srodku planowania.
        self.assertEqual(self.places.search('" OR *'), [])

    def test_limit_obcina_wynik(self):
        self.assertEqual(len(self.places.search("kielce", limit=1)), 1)

    def test_adres_z_numerem_znajduje_konkretny_dom(self):
        wyniki = self.names("sienkiewicza 12 kielce")
        self.assertEqual(wyniki[0], "Henryka Sienkiewicza 12")
        # Numer musi rozrozniac domy przy tej samej ulicy - inaczej
        # indeksowanie adresow nie wnosi nic poza ciezarem.
        self.assertNotIn("Henryka Sienkiewicza 40", wyniki)

    def test_sama_ulica_bije_pierwszy_dom_przy_niej(self):
        # Kto wpisuje nazwe ulicy, chce ulicy. Stad ranga adresu (9)
        # ponizej ulicy (8).
        self.assertEqual(self.names("sienkiewicza")[0], "Henryka Sienkiewicza")

    def test_literowka_i_tak_znajduje(self):
        # „kielcy" zamiast „Kielce". Bez tego jedna zla litera w rekawicy
        # daje pusta liste i wyglada jak brak danych.
        self.assertIn("Kielce", self.names("kielcy"))

    def test_literowka_nie_wypycha_trafienia_dokladnego(self):
        # Zapytanie ratunkowe odpala sie WYLACZNIE przy pustym wyniku,
        # wiec dokladne „chec" nie ma prawa zobaczyc niczego z fuzzy.
        wyniki = self.names("chec")
        self.assertEqual(wyniki[0], "Chęciny")

    def test_zapytanie_bez_podobienstwa_dalej_nic_nie_zwraca(self):
        # Prog podobienstwa musi cos odcinac - inaczej kazdy trzyliterowy
        # prefiks wyciagalby pol bazy jako „propozycje".
        self.assertEqual(self.places.search("kielbasianka"), [])


class TestHttp(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.TemporaryDirectory()
        path = os.path.join(cls.dir.name, "geocode.sqlite")
        build_db(path)
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(Places(path)))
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

    def test_ksztalt_odpowiedzi_jak_w_photonie(self):
        # `PhotonGeocoder` w rdzeniu czyta features[].geometry.coordinates
        # i properties.name — instancja ma podac dokladnie to.
        status, body = self.get("/geocode?q=kielce")
        self.assertEqual(status, 200)
        self.assertEqual(body["type"], "FeatureCollection")
        first = body["features"][0]
        self.assertEqual(first["geometry"]["type"], "Point")
        self.assertEqual(first["geometry"]["coordinates"], [20.63, 50.87])
        self.assertEqual(first["properties"]["name"], "Kielce")
        self.assertEqual(first["properties"]["state"], "świętokrzyskie")

    def test_ulica_wraca_jako_street_a_nie_name(self):
        # Klient sklada etykiete z `street` + `housenumber`; nazwa drogi
        # w `name` udawalaby nazwany obiekt.
        _, body = self.get("/geocode?q=sienkiewicza")
        ulica = [f for f in body["features"] if f["properties"]["type"] == "street"][0]
        self.assertIsNone(ulica["properties"]["name"])
        self.assertEqual(ulica["properties"]["street"], "Henryka Sienkiewicza")

    def test_atrybucja_jedzie_z_kazda_odpowiedzia(self):
        _, body = self.get("/geocode?q=kielce")
        self.assertIn("OpenStreetMap", body["attribution"])

    def test_puste_q_to_200_z_pusta_lista(self):
        # Pole wyszukiwania jest puste, zanim ktos zacznie pisac.
        status, body = self.get("/geocode?q=")
        self.assertEqual(status, 200)
        self.assertEqual(body["features"], [])

    def test_smiec_zamiast_liczby_to_400_a_nie_500(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/geocode?q=kielce&lat=tak&lon=nie")
        self.assertEqual(e.exception.code, 400)

    def test_limit_ponad_sufit_to_400(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/geocode?q=kielce&limit=999")
        self.assertEqual(e.exception.code, 400)

    def test_health_mowi_ile_jest_danych(self):
        status, body = self.get("/health")
        self.assertEqual(status, 200)
        self.assertEqual(body["places"], len(ROWS))

    def test_nieznana_sciezka_to_404(self):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.get("/cokolwiek")
        self.assertEqual(e.exception.code, 404)


if __name__ == "__main__":
    unittest.main()
