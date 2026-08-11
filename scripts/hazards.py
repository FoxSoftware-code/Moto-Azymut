#!/usr/bin/env python3
"""Punkty ostrzegawcze na trasę: fotoradary i miejsca podwyższonego ryzyka.

Dwa źródła, oba nadające się do redystrybucji — to jest warunek, nie
preferencja (ARCHITECTURE.md → „Gotowość na F-Droid”: dane jadą z instancją
użytkownika, więc licencja musi na to pozwalać):

1. **OpenStreetMap** — `highway=speed_camera`, relacje `type=enforcement`,
   przejazdy kolejowe i tagi `hazard=*`. Licencja ODbL, ta sama co kafle.
2. **GITD/CANARD** — otwarte dane (CC0) z dane.gov.pl: pełny wykaz urządzeń
   rejestrujących w Polsce wraz ze współrzędnymi i — co ważne — początkiem
   i końcem odcinka przy pomiarze odcinkowym.

Komercyjne bazy (SCDB.info, Blitzer.de) są **świadomie pominięte**: ich
licencje dopuszczają wyłącznie użytek prywatny i zakazują przekazywania
danych osobom trzecim, czyli dokładnie tego, co robi instancja.

Uwaga prawna dla wdrożenia: ostrzeganie o fotoradarach nie wszędzie jest
legalne (np. Niemcy, §23 ust. 1c StVO zabrania kierowcy korzystania
z takich ostrzeżeń w czasie jazdy). Dlatego wynik jest osobnym zasobem
i osobną zdolnością instancji — da się go nie serwować.

Wymaga: pyosmium (tylko dla wejścia OSM; parsowanie CANARD działa bez).
Licencja skryptu: Apache-2.0.
Dane wynikowe: ODbL (© OpenStreetMap contributors) + CC0 (GITD).
"""

import argparse
import csv
import io
import json
import math
import sys
import urllib.request

EARTH_R = 6371008.8

# Zbiór danych „GITD: Centrum Automatycznego Nadzoru nad Ruchem Drogowym”
# na dane.gov.pl. Bierzemy najnowszy zasób z lokalizacjami, bo GITD publikuje
# kolejne stany (co pół roku) jako nowe pliki, nie jako aktualizację starego.
CANARD_DATASET = "https://api.dane.gov.pl/1.4/datasets/4364/resources?per_page=50"
CANARD_TITLE_HINT = "lokalizacji"

# Rodzaje urządzeń w CSV GITD -> nasze rodzaje ostrzeżeń.
CANARD_KINDS = {
    "punktowe": "speed_camera",
    "odcinkowy pomiar prędkości": "section_control",
    "czerwone światło": "red_light",
    "czerwone światło kolejowe": "red_light",
}

# Drogi, na których wykrywamy ostre zakręty. Bez dróg lokalnych i dojazdów:
# tam nikt nie wchodzi w łuk z prędkością, przy której ostrzeżenie ma sens.
CURVE_CLASSES = {
    "motorway", "trunk", "primary", "secondary", "tertiary",
    "unclassified", "residential",
}

# Wszystkie rodzaje, jakie umie wyprodukować ten skrypt. Kolejność bez
# znaczenia - sluzy tylko do walidacji --kinds.
ALL_KINDS = {
    "speed_camera", "section_control", "red_light", "level_crossing",
    "sharp_curve", "dangerous_junction", "animal_crossing", "loose_gravel",
    "slippery",
}

# Domyślnie bez przejazdów kolejowych: w skali kraju jest ich kilkadziesiąt
# tysięcy i zdominowałyby warstwę (w samym świętokrzyskim 1231 z 1861
# punktów). Kto ich chce, dokłada je przez --kinds.
DEFAULT_KINDS = ALL_KINDS - {"level_crossing"}

# Tagi OSM, które opisują miejsce podwyższonego ryzyka. Świadomie wąsko:
# ostrzeżenie, które odzywa się co kilometr, przestaje być ostrzeżeniem.
OSM_HAZARD_TAGS = {
    "curve": "sharp_curve",
    "dangerous_junction": "dangerous_junction",
    "animal_crossing": "animal_crossing",
    "loose_gravel": "loose_gravel",
    "slippery": "slippery",
}


def haversine(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_R * math.asin(math.sqrt(a))


def curvature(points):
    """Krętość odcinka: linia prosta / długość drogi, w (0, 1].

    Ta sama definicja co encoded value `curvature` w GraphHopperze i co
    `curvature_index.py` — im NIŻEJ, tym kręciej.
    """
    if len(points) < 2:
        return 1.0
    length = sum(
        haversine(points[i][0], points[i][1], points[i + 1][0], points[i + 1][1])
        for i in range(len(points) - 1)
    )
    if length <= 0:
        return 1.0
    straight = haversine(points[0][0], points[0][1], points[-1][0], points[-1][1])
    return min(1.0, straight / length)


def path_length(points):
    return sum(
        haversine(points[i][0], points[i][1], points[i + 1][0], points[i + 1][1])
        for i in range(len(points) - 1)
    )


def sharp_curves(
    points,
    straight_m=300.0,
    curve_m=150.0,
    straight_min=0.97,
    curve_max=0.82,
):
    """Miejsca, gdzie **po prostej** zaczyna się ostry zakręt.

    To jest ta kategoria ryzyka, którą da się policzyć z samej geometrii,
    bez żadnego dostawcy danych: kierowca rozpędzony na prostej wchodzi
    w łuk ciaśniejszy, niż sugeruje reszta drogi. Serpentyna, w której
    zakręt goni zakręt, świadomie **nie** kwalifikuje się — tam nikt nie
    jedzie szybko i ostrzeżenie co 200 m byłoby szumem.

    Zwraca indeksy punktów wejścia w zakręt.
    """
    if len(points) < 4:
        return []
    out = []
    last_hit = -1
    for i in range(1, len(points) - 1):
        before = _window_back(points, i, straight_m)
        after = _window_forward(points, i, curve_m)
        if len(before) < 2 or len(after) < 3:
            continue
        if path_length(before) < straight_m * 0.8:
            continue
        if path_length(after) < curve_m * 0.6:
            continue
        if curvature(before) < straight_min or curvature(after) > curve_max:
            continue
        # Jeden zakret to jedno ostrzezenie, a nie kazdy jego punkt.
        if last_hit >= 0 and path_length(points[last_hit : i + 1]) < 500:
            continue
        out.append(i)
        last_hit = i
    return out


def _window_back(points, index, meters):
    out = [points[index]]
    total = 0.0
    for i in range(index - 1, -1, -1):
        total += haversine(points[i][0], points[i][1], points[i + 1][0], points[i + 1][1])
        out.insert(0, points[i])
        if total >= meters:
            break
    return out


def _window_forward(points, index, meters):
    out = [points[index]]
    total = 0.0
    for i in range(index + 1, len(points)):
        total += haversine(points[i - 1][0], points[i - 1][1], points[i][0], points[i][1])
        out.append(points[i])
        if total >= meters:
            break
    return out


def _float(raw):
    """Liczba z CSV GITD. Część kolumn używa przecinka dziesiętnego."""
    if raw is None:
        return None
    text = raw.strip().replace(",", ".")
    if not text:
        return None
    try:
        return float(text)
    except ValueError:
        return None


def parse_canard(text):
    """Wykaz urządzeń GITD (CSV, średnik, cp1250) na listę ostrzeżeń.

    Odcinkowy pomiar dostaje współrzędne obu końców — kierowca ma wiedzieć
    nie tylko, że wjeżdża na odcinek, ale też kiedy z niego zjeżdża.
    """
    rows = csv.DictReader(io.StringIO(text), delimiter=";")
    out = []
    for row in rows:
        lat = _float(row.get("Szerokość geograficzna - początek"))
        lon = _float(row.get("Długość geograficzna - początek"))
        if lat is None or lon is None:
            continue
        rodzaj = (row.get("Rodzaj urządzenia") or "").strip().lower()
        kind = CANARD_KINDS.get(rodzaj, "speed_camera")
        hazard = {
            "kind": kind,
            "lat": lat,
            "lon": lon,
            "source": "gitd",
            "name": _place_name(row),
        }
        if kind == "section_control":
            end_lat = _float(row.get("Szerokość geograficzna - koniec"))
            end_lon = _float(row.get("Długość geograficzna - koniec"))
            if end_lat is not None and end_lon is not None:
                hazard["end_lat"] = end_lat
                hazard["end_lon"] = end_lon
                hazard["length_m"] = round(
                    haversine(lat, lon, end_lat, end_lon)
                )
        out.append(hazard)
    return out


def _place_name(row):
    """Krótki opis miejsca. Nazwa jedzie do UI, więc bez numerów seryjnych."""
    parts = [
        (row.get("Nr drogi") or "").strip(),
        (row.get("Miejscowość") or "").strip(),
    ]
    return ", ".join(p for p in parts if p) or None


def fetch_canard(url=CANARD_DATASET, hint=CANARD_TITLE_HINT):
    """Ściąga najnowszy plik z lokalizacjami urządzeń z dane.gov.pl."""
    with urllib.request.urlopen(url, timeout=60) as resp:
        payload = json.load(resp)
    candidates = [
        r["attributes"]
        for r in payload.get("data", [])
        if hint in (r["attributes"].get("title") or "").lower()
        or hint in (r["attributes"].get("title") or "")
    ]
    if not candidates:
        raise SystemExit("dane.gov.pl: nie znalazlem zasobu z lokalizacjami")
    newest = max(candidates, key=lambda a: a.get("modified") or "")
    link = newest.get("file_url") or newest.get("link")
    print("==> CANARD: %s (%s)" % (newest.get("title"), newest.get("modified")))
    with urllib.request.urlopen(link, timeout=120) as resp:
        raw = resp.read()
    # GITD publikuje w cp1250; UTF-8 jako zapas, gdyby to kiedyś zmienili.
    for encoding in ("cp1250", "utf-8-sig", "utf-8"):
        try:
            return raw.decode(encoding)
        except UnicodeDecodeError:
            continue
    raise SystemExit("CANARD: nieznane kodowanie pliku")


def from_osm(path, index="flex_mem", curves=True):
    """Ostrzeżenia z pliku OSM PBF.

    Import pyosmium jest tutaj, a nie na górze modułu, żeby dało się
    parsować CANARD i testować scalanie bez instalowania go.
    """
    try:
        import osmium
    except ImportError:  # pragma: no cover
        sys.exit("Brak pyosmium. Zainstaluj:  pip install osmium")

    class Handler(osmium.SimpleHandler):
        def __init__(self):
            super().__init__()
            self.by_node = {}
            self.hazards = []

        def way(self, w):
            """Ostre zakręty liczone z geometrii — jedyne ostrzeżenie, które
            nie potrzebuje żadnego dostawcy danych."""
            if not curves:
                return
            tags = w.tags
            if tags.get("highway") not in CURVE_CLASSES:
                return
            if tags.get("junction") == "roundabout" or tags.get("area") == "yes":
                return
            try:
                points = [(n.lat, n.lon) for n in w.nodes if n.location.valid()]
            except osmium.InvalidLocationError:  # pragma: no cover
                return
            if len(points) < 6:
                return
            name = tags.get("ref") or tags.get("name")
            for i in sharp_curves(points):
                lat, lon = points[i]
                self.hazards.append({
                    "kind": "sharp_curve",
                    "lat": lat,
                    "lon": lon,
                    "source": "osm",
                    "name": name,
                })

        def node(self, n):
            tags = n.tags
            lat, lon = n.location.lat, n.location.lon
            if tags.get("highway") == "speed_camera":
                hazard = {
                    "kind": "speed_camera",
                    "lat": lat,
                    "lon": lon,
                    "source": "osm",
                    "name": tags.get("name"),
                }
                maxspeed = _speed(tags.get("maxspeed"))
                if maxspeed:
                    hazard["maxspeed"] = maxspeed
                self.by_node[n.id] = hazard
                self.hazards.append(hazard)
                return
            if tags.get("highway") == "traffic_signals" and tags.get(
                "traffic_signals"
            ) == "camera":
                self.hazards.append(
                    {
                        "kind": "red_light",
                        "lat": lat,
                        "lon": lon,
                        "source": "osm",
                        "name": tags.get("name"),
                    }
                )
                return
            if tags.get("railway") == "level_crossing":
                self.hazards.append(
                    {
                        "kind": "level_crossing",
                        "lat": lat,
                        "lon": lon,
                        "source": "osm",
                        "name": tags.get("name"),
                    }
                )
                return
            hazard_tag = tags.get("hazard")
            if hazard_tag in OSM_HAZARD_TAGS:
                self.hazards.append(
                    {
                        "kind": OSM_HAZARD_TAGS[hazard_tag],
                        "lat": lat,
                        "lon": lon,
                        "source": "osm",
                        "name": tags.get("name"),
                    }
                )

        def relation(self, r):
            # Relacja `enforcement` niesie to, czego nie ma na samym węźle:
            # czym jest pomiar i jaki limit obowiazuje. Wezly przyszly
            # wczesniej w pliku, wiec mamy je juz w slowniku.
            if r.tags.get("type") != "enforcement":
                return
            what = r.tags.get("enforcement")
            maxspeed = _speed(r.tags.get("maxspeed"))
            for member in r.members:
                if member.type != "n" or member.role != "device":
                    continue
                hazard = self.by_node.get(member.ref)
                if hazard is None:
                    continue
                if what == "average_speed":
                    hazard["kind"] = "section_control"
                elif what == "traffic_signals":
                    hazard["kind"] = "red_light"
                if maxspeed and "maxspeed" not in hazard:
                    hazard["maxspeed"] = maxspeed

    handler = Handler()
    handler.apply_file(path, locations=True, idx=index)
    return handler.hazards


def _speed(raw):
    """`maxspeed` z OSM na km/h. Zwraca None dla „signals”, „none” itp."""
    if not raw:
        return None
    text = raw.strip().lower()
    if text.endswith("mph"):
        value = text[:-3].strip()
        return int(float(value) * 1.609) if value.replace(".", "").isdigit() else None
    return int(text) if text.isdigit() else None


def merge(osm, canard, radius_m=250):
    """Scala oba źródła. Przy duplikacie wygrywa GITD.

    Powód jest prozaiczny: to rejestr urzędu, który te urządzenia stawia,
    a nie zapis czyjejś obserwacji sprzed trzech lat. OSM zostaje wszędzie
    tam, gdzie GITD nic nie ma — czyli poza Polską i przy zagrożeniach,
    których rejestr w ogóle nie opisuje.
    """
    out = list(canard)
    speed_kinds = {"speed_camera", "section_control", "red_light"}
    for hazard in osm:
        if hazard["kind"] not in speed_kinds:
            out.append(hazard)
            continue
        duplicate = any(
            other["kind"] in speed_kinds
            and haversine(hazard["lat"], hazard["lon"], other["lat"], other["lon"])
            <= radius_m
            for other in canard
        )
        if not duplicate:
            out.append(hazard)
    return out


def to_geojson(hazards, attribution):
    features = []
    for h in hazards:
        props = {k: v for k, v in h.items() if k not in ("lat", "lon") and v is not None}
        features.append(
            {
                "type": "Feature",
                "geometry": {"type": "Point", "coordinates": [h["lon"], h["lat"]]},
                "properties": props,
            }
        )
    return {
        "type": "FeatureCollection",
        "attribution": attribution,
        "features": features,
    }


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--input", help="plik OSM PBF regionu")
    ap.add_argument("--canard", help="lokalny CSV z wykazem GITD")
    ap.add_argument(
        "--fetch-canard",
        action="store_true",
        help="pobierz najnowszy wykaz GITD z dane.gov.pl (tylko Polska)",
    )
    ap.add_argument("--output", required=True, help="wynikowy GeoJSON")
    ap.add_argument("--merge-radius", type=float, default=250)
    ap.add_argument("--index", default="flex_mem")
    ap.add_argument(
        "--kinds",
        default=",".join(sorted(DEFAULT_KINDS)),
        help="rodzaje do zapisania, po przecinku; 'all' bierze wszystko. "
        "Domyślnie bez level_crossing - w skali kraju zdominowałby warstwę",
    )
    ap.add_argument(
        "--no-curves",
        action="store_true",
        help="nie licz ostrych zakrętów z geometrii dróg",
    )
    opts = ap.parse_args(argv)

    canard = []
    if opts.canard:
        with open(opts.canard, "rb") as f:
            raw = f.read()
        canard = parse_canard(raw.decode("cp1250", errors="replace"))
    elif opts.fetch_canard:
        canard = parse_canard(fetch_canard())
    if canard:
        print("==> GITD: %d urzadzen" % len(canard))

    kinds = ALL_KINDS if opts.kinds.strip() == "all" else {
        k.strip() for k in opts.kinds.split(",") if k.strip()
    }
    unknown = kinds - ALL_KINDS
    if unknown:
        raise SystemExit("nieznane rodzaje: %s" % ", ".join(sorted(unknown)))

    osm = (
        from_osm(opts.input, opts.index, curves=not opts.no_curves)
        if opts.input
        else []
    )
    if osm:
        print("==> OSM: %d punktow" % len(osm))

    hazards = [h for h in merge(osm, canard, opts.merge_radius) if h["kind"] in kinds]
    attribution = "© OpenStreetMap contributors, ODbL"
    if canard:
        attribution += "; GITD CANARD, CC0"

    with open(opts.output, "w", encoding="utf-8") as f:
        json.dump(to_geojson(hazards, attribution), f, ensure_ascii=False)
        f.write("\n")

    counts = {}
    for h in hazards:
        counts[h["kind"]] = counts.get(h["kind"], 0) + 1
    print("==> %s: %d punktow %s" % (opts.output, len(hazards), counts))
    return 0


if __name__ == "__main__":  # pragma: no cover
    raise SystemExit(main())
