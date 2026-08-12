#!/usr/bin/env python3
"""Walidator profili offline. Bez zaleznosci - chodzi w CI i przed commitem.

profiles/offline/*.json opisuja, jak kazdy profil z profiles/ ma sie
zachowac na silniku dzialajacym NA TELEFONIE. To nie jest tlumaczenie,
tylko przyblizenie: Valhalla nie ma encoded value `curvature` ani jezyka
kosztow, wiec kretosc bierze sie z bazy korytarzy wstrzykiwanej jako punkty
posrednie (ARCHITECTURE.md -> "Routing offline").

Lapie bledy, ktore inaczej wyszlyby dopiero na trasie bez zasiegu:

1. profil bez pary - dodany profiles/curvy_gorski.json bez odpowiednika
   offline znaczy, ze uzytkownik wybiera profil, ktorego telefon nie umie
   policzyc, i dowiaduje sie o tym w Bieszczadach;
2. pokretlo poza zakresem <0,1> - Valhalla przyjmie i po cichu przytnie,
   wiec kalibracja klamalaby o tym, co robi;
3. `degraded_to` wskazujacy na profil, ktorego nie ma, albo na siebie;
4. pusty opis roznicy - to jedyne zdanie, ktore uzytkownik zobaczy o tym,
   czym trasa z telefonu rozni sie od tej z instancji.

Uzycie:  python3 scripts/validate_offline_profiles.py [profiles/offline/*.json]
Licencja: Apache-2.0.
"""

import glob
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ONLINE_DIR = os.path.join(ROOT, "profiles")
OFFLINE_DIR = os.path.join(ONLINE_DIR, "offline")

TOP_LEVEL = {
    "_comment", "engine", "costing", "costing_options", "corridors",
    "difference", "degraded_to",
}
REQUIRED = {"engine", "costing", "costing_options", "corridors", "difference"}

# Zamkniety zbior pokretel costingu `motorcycle`. Valhalla nie ma jezyka
# wyrazen - czego tu nie ma, tego nie da sie wyrazic, i literowka w nazwie
# przechodzi po cichu (nieznana opcja jest po prostu ignorowana).
UNIT_KNOBS = {
    "use_highways", "use_trails", "use_tolls", "avoid_bad_surfaces",
    "use_living_streets",
}
CORRIDOR_KEYS = {
    "enabled", "spacing_m", "radius_m", "max_curvature", "max_via", "surfaces",
}
CORRIDOR_REQUIRED = {"enabled", "spacing_m", "radius_m", "max_curvature", "max_via"}

# Sufity z corridor_server.py. Profil proszacy o wiecej dostalby po cichu
# mniej - to samo zapytanie dzialaloby inaczej lokalnie i przez instancje.
MAX_RADIUS_M = 50000
MAX_VIA = 20


def sprawdz(path, znane_profile):
    """Zwraca liste bledow w jednym pliku."""
    bledy = []

    def blad(msg):
        bledy.append("%s: %s" % (os.path.basename(path), msg))

    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        return ["%s: nie da sie wczytac (%s)" % (os.path.basename(path), e)]

    if not isinstance(data, dict):
        return ["%s: oczekiwano obiektu JSON" % os.path.basename(path)]

    for key in sorted(set(data) - TOP_LEVEL):
        blad("nieznany klucz najwyzszego poziomu %r" % key)
    for key in sorted(REQUIRED - set(data)):
        blad("brak wymaganego klucza %r" % key)

    if data.get("engine") not in (None, "valhalla"):
        blad("engine %r - obslugujemy tylko 'valhalla'" % data["engine"])
    if data.get("costing") not in (None, "motorcycle"):
        blad("costing %r - obslugujemy tylko 'motorcycle'" % data["costing"])

    opts = data.get("costing_options")
    if opts is not None:
        if not isinstance(opts, dict):
            blad("costing_options musi byc obiektem")
        else:
            for key, value in sorted(opts.items()):
                if key in UNIT_KNOBS:
                    if not isinstance(value, (int, float)) or not 0 <= value <= 1:
                        blad("%s = %r, oczekiwano liczby z <0, 1>" % (key, value))
                elif key == "top_speed":
                    if not isinstance(value, (int, float)) or not 10 <= value <= 252:
                        blad("top_speed = %r, oczekiwano km/h z <10, 252>" % value)
                else:
                    blad("nieznane pokretlo %r (Valhalla zignoruje je po cichu)" % key)

    korytarze = data.get("corridors")
    if korytarze is not None:
        if not isinstance(korytarze, dict):
            blad("corridors musi byc obiektem")
        else:
            for key in sorted(set(korytarze) - CORRIDOR_KEYS):
                blad("nieznany klucz w corridors: %r" % key)
            for key in sorted(CORRIDOR_REQUIRED - set(korytarze)):
                blad("brak corridors.%s" % key)

            if not isinstance(korytarze.get("enabled", False), bool):
                blad("corridors.enabled musi byc true albo false")

            radius = korytarze.get("radius_m")
            if isinstance(radius, (int, float)) and not 0 <= radius <= MAX_RADIUS_M:
                blad("corridors.radius_m = %r, sufit to %d (corridor_server.py)"
                     % (radius, MAX_RADIUS_M))

            max_via = korytarze.get("max_via")
            if isinstance(max_via, int) and not 0 <= max_via <= MAX_VIA:
                blad("corridors.max_via = %r, oczekiwano <0, %d>" % (max_via, MAX_VIA))

            curvature = korytarze.get("max_curvature")
            if isinstance(curvature, (int, float)) and not 0.01 <= curvature <= 1:
                blad("corridors.max_curvature = %r, oczekiwano <0.01, 1>" % curvature)

            surfaces = korytarze.get("surfaces")
            if surfaces is not None and (
                not isinstance(surfaces, list)
                or not all(isinstance(s, str) for s in surfaces)
            ):
                blad("corridors.surfaces musi byc lista napisow albo null")

            # Wlaczone korytarze bez rozstawu to cicha atrapa: profil deklaruje
            # kretosc, a shaper nie wstrzyknie ani jednego punktu.
            if korytarze.get("enabled"):
                for key in ("spacing_m", "radius_m"):
                    value = korytarze.get(key)
                    if isinstance(value, (int, float)) and value <= 0:
                        blad("corridors.enabled=true, ale %s = %r" % (key, value))
                if isinstance(max_via, int) and max_via <= 0:
                    blad("corridors.enabled=true, ale max_via = %r" % max_via)

    opis = data.get("difference")
    if opis is not None and (not isinstance(opis, str) or len(opis.strip()) < 10):
        blad("difference musi byc zdaniem - to jedyne, co uzytkownik "
             "przeczyta o roznicy wobec instancji")

    schodzi = data.get("degraded_to")
    if schodzi is not None:
        wlasne = os.path.splitext(os.path.basename(path))[0]
        if schodzi == wlasne:
            blad("degraded_to wskazuje sam na siebie")
        elif schodzi not in znane_profile:
            blad("degraded_to = %r, nie ma takiego profilu" % schodzi)

    return bledy


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    pliki = argv or sorted(glob.glob(os.path.join(OFFLINE_DIR, "*.json")))
    if not pliki:
        sys.exit("nie znalazlem zadnego profilu offline w %s" % OFFLINE_DIR)

    online = {
        os.path.splitext(os.path.basename(p))[0]
        for p in glob.glob(os.path.join(ONLINE_DIR, "*.json"))
    }
    offline = {os.path.splitext(os.path.basename(p))[0] for p in pliki}

    bledy = []
    # Kazdy profil musi miec pare w obie strony. Bez tego uzytkownik wybiera
    # profil, ktorego telefon nie umie policzyc - i dowiaduje sie o tym
    # dopiero po zjechaniu z zasiegu.
    for brakuje in sorted(online - offline):
        bledy.append("profiles/%s.json nie ma odpowiednika w profiles/offline/"
                     % brakuje)
    for zbedny in sorted(offline - online):
        bledy.append("profiles/offline/%s.json nie ma odpowiednika w profiles/"
                     % zbedny)

    for path in pliki:
        bledy.extend(sprawdz(path, online))

    if bledy:
        for b in bledy:
            print("BLAD: %s" % b, file=sys.stderr)
        sys.exit("Profile offline maja %d blad(ow)." % len(bledy))

    print("OK: %d profil(i) offline, kazdy z para w profiles/." % len(pliki))


if __name__ == "__main__":
    main()
