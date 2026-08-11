#!/usr/bin/env python3
"""Walidator profili tras. Bez zaleznosci - chodzi w CI i przed commitem.

Lapie trzy bledy, ktore inaczej wychodza dopiero na produkcji:

1. literowka w strukturze custom modelu (GraphHopper odrzuca cale zadanie);
2. uzycie encoded value, ktorego serwer nie importuje - klasyczne
   "Cannot find encoded value". Lista dozwolonych wartosci czytana jest
   z server/graphhopper-config.yml, wiec profile i serwer nie moga sie
   rozjechac po cichu;
3. porownanie encoded value typu enum z liczba - "Cannot compare types
   ... and double". Punkt 2 tego nie lapie, bo nazwa EV jest poprawna;
   blad siedzi w typie. Tak wlasnie `urban_density > 0.5` przeszlo przez
   CI i wywalalo trzy profile na zywym serwerze.

Uzycie:  python3 scripts/validate_profiles.py [profiles/*.json]
Licencja: Apache-2.0.
"""

import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, "server", "graphhopper-config.yml")

TOP_LEVEL = {"_comment", "distance_influence", "priority", "speed", "areas"}
COND_KEYS = {"if", "else_if", "else"}
OP_KEYS = {"multiply_by", "limit_to"}

# Wbudowane w GraphHoppera, nie wymagaja wpisu w graph.encoded_values.
BUILTIN = {
    "true", "false", "edge_distance", "in_area", "backward_", "average_slope",
    "max_slope", "curvature", "urban_density", "distance", "toll",
}
KEYWORD = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")

# Encoded values typu enum. Zrodlo: GET /info z GraphHoppera 12 - tej samej
# wersji, ktora stoi w server/docker-compose.yml. Enum wolno porownywac
# WYLACZNIE przez == i != z wartoscia z listy; kazdy operator liczbowy
# konczy sie bledem 400 przy pierwszym zapytaniu.
#
# `country` tez jest enumem (kody ISO3), ale 200 wartosci nie powielamy -
# None znaczy: pilnuj typu, nie sprawdzaj listy wartosci.
ENUM_VALUES = {
    "road_class": {
        "OTHER", "MOTORWAY", "TRUNK", "PRIMARY", "SECONDARY", "TERTIARY",
        "RESIDENTIAL", "UNCLASSIFIED", "SERVICE", "ROAD", "TRACK", "BRIDLEWAY",
        "STEPS", "CYCLEWAY", "PATH", "LIVING_STREET", "FOOTWAY", "PEDESTRIAN",
        "PLATFORM", "CORRIDOR", "CONSTRUCTION", "BUSWAY",
    },
    "road_environment": {"OTHER", "ROAD", "FERRY", "TUNNEL", "BRIDGE", "FORD"},
    "road_access": {
        "YES", "DESTINATION", "CUSTOMERS", "DELIVERY", "PRIVATE", "MILITARY",
        "AGRICULTURAL", "FORESTRY", "NO",
    },
    "surface": {
        "MISSING", "PAVED", "ASPHALT", "CONCRETE", "PAVING_STONES", "COBBLESTONE",
        "UNPAVED", "COMPACTED", "FINE_GRAVEL", "GRAVEL", "GROUND", "DIRT",
        "GRASS", "SAND", "WOOD", "OTHER",
    },
    "track_type": {"MISSING", "GRADE1", "GRADE2", "GRADE3", "GRADE4", "GRADE5"},
    "toll": {"MISSING", "NO", "HGV", "ALL"},
    "urban_density": {"RURAL", "RESIDENTIAL", "CITY"},
    "country": None,
}

NUMBER = r"-?\d+(?:\.\d+)?"
# enum <op> liczba  oraz  liczba <op> enum - obie strony, bo GH odrzuca obie.
ENUM_VS_NUMBER = [
    re.compile(r"\b([a-z_][a-z0-9_]*)\s*(<=|>=|==|!=|<|>)\s*(%s)\b" % NUMBER),
    re.compile(r"\b(%s)\s*(<=|>=|==|!=|<|>)\s*([a-z_][a-z0-9_]*)\b" % NUMBER),
]
# enum porownany przez < > <= >= z wartoscia enum - enum nie ma porzadku.
ENUM_ORDERED = re.compile(r"\b([a-z_][a-z0-9_]*)\s*(<=|>=|<|>)\s*([A-Z][A-Z0-9_]*)\b")
ENUM_LITERAL = re.compile(r"\b([a-z_][a-z0-9_]*)\s*(==|!=)\s*([A-Z][A-Z0-9_]*)\b")


def encoded_values_from_config(path):
    """Wyciaga liste EV z graph.encoded_values (blok yaml, moze byc wieloliniowy)."""
    if not os.path.exists(path):
        return None
    text = open(path, encoding="utf-8").read()
    m = re.search(r"graph\.encoded_values:\s*(\|[-+]?\s*)?\n((?:\s{2,}\S.*\n)+)", text)
    if not m:
        m2 = re.search(r"graph\.encoded_values:\s*(.+)", text)
        if not m2:
            return None
        raw = m2.group(1)
    else:
        raw = m.group(2)
    raw = re.sub(r"#.*", "", raw)
    return {v.strip() for v in raw.replace("\n", " ").split(",") if v.strip()}


def identifiers(expr):
    """Nazwy zmiennych z wyrazenia. Wartosci enum sa WIELKIMI literami (MOTORWAY)
    i nie sa encoded value - odsiewamy je po wielkosci liter."""
    out = set()
    for tok in KEYWORD.findall(expr):
        if tok.isupper():
            continue
        if tok in ("true", "false", "in", "Math", "abs"):
            continue
        out.add(tok)
    return out


def check_enum_usage(where, cond, errors):
    """Enum uzyty jak liczba, albo porownany z wartoscia spoza swojej listy."""
    for pattern in ENUM_VS_NUMBER:
        for a, op, b in pattern.findall(cond):
            ev = a if a in ENUM_VALUES else b
            if ev in ENUM_VALUES:
                allowed = ENUM_VALUES[ev]
                hint = ", ".join(sorted(allowed)) if allowed else "kod ISO3, np. POL"
                errors.append(
                    "%s: `%s %s %s` - %s jest enumem, nie liczba. "
                    "Dziala tylko == i != z: %s" % (where, a, op, b, ev, hint)
                )

    for ev, op, literal in ENUM_ORDERED.findall(cond):
        if ev in ENUM_VALUES:
            errors.append(
                "%s: `%s %s %s` - enum nie ma porzadku, dziala tylko == i !="
                % (where, ev, op, literal)
            )

    for ev, op, literal in ENUM_LITERAL.findall(cond):
        allowed = ENUM_VALUES.get(ev)
        if allowed and literal not in allowed:
            errors.append(
                "%s: `%s %s %s` - %s nie jest wartoscia %s (dozwolone: %s)"
                % (where, ev, op, literal, literal, ev, ", ".join(sorted(allowed)))
            )


def check_statements(name, key, stmts, evs, errors):
    if not isinstance(stmts, list):
        errors.append("%s: `%s` musi byc lista" % (name, key))
        return
    for i, st in enumerate(stmts):
        where = "%s: %s[%d]" % (name, key, i)
        if not isinstance(st, dict):
            errors.append("%s: element musi byc obiektem" % where)
            continue
        conds = COND_KEYS & set(st)
        ops = OP_KEYS & set(st)
        unknown = set(st) - COND_KEYS - OP_KEYS
        if unknown:
            errors.append("%s: nieznane klucze %s" % (where, sorted(unknown)))
        if len(conds) != 1:
            errors.append("%s: dokladnie jeden z if/else_if/else (jest: %s)" % (where, sorted(conds) or "brak"))
        if len(ops) != 1:
            errors.append("%s: dokladnie jeden z multiply_by/limit_to" % where)
        if i == 0 and "else" in st:
            errors.append("%s: `else` nie moze byc pierwszym warunkiem" % where)
        for op in ops:
            val = st[op]
            try:
                num = float(val)
            except (TypeError, ValueError):
                continue  # wyrazenie, nie liczba - GH policzy sam
            if op == "multiply_by" and not (0 <= num <= 100):
                errors.append("%s: multiply_by=%s poza rozsadnym zakresem 0..100" % (where, val))
        cond = st.get("if") or st.get("else_if")
        if cond:
            check_enum_usage(where, str(cond), errors)
        if cond and evs is not None:
            for ident in identifiers(str(cond)):
                if ident not in evs and ident not in BUILTIN and not ident.startswith("in_"):
                    errors.append(
                        "%s: `%s` nie ma w graph.encoded_values "
                        "(dopisz do server/graphhopper-config.yml albo popraw profil)" % (where, ident)
                    )


def check_profile(path, evs, errors):
    name = os.path.basename(path)
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except ValueError as e:
        errors.append("%s: niepoprawny JSON - %s" % (name, e))
        return
    if not isinstance(data, dict):
        errors.append("%s: profil musi byc obiektem" % name)
        return
    unknown = set(data) - TOP_LEVEL
    if unknown:
        errors.append("%s: nieznane klucze najwyzszego poziomu %s" % (name, sorted(unknown)))
    if "_comment" not in data:
        errors.append("%s: brak `_comment` - kazdy profil ma sie tlumaczyc" % name)
    di = data.get("distance_influence")
    if di is None:
        errors.append("%s: brak `distance_influence` - bez tego krzywizna nie ma z czym konkurowac" % name)
    elif not isinstance(di, (int, float)) or di < 0:
        errors.append("%s: distance_influence musi byc liczba >= 0" % name)
    for key in ("priority", "speed"):
        if key in data:
            check_statements(name, key, data[key], evs, errors)


def main():
    args = sys.argv[1:]
    paths = args or sorted(glob.glob(os.path.join(ROOT, "profiles", "*.json")))
    if not paths:
        sys.exit("Nie znalazlem zadnych profili.")

    evs = encoded_values_from_config(CONFIG)
    if evs is None:
        print("UWAGA: nie moge odczytac %s - pomijam kontrole encoded values" % CONFIG)

    errors = []
    for p in paths:
        check_profile(p, evs, errors)

    if errors:
        print("BLEDY (%d):" % len(errors))
        for e in errors:
            print("  - %s" % e)
        sys.exit(1)
    print("OK: %d profili poprawnych" % len(paths))


if __name__ == "__main__":
    main()
