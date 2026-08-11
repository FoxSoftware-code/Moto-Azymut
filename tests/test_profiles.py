"""Testy walidatora profili. Profil z bledem nie ma prawa dojechac na serwer."""

import json
import os
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

from validate_profiles import check_profile, encoded_values_from_config, identifiers  # noqa: E402

EVS = encoded_values_from_config(os.path.join(ROOT, "server", "graphhopper-config.yml"))


def write(tmp, data):
    path = os.path.join(tmp, "test_profile.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f)
    return path


class TestEncodedValues(unittest.TestCase):
    def test_config_daje_liste(self):
        self.assertIsNotNone(EVS)
        for ev in ("curvature", "surface", "road_class", "urban_density", "max_slope"):
            self.assertIn(ev, EVS)

    def test_enum_nie_jest_traktowany_jak_zmienna(self):
        self.assertEqual(identifiers("road_class == MOTORWAY"), {"road_class"})


class TestCheckProfile(unittest.TestCase):
    def check(self, data):
        errors = []
        with tempfile.TemporaryDirectory() as tmp:
            check_profile(write(tmp, data), EVS, errors)
        return errors

    def test_poprawny_profil_przechodzi(self):
        self.assertEqual(self.check({
            "_comment": "test",
            "distance_influence": 20,
            "priority": [{"if": "curvature < 0.9", "multiply_by": "0.5"}],
        }), [])

    def test_nieznane_encoded_value(self):
        errors = self.check({
            "_comment": "test",
            "distance_influence": 20,
            "priority": [{"if": "smoothness == GOOD", "multiply_by": "0.5"}],
        })
        self.assertTrue(any("smoothness" in e for e in errors))

    def test_brak_distance_influence(self):
        errors = self.check({"_comment": "test", "priority": []})
        self.assertTrue(any("distance_influence" in e for e in errors))

    def test_dwa_operatory_w_jednym_warunku(self):
        errors = self.check({
            "_comment": "test", "distance_influence": 10,
            "priority": [{"if": "true", "multiply_by": "1", "limit_to": "2"}],
        })
        self.assertTrue(any("multiply_by/limit_to" in e for e in errors))

    def test_else_na_pierwszej_pozycji(self):
        errors = self.check({
            "_comment": "test", "distance_influence": 10,
            "priority": [{"else": None, "multiply_by": "1"}],
        })
        self.assertTrue(any("else" in e for e in errors))


class TestRealneProfile(unittest.TestCase):
    def test_wszystkie_profile_w_repo_sa_poprawne(self):
        import glob
        errors = []
        paths = sorted(glob.glob(os.path.join(ROOT, "profiles", "*.json")))
        self.assertGreaterEqual(len(paths), 5)
        for p in paths:
            check_profile(p, EVS, errors)
        self.assertEqual(errors, [])


if __name__ == "__main__":
    unittest.main()
