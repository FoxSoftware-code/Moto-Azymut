"""Testy katalogu regionów offline.

Sedno: zakres regionu ma pochodzić z nagłówka pobieranego pliku, a nie
z listy wpisanej w kod. Jeśli te dwie rzeczy się rozjadą, aplikacja
powie „trasa mieści się w pobranym regionie" o trasie, której tam nie ma.
"""

import json
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts"))

from regions_index import NotPmTiles, build, label, read_header  # noqa: E402


def pmtiles(path, bounds=(19.69901, 50.17974, 21.8758, 51.34824), version=3,
            min_zoom=0, max_zoom=14, payload=b"x" * 100):
    """Minimalny plik PMTiles: sam naglowek v3 (127 B) plus troche tresci,
    zeby size_bytes nie byl zerem."""
    head = bytearray(127)
    head[0:7] = b"PMTiles"
    head[7] = version
    head[100] = min_zoom
    head[101] = max_zoom
    head[102:118] = struct.pack("<iiii", *[round(v * 1e7) for v in bounds])
    with open(path, "wb") as f:
        f.write(bytes(head))
        f.write(payload)


class TestNaglowek(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()

    def tearDown(self):
        self.dir.cleanup()

    def path(self, name):
        return os.path.join(self.dir.name, name)

    def test_czyta_zakres_z_naglowka(self):
        p = self.path("swietokrzyskie.pmtiles")
        pmtiles(p)
        bounds, min_zoom, max_zoom = read_header(p)
        self.assertAlmostEqual(bounds["min_lat"], 50.17974, places=5)
        self.assertAlmostEqual(bounds["max_lon"], 21.8758, places=5)
        self.assertEqual((min_zoom, max_zoom), (0, 14))

    def test_odrzuca_plik_bez_magii(self):
        p = self.path("smiec.pmtiles")
        with open(p, "wb") as f:
            f.write(b"to nie sa kafle" * 20)
        with self.assertRaises(NotPmTiles):
            read_header(p)

    def test_odrzuca_starsza_wersje_formatu(self):
        p = self.path("stare.pmtiles")
        pmtiles(p, version=2)
        with self.assertRaises(NotPmTiles):
            read_header(p)

    def test_odrzuca_pusty_zakres(self):
        # Zdegenerowany bbox znaczy, ze plik jest uszkodzony albo pusty.
        # Wpuszczenie go do katalogu dawaloby region "pokrywajacy nic".
        p = self.path("pusty.pmtiles")
        pmtiles(p, bounds=(0, 0, 0, 0))
        with self.assertRaises(NotPmTiles):
            read_header(p)

    def test_za_krotki_plik(self):
        p = self.path("uciety.pmtiles")
        with open(p, "wb") as f:
            f.write(b"PMTiles")
        with self.assertRaises(NotPmTiles):
            read_header(p)


class TestKatalog(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.tiles = self.dir.name

    def tearDown(self):
        self.dir.cleanup()

    def test_region_z_kaflami_i_kretoscia(self):
        pmtiles(os.path.join(self.tiles, "swietokrzyskie.pmtiles"))
        pmtiles(os.path.join(self.tiles, "curvy.pmtiles"), payload=b"y" * 50)

        index = build(self.tiles, data_built="2026-08-11")
        region = index["regions"][0]

        self.assertEqual(region["id"], "swietokrzyskie")
        self.assertEqual([f["kind"] for f in region["files"]], ["tiles", "curvy"])
        self.assertEqual(region["total_bytes"], sum(f["size_bytes"] for f in region["files"]))
        self.assertEqual(region["data_built"], "2026-08-11")

    def test_kretosc_nie_jest_osobnym_regionem(self):
        # curvy.pmtiles to drugi plik tego samego regionu. Gdyby wpadl na
        # liste, uzytkownik pobieralby "region Curvy" bez mapy.
        pmtiles(os.path.join(self.tiles, "curvy.pmtiles"))
        self.assertEqual(build(self.tiles)["regions"], [])

    def test_kilka_regionow_po_kolei(self):
        pmtiles(os.path.join(self.tiles, "malopolskie.pmtiles"))
        pmtiles(os.path.join(self.tiles, "slaskie.pmtiles"))
        ids = [r["id"] for r in build(self.tiles)["regions"]]
        self.assertEqual(ids, ["malopolskie", "slaskie"])

    def test_uszkodzony_plik_nie_wywraca_calego_katalogu(self):
        pmtiles(os.path.join(self.tiles, "dobry.pmtiles"))
        with open(os.path.join(self.tiles, "zly.pmtiles"), "wb") as f:
            f.write(b"nope" * 40)
        ids = [r["id"] for r in build(self.tiles)["regions"]]
        self.assertEqual(ids, ["dobry"])

    def test_url_zgadza_sie_z_tym_co_serwuje_caddy(self):
        pmtiles(os.path.join(self.tiles, "poland.pmtiles"))
        region = build(self.tiles)["regions"][0]
        self.assertEqual(region["files"][0]["url"], "/tiles/poland.pmtiles")

    def test_wlasna_nazwa_regionu(self):
        pmtiles(os.path.join(self.tiles, "swietokrzyskie.pmtiles"))
        index = build(self.tiles, labels={"swietokrzyskie": "Świętokrzyskie"})
        self.assertEqual(index["regions"][0]["name"], "Świętokrzyskie")

    def test_katalog_jest_serializowalny_do_json(self):
        pmtiles(os.path.join(self.tiles, "poland.pmtiles"))
        json.dumps(build(self.tiles))


class TestEtykieta(unittest.TestCase):
    def test_slug_na_czytelna_nazwe(self):
        self.assertEqual(label("europe_poland"), "Europe poland")
        self.assertEqual(label("swietokrzyskie"), "Swietokrzyskie")

    def test_pusty_slug_nie_wywraca(self):
        self.assertEqual(label(""), "")


if __name__ == "__main__":
    unittest.main()


class TestPlikiOffline(unittest.TestCase):
    """Kafle routingu i mobilna baza korytarzy jako osobne rodzaje plikow."""

    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.tiles = os.path.join(self.dir.name, "tiles")
        self.offline = os.path.join(self.dir.name, "offline")
        os.makedirs(self.tiles)
        os.makedirs(self.offline)
        pmtiles(os.path.join(self.tiles, "swietokrzyskie.pmtiles"))

    def tearDown(self):
        self.dir.cleanup()

    def _write(self, name, size=64):
        with open(os.path.join(self.offline, name), "wb") as f:
            f.write(b"x" * size)

    def test_graf_i_korytarze_doklada_sie_do_regionu(self):
        self._write("valhalla_swietokrzyskie.tar", 512)
        self._write("curvy_corridors_swietokrzyskie_mobile.sqlite", 128)

        region = build(self.tiles, offline_dir=self.offline)["regions"][0]

        self.assertEqual(
            [f["kind"] for f in region["files"]], ["tiles", "graph", "corridors"]
        )
        graph = [f for f in region["files"] if f["kind"] == "graph"][0]
        self.assertEqual(graph["url"], "/offline/valhalla_swietokrzyskie.tar")
        self.assertEqual(graph["size_bytes"], 512)
        self.assertEqual(
            region["total_bytes"], sum(f["size_bytes"] for f in region["files"])
        )

    def test_bez_katalogu_offline_katalog_wyglada_jak_wczesniej(self):
        region = build(self.tiles)["regions"][0]

        self.assertEqual([f["kind"] for f in region["files"]], ["tiles"])

    def test_brak_pliku_znaczy_brak_zdolnosci_a_nie_blad(self):
        # Instancja moze miec kafle routingu tylko dla czesci regionow.
        self._write("valhalla_swietokrzyskie.tar", 512)

        region = build(self.tiles, offline_dir=self.offline)["regions"][0]

        kinds = [f["kind"] for f in region["files"]]
        self.assertIn("graph", kinds)
        self.assertNotIn("corridors", kinds)

    def test_plik_offline_cudzego_regionu_nie_wchodzi(self):
        self._write("valhalla_malopolskie.tar", 512)

        region = build(self.tiles, offline_dir=self.offline)["regions"][0]

        self.assertEqual([f["kind"] for f in region["files"]], ["tiles"])

    def test_region_bez_mapy_nie_trafia_do_katalogu(self):
        # Zakres bierze sie z naglowka PMTiles. Kafle routingu bez mapy nie
        # daja bboxa, a zmyslony kazalby aplikacji klamac o pokryciu trasy.
        self._write("valhalla_malopolskie.tar", 512)

        ids = [r["id"] for r in build(self.tiles, offline_dir=self.offline)["regions"]]

        self.assertEqual(ids, ["swietokrzyskie"])

    def test_wlasny_prefiks_url(self):
        self._write("valhalla_swietokrzyskie.tar", 512)

        region = build(
            self.tiles, offline_dir=self.offline, offline_url_prefix="/routing"
        )["regions"][0]

        graph = [f for f in region["files"] if f["kind"] == "graph"][0]
        self.assertEqual(graph["url"], "/routing/valhalla_swietokrzyskie.tar")
