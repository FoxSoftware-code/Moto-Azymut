"""Golden dla rastra wysokosci.

`elevation_index.py` pisze plik binarny, a `RasterElevationSource` w rdzenu
go czyta. To sa dwie implementacje jednego formatu w dwoch jezykach i nic
w kodzie nie kaze im sie zgadzac - a rozjazd nie objawilby sie bledem, tylko
przewyzszeniami wziętymi znikad.

Test generuje syntetyczny kafel SRTM o znanym ksztalcie, buduje z niego
raster i zapisuje do tests/fixtures/: sam plik .bin oraz oczekiwane odczyty
w formacie JSON. Ten sam komplet czyta test Darta
(packages/moto_core/test/elevation_test.dart).

Licencja: Apache-2.0.
"""

import json
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts"))

import elevation_index as ei  # noqa: E402

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")
BIN_FIXTURE = os.path.join(FIXTURES, "elevation_sample.bin")
JSON_FIXTURE = os.path.join(FIXTURES, "elevation_sample.json")

# Wycinek jednego stopnia. 0.1 stopnia to 41x41 probek przy kroku 9" -
# fixture wazy 3 kB, a pokrywa wszystkie przypadki brzegowe.
BBOX = {"min_lat": 50.10, "min_lon": 20.10, "max_lat": 50.20, "max_lon": 20.20}

SIDE = 1201  # SRTM3: 1200 odstepow na stopien, czyli post co 3 sekundy

# Dziura w danych: kwadrat postow zrodla ustawiony na NODATA. Odwzorowuje
# jezioro albo cien radarowy - `at()` ma tam zwrocic null, a nie zero.
# Wspolrzedne dobrane tak, zeby dziura lezala W SRODKU wycinka BBOX -
# poza nim test przechodzilby z powodu wyjscia poza raster, czyli o niczym.
HOLE = (1000, 1040, 150, 190)  # row0, row1, col0, col1 w kaflu zrodlowym


def teren(row, col):
    """Syntetyczny teren. Musi byc gladki (zeby interpolacja miala co
    liczyc) i niesymetryczny (zeby zamiana wierszy z kolumnami byla
    widoczna w wyniku)."""
    return (row * 2 + col) % 900


def zbuduj_kafel(path):
    """Kafel N50E020 w formacie .hgt: big-endian int16, wiersz 0 = polnoc."""
    values = []
    for row in range(SIDE):
        for col in range(SIDE):
            if HOLE[0] <= row <= HOLE[1] and HOLE[2] <= col <= HOLE[3]:
                values.append(ei.NODATA)
            else:
                values.append(teren(row, col))
    with open(path, "wb") as f:
        f.write(struct.pack(">%dh" % len(values), *values))


class Raster:
    """Odczyt rastra - referencja dla `RasterElevationSource` w Darcie.

    Celowo napisany drugi raz, zamiast wolac kod z `elevation_index`:
    golden ma pilnowac FORMATU, a nie tego, ze jedna funkcja zgadza sie
    sama ze soba.
    """

    def __init__(self, blob):
        (magic, version, min_lat, min_lon, max_lat, max_lon,
         self.width, self.height, self.nodata) = struct.unpack(
            "<8sB3xiiiiIIh2x", blob[:ei.HEADER_LEN])
        assert magic == ei.MAGIC and version == ei.VERSION
        self.min_lat, self.min_lon = min_lat / 1e7, min_lon / 1e7
        self.max_lat, self.max_lon = max_lat / 1e7, max_lon / 1e7
        self.samples = struct.unpack(
            ">%dh" % (self.width * self.height), blob[ei.HEADER_LEN:])
        self.step_lat = (self.max_lat - self.min_lat) / (self.height - 1)
        self.step_lon = (self.max_lon - self.min_lon) / (self.width - 1)

    def _raw(self, row, col):
        value = self.samples[row * self.width + col]
        return None if value == self.nodata else float(value)

    def at(self, lat, lon):
        if not (self.min_lat <= lat <= self.max_lat and self.min_lon <= lon <= self.max_lon):
            return None
        row = (self.max_lat - lat) / self.step_lat
        col = (lon - self.min_lon) / self.step_lon
        r0 = min(max(int(row // 1), 0), self.height - 1)
        c0 = min(max(int(col // 1), 0), self.width - 1)
        r1 = min(r0 + 1, self.height - 1)
        c1 = min(c0 + 1, self.width - 1)
        corners = [self._raw(r0, c0), self._raw(r0, c1),
                   self._raw(r1, c0), self._raw(r1, c1)]
        if any(v is None for v in corners):
            return None
        fr, fc = row - r0, col - c0
        top = corners[0] + (corners[1] - corners[0]) * fc
        bottom = corners[2] + (corners[3] - corners[2]) * fc
        return top + (bottom - top) * fr


# Punkty odczytu: post dokladnie na siatce, punkt miedzy postami, punkt
# w dziurze, punkt poza rastrem.
PUNKTY = [
    (50.15, 20.15),
    (50.1537, 20.1673),
    (50.10, 20.10),
    (50.20, 20.20),
    (50.50, 20.15),
    (50.15, 21.50),
]


class TestParzystoscRastraWysokosci(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        zbuduj_kafel(os.path.join(cls.tmp.name, "N50E020.hgt"))
        grid, meta = ei.build(BBOX, cls.tmp.name)
        cls.blob = ei.pack(grid, meta)
        cls.meta = meta
        cls.raster = Raster(cls.blob)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_siatka_przyciagnieta_do_kroku(self):
        # 0.1 stopnia / 9" = dokladnie 40 krokow, czyli 41 postow.
        self.assertEqual((self.meta["width"], self.meta["height"]), (41, 41))

    def test_probka_lezy_dokladnie_na_poscie_zrodla(self):
        # 9" to wielokrotnosc 3", wiec nie ma tu interpolacji: rog
        # polnocno-zachodni rastra to konkretny post kafla .hgt.
        posts = SIDE - 1  # odstepow na stopien
        row = round((51.0 - self.meta["max_lat"]) * posts)
        col = round((self.meta["min_lon"] - 20.0) * posts)
        self.assertEqual(self.raster.at(self.meta["max_lat"], self.meta["min_lon"]),
                         float(teren(row, col)))

    def test_dziura_w_danych_to_brak_odczytu(self):
        # Srodek dziury w wspolrzednych: post 320 kafla to 320/1200 stopnia
        # od jego polnocnej (lat) i zachodniej (lon) krawedzi.
        lat = 51.0 - 1020 / (SIDE - 1)
        lon = 20.0 + 170 / (SIDE - 1)
        self.assertTrue(BBOX["min_lat"] <= lat <= BBOX["max_lat"])
        self.assertTrue(BBOX["min_lon"] <= lon <= BBOX["max_lon"])
        self.assertIsNone(self.raster.at(lat, lon))

    def test_poza_rastrem_to_brak_odczytu(self):
        self.assertIsNone(self.raster.at(50.50, 20.15))

    def test_golden_jest_aktualny(self):
        """Zapisuje golden i sprawdza, czy nie zmienil sie po cichu.

        MOTO_UPDATE_GOLDEN=1 przepisuje pliki - zmiana formatu binarnego
        wymaga jawnego gestu.
        """
        oczekiwane = {
            "bbox": {
                "min_lat": self.meta["min_lat"], "min_lon": self.meta["min_lon"],
                "max_lat": self.meta["max_lat"], "max_lon": self.meta["max_lon"],
            },
            "width": self.meta["width"],
            "height": self.meta["height"],
            "samples": [
                {"lat": lat, "lon": lon,
                 "elevation_m": self.raster.at(lat, lon)}
                for lat, lon in PUNKTY
            ],
        }

        if os.environ.get("MOTO_UPDATE_GOLDEN") or not os.path.exists(JSON_FIXTURE):
            os.makedirs(FIXTURES, exist_ok=True)
            with open(BIN_FIXTURE, "wb") as f:
                f.write(self.blob)
            with open(JSON_FIXTURE, "w") as f:
                json.dump(oczekiwane, f, indent=2, ensure_ascii=False)
                f.write("\n")

        with open(JSON_FIXTURE) as f:
            zapisany = json.load(f)
        self.assertEqual(zapisany, oczekiwane, "golden rozjechal sie z elevation_index.py")

        with open(BIN_FIXTURE, "rb") as f:
            self.assertEqual(f.read(), self.blob, "plik .bin rozjechal sie z generatorem")


if __name__ == "__main__":
    unittest.main()
