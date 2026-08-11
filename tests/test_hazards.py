"""Testy budowania warstwy ostrzeżeń.

Bez pyosmium i bez sieci: sprawdzamy parsowanie wykazu GITD oraz scalanie
źródeł, bo to tam siedzą decyzje, które widzi kierowca.
"""

import os
import sys
import unittest

sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts")
)

from hazards import (  # noqa: E402
    curvature,
    haversine,
    merge,
    parse_canard,
    sharp_curves,
    to_geojson,
)

HEADER = (
    "Rodzaj urządzenia;Gmina;Powiat;Województwo;Miejscowość;Ulica i numer posesji;"
    "Nr drogi;Km drogi;Hm drogi;Kategoria drogi;kod lokalizacji;Typ urządzenia;"
    "Numer seryjny;Długość odcinka kierunek P-T [m];Długość odcinka kierunek T-P[m];"
    "Szerokość geograficzna - początek;Długość geograficzna - początek;"
    "Szerokość geograficzna - koniec;Długość geograficzna - koniec"
)


def row(rodzaj, lat, lon, lat_end="", lon_end="", droga="74", miejscowosc="Kielce"):
    return ";".join(
        [
            rodzaj, "gmina", "powiat", "woj", miejscowosc, "", droga, "1", "2", "DK",
            "CAN.X.1", "MultaRadar CD", "CAM1", "2520", "", str(lat), str(lon),
            str(lat_end), str(lon_end),
        ]
    )


class TestCanard(unittest.TestCase):
    def test_punktowe_to_fotoradar(self):
        text = HEADER + "\n" + row("punktowe", 50.87, 20.63)
        [hazard] = parse_canard(text)
        self.assertEqual(hazard["kind"], "speed_camera")
        self.assertEqual(hazard["source"], "gitd")
        self.assertAlmostEqual(hazard["lat"], 50.87)
        self.assertEqual(hazard["name"], "74, Kielce")

    def test_odcinkowy_niesie_oba_konce_i_dlugosc(self):
        text = HEADER + "\n" + row(
            "odcinkowy pomiar prędkości", 52.1399889, 21.0316222, 52.1505889, 21.0632527
        )
        [hazard] = parse_canard(text)
        self.assertEqual(hazard["kind"], "section_control")
        self.assertIn("end_lat", hazard)
        # Odcinek w tunelu S2: ~2.5 km wg wykazu GITD.
        self.assertAlmostEqual(hazard["length_m"], 2500, delta=200)

    def test_czerwone_swiatlo(self):
        text = HEADER + "\n" + row("czerwone światło", 50.0, 20.0)
        [hazard] = parse_canard(text)
        self.assertEqual(hazard["kind"], "red_light")

    def test_wiersz_bez_wspolrzednych_wypada(self):
        text = HEADER + "\n" + row("punktowe", "", "")
        self.assertEqual(parse_canard(text), [])

    def test_przecinek_dziesietny(self):
        text = HEADER + "\n" + row("punktowe", "50,87", "20,63")
        [hazard] = parse_canard(text)
        self.assertAlmostEqual(hazard["lon"], 20.63)


class TestMerge(unittest.TestCase):
    def canard_camera(self, lat=50.0, lon=20.0):
        return {"kind": "speed_camera", "lat": lat, "lon": lon, "source": "gitd"}

    def osm_camera(self, lat=50.0, lon=20.0):
        return {"kind": "speed_camera", "lat": lat, "lon": lon, "source": "osm"}

    def test_duplikat_fotoradaru_wygrywa_rejestr(self):
        # 100 m obok - to samo urzadzenie zmapowane recznie w OSM.
        osm = [self.osm_camera(50.0009, 20.0)]
        out = merge(osm, [self.canard_camera()], radius_m=250)
        self.assertEqual(len(out), 1)
        self.assertEqual(out[0]["source"], "gitd")

    def test_fotoradar_poza_zasiegiem_rejestru_zostaje(self):
        osm = [self.osm_camera(51.0, 21.0)]
        out = merge(osm, [self.canard_camera()], radius_m=250)
        self.assertEqual(len(out), 2)

    def test_zagrozenia_nieobjete_rejestrem_nie_sa_deduplikowane(self):
        # Przejazd kolejowy 10 m od fotoradaru to nadal osobne ostrzezenie.
        osm = [{"kind": "level_crossing", "lat": 50.0001, "lon": 20.0, "source": "osm"}]
        out = merge(osm, [self.canard_camera()], radius_m=250)
        self.assertEqual(len(out), 2)

    def test_bez_rejestru_zostaje_samo_osm(self):
        out = merge([self.osm_camera()], [], radius_m=250)
        self.assertEqual(len(out), 1)
        self.assertEqual(out[0]["source"], "osm")


class TestGeoJson(unittest.TestCase):
    def test_wspolrzedne_w_kolejnosci_geojson(self):
        fc = to_geojson([{"kind": "speed_camera", "lat": 50.0, "lon": 20.0}], "x")
        [feature] = fc["features"]
        self.assertEqual(feature["geometry"]["coordinates"], [20.0, 50.0])
        self.assertEqual(feature["properties"]["kind"], "speed_camera")

    def test_atrybucja_jedzie_z_danymi(self):
        fc = to_geojson([], "© OpenStreetMap contributors, ODbL; GITD CANARD, CC0")
        self.assertIn("ODbL", fc["attribution"])
        self.assertIn("CC0", fc["attribution"])


def straight(lat, lon, count, step_deg=0.0005, east=True):
    """Prosta co ~35 m (na 50°N)."""
    if east:
        return [(lat, lon + i * step_deg) for i in range(count)]
    return [(lat + i * step_deg, lon) for i in range(count)]


class TestSharpCurves(unittest.TestCase):
    def test_prosta_nie_jest_zakretem(self):
        self.assertEqual(sharp_curves(straight(50.0, 20.0, 40)), [])

    def test_kat_prosty_po_dlugiej_prostej(self):
        # 40 punktow na wschod (~1.4 km), potem ostro na polnoc.
        run = straight(50.0, 20.0, 40)
        corner_lat, corner_lon = run[-1]
        turn = [(corner_lat + i * 0.0005, corner_lon) for i in range(1, 20)]
        hits = sharp_curves(run + turn)
        self.assertTrue(hits, "zakret 90 stopni po prostej musi sie zlapac")
        # Ostrzezenie ma stac PRZED zakretem, nie za nim.
        self.assertLessEqual(hits[0], 40)

    def test_serpentyna_nie_generuje_ostrzezen(self):
        # Zygzak co ~35 m: kreto wszedzie, wiec nigdzie nie ma "prostej,
        # po ktorej cos zaskakuje".
        pts = []
        for i in range(60):
            pts.append((50.0 + (i % 2) * 0.0004, 20.0 + i * 0.0005))
        self.assertEqual(sharp_curves(pts), [])

    def test_jeden_zakret_to_jedno_ostrzezenie(self):
        run = straight(50.0, 20.0, 60)
        corner_lat, corner_lon = run[-1]
        turn = [(corner_lat + i * 0.0005, corner_lon) for i in range(1, 30)]
        self.assertLessEqual(len(sharp_curves(run + turn)), 2)


class TestCurvature(unittest.TestCase):
    def test_prosta_ma_jeden(self):
        self.assertAlmostEqual(curvature(straight(50.0, 20.0, 10)), 1.0, places=3)

    def test_kat_prosty_ma_okolo_0_71(self):
        pts = [(50.0, 20.0), (50.0, 20.01), (50.0064, 20.01)]
        self.assertAlmostEqual(curvature(pts), 0.707, delta=0.02)


class TestHaversine(unittest.TestCase):
    def test_kilometr(self):
        self.assertAlmostEqual(haversine(50.0, 20.0, 50.009, 20.0), 1000, delta=5)


if __name__ == "__main__":
    unittest.main()
