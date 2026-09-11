#!/usr/bin/env python3
"""Indeks geokodera z OSM PBF do SQLite (FTS5 + siatka pozycji).

Zamiana tekstu na wspolrzedne dla wyszukiwarki w plannerze. Zastepuje
Photona tam, gdzie Photona nie da sie postawic: mirror publikuje zrzuty
per KONTYNENT (Europa to 12.9 GB zrzutu i kilkadziesiat GB indeksu), a
instancja rozwozi jeden region. Ten indeks liczy sie z tego samego pliku
.osm.pbf, co reszta pipeline'u, i wazy kilkanascie MB.

Zakres jest swiadomie wezszy niz w Photonie:

  * miejscowosci (place=city..hamlet) - to po nich szuka sie najczesciej,
  * nazwane obiekty (zamek, jezioro, przelecz, stacja, hotel...),
  * ulice i drogi z nazwa, zdeduplikowane po nazwie w komorce ~5 km.

Numery domow sa za flaga `--addresses` i domyslnie ich NIE MA: to setki
tysiecy wezlow addr:* na region, a punkt startowy trasy motocyklowej
wybiera sie zwykle z mapy albo z GPS-a. Decyzje o tym, ile ma wazyc baza
na telefonie administratora instancji, podejmuje administrator - nie
pipeline. Z flaga dochodzi `kind='address'` o nazwie „Ulica 12".

Wyjscie czyta `geocode_server.py`, ktory podaje je w ksztalcie odpowiedzi
Photona - dzieki temu `PhotonGeocoder` w aplikacji zostaje bez zmian.

Wymaga: pyosmium.
Licencja: Apache-2.0. Dane wynikowe: ODbL ((c) OpenStreetMap contributors).
"""

import argparse
import json
import math
import os
import sqlite3
import sys
import time

try:
    import osmium
except ImportError:  # pragma: no cover
    sys.exit("Brak pyosmium. Zainstaluj:  pip install osmium")

# place=* -> waga w sortowaniu. Nizej = wyzej w wynikach: „Kielce" ma byc
# miastem, a nie przystankiem o tej nazwie.
PLACE_RANKS = {
    "city": 0,
    "town": 1,
    "municipality": 1,
    "village": 2,
    "suburb": 3,
    "borough": 3,
    "quarter": 4,
    "neighbourhood": 4,
    "hamlet": 4,
    "isolated_dwelling": 5,
    "locality": 5,
}

# Nazwane obiekty warte szukania. Klucz -> zbior wartosci albo None
# (= bierz kazda wartosc tego klucza, byle obiekt mial nazwe).
POI_KEYS = {
    "historic": None,
    "tourism": None,
    "natural": {"peak", "waterfall", "cave_entrance", "spring", "water", "wood", "beach"},
    "leisure": {"park", "nature_reserve", "stadium", "sports_centre", "marina"},
    "amenity": {
        "fuel", "restaurant", "cafe", "pub", "bar", "fast_food", "hospital",
        "pharmacy", "police", "townhall", "place_of_worship", "parking", "bicycle_repair_station",
    },
    "shop": {"motorcycle", "motorcycle_repair", "car_repair", "supermarket"},
    "waterway": {"waterfall"},
    "aeroway": {"aerodrome"},
    "railway": {"station"},
    "mountain_pass": {"yes"},
}

# Drogi, ktore maja sens jako cel wyszukiwania. Sciezki lesne i wjazdy
# na posesje tylko rozpychalyby indeks.
STREET_VALUES = {
    "motorway", "trunk", "primary", "secondary", "tertiary", "unclassified",
    "residential", "living_street", "pedestrian", "road", "track",
}

# Komorka deduplikacji ulic: ~5 km. „Sienkiewicza" w Kielcach to jeden
# wynik, a nie 40 odcinkow way, na ktore OSM dzieli te sama ulice.
STREET_CELL_DEG = 0.05

# Komorka deduplikacji adresow: ~1 km. Ten sam numer bywa w OSM i wezlem
# (`addr:*` na punkcie), i obrysem budynku - to jeden adres, nie dwa.
# Komorka jest drobniejsza niz przy ulicach, bo „Polna 1" w sasiednich
# wsiach to naprawde rozne adresy.
ADDRESS_CELL_DEG = 0.01

# Waga adresu w sortowaniu. Nizej niz ulica (8): kto wpisuje sama nazwe
# ulicy, chce ulicy, a nie pierwszego domu przy niej.
ADDRESS_RANK = 9

SCHEMA = """
PRAGMA journal_mode=OFF;
PRAGMA synchronous=OFF;

CREATE TABLE place (
  id       INTEGER PRIMARY KEY,
  name     TEXT NOT NULL,
  kind     TEXT NOT NULL,          -- place | poi | street | address
  osm_type TEXT NOT NULL,          -- n | w
  osm_id   INTEGER NOT NULL,
  osm_key  TEXT,
  osm_value TEXT,
  lat      REAL NOT NULL,
  lon      REAL NOT NULL,
  rank     INTEGER NOT NULL,       -- mniej = wazniejsze
  city     TEXT,                   -- najblizsza miejscowosc (dla ulic i POI)
  population INTEGER
);

CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
"""


def _int(value):
    """`population` w OSM bywa zapisana jako „12 345" albo „ok. 500"."""
    if value is None:
        return None
    digits = "".join(ch for ch in str(value) if ch.isdigit())
    return int(digits) if digits else None


class Collector(osmium.SimpleHandler):
    """Jedno przejscie po pliku. Miejscowosci laduja osobno, bo sluza
    potem za `city` dla ulic i POI."""

    def __init__(self, addresses=False):
        super().__init__()
        self.want_addresses = addresses
        self.places = []   # (name, value, lat, lon, rank, population, osm_type, osm_id)
        self.rows = []     # (name, kind, osm_type, osm_id, key, value, lat, lon, rank)
        self.streets = {}  # (name, cell) -> wiersz
        self.addresses = {}  # (ulica, numer, cell) -> wiersz
        self.skipped_noloc = 0

    # --- rozpoznawanie -----------------------------------------------------
    def _poi_kv(self, tags):
        for key, allowed in POI_KEYS.items():
            value = tags.get(key)
            if value and (allowed is None or value in allowed):
                return key, value
        return None, None

    def _address(self, osm_type, osm_id, tags, lat, lon):
        """Adres jako osobny wpis. Celowo NIE przerywa dalszego rozpoznawania:
        nazwany budynek z adresem ma trafic do indeksu dwa razy, raz jako
        obiekt („Muzeum Narodowe"), raz jako adres („Zamkowa 3")."""
        number = (tags.get("addr:housenumber") or "").strip()
        if not number:
            return
        # `addr:place` zastepuje ulice tam, gdzie ulic nie ma - w polowie
        # polskich wsi numeruje sie od nazwy miejscowosci.
        street = (tags.get("addr:street") or tags.get("addr:place") or "").strip()
        if not street:
            return

        cell = (round(lat / ADDRESS_CELL_DEG), round(lon / ADDRESS_CELL_DEG))
        key = (street.lower(), number.lower(), cell)
        # Nazwa jest pelna („Sienkiewicza 12"), bo to ona idzie do FTS
        # i to po niej liczy sie ranking: z sama ulica w `name` zapytanie
        # „sienkiewicza 12" nie odroznialoby domu 12 od domu 40.
        self.addresses.setdefault(
            key,
            ("%s %s" % (street, number), "address", osm_type, osm_id,
             "addr:housenumber", number, lat, lon, ADDRESS_RANK,
             (tags.get("addr:city") or "").strip() or None),
        )

    def _take(self, osm_type, osm_id, tags, lat, lon):
        if self.want_addresses:
            self._address(osm_type, osm_id, tags, lat, lon)

        name = (tags.get("name") or "").strip()
        if not name:
            return

        place = tags.get("place")
        if place in PLACE_RANKS:
            self.places.append(
                (name, place, lat, lon, PLACE_RANKS[place], _int(tags.get("population")),
                 osm_type, osm_id)
            )
            return

        highway = tags.get("highway")
        if highway in STREET_VALUES:
            cell = (round(lat / STREET_CELL_DEG), round(lon / STREET_CELL_DEG))
            key = (name.lower(), cell)
            # Pierwszy odcinek wygrywa; reszta tej samej ulicy w tej samej
            # komorce nie wnosi nic poza szumem w wynikach.
            self.streets.setdefault(
                key, (name, "street", osm_type, osm_id, "highway", highway, lat, lon, 8)
            )
            return

        key, value = self._poi_kv(tags)
        if key:
            self.rows.append((name, "poi", osm_type, osm_id, key, value, lat, lon, 6))

    # --- osmium ------------------------------------------------------------
    def node(self, n):
        if not n.location.valid():
            return
        self._take("n", n.id, n.tags, n.location.lat, n.location.lon)

    def way(self, w):
        # Srodek obwiedni: ulica jako linia, jezioro jako obrys - do
        # wyszukiwarki wystarczy jeden punkt, mapa i tak rysuje swoje.
        try:
            lats = [nd.lat for nd in w.nodes if nd.location.valid()]
            lons = [nd.lon for nd in w.nodes if nd.location.valid()]
        except osmium.InvalidLocationError:
            self.skipped_noloc += 1
            return
        if not lats:
            self.skipped_noloc += 1
            return
        self._take("w", w.id, w.tags, (min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2)


class PlaceGrid:
    """Siatka miejscowosci do pytania „w jakiej miejscowosci to lezy".
    Brute force po kilku tysiacach miejscowosci razy kilkadziesiat tysiecy
    obiektow to setki milionow porownan - siatka schodzi z tym do 3x3
    komorek."""

    CELL_DEG = 0.1

    def __init__(self, places):
        self.cells = {}
        for name, _value, lat, lon, rank, _population, _t, _i in places:
            # Przysiolki i osiedla odpadaja: dla ulicy interesuje nas
            # miasto, a nie najblizsza kolonia trzech domow.
            if rank > 2:
                continue
            self.cells.setdefault(self._cell(lat, lon), []).append((name, lat, lon, rank))

    def _cell(self, lat, lon):
        return (int(math.floor(lat / self.CELL_DEG)), int(math.floor(lon / self.CELL_DEG)))

    def nearest(self, lat, lon, max_deg=0.2):
        cy, cx = self._cell(lat, lon)
        best, best_d = None, None
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                for name, plat, plon, rank in self.cells.get((cy + dy, cx + dx), ()):
                    d = (plat - lat) ** 2 + ((plon - lon) * math.cos(math.radians(lat))) ** 2
                    if d > max_deg ** 2:
                        continue
                    # Przy zblizonej odleglosci wygrywa wieksza miejscowosc.
                    score = d * (1 + 0.5 * rank)
                    if best_d is None or score < best_d:
                        best, best_d = name, score
        return best


def main(argv=None):
    ap = argparse.ArgumentParser(description="Indeks geokodera z OSM PBF do SQLite.")
    ap.add_argument("--input", required=True, help="pelny .osm.pbf regionu")
    ap.add_argument("--output", required=True, help="wynikowy .sqlite")
    ap.add_argument("--state", default=None, help="wojewodztwo/region do opisu wyniku")
    ap.add_argument("--country", default=None, help="kraj do opisu wyniku")
    ap.add_argument("--index", default="flex_mem", help="indeks lokalizacji pyosmium")
    ap.add_argument(
        "--addresses",
        action="store_true",
        help="indeksuj numery domow (kind=address). Baza rosnie kilkukrotnie",
    )
    opts = ap.parse_args(argv)

    if not os.path.exists(opts.input):
        sys.exit("Nie ma pliku wejsciowego: %s" % opts.input)

    t0 = time.time()
    print("==> Czytam %s" % opts.input, flush=True)
    handler = Collector(addresses=opts.addresses)
    handler.apply_file(opts.input, locations=True, idx=opts.index)

    grid = PlaceGrid(handler.places)

    if os.path.exists(opts.output):
        os.remove(opts.output)
    db = sqlite3.connect(opts.output)
    db.executescript(SCHEMA)

    # remove_diacritics 2: „checiny" ma znajdowac Checiny. Bez tego
    # wyszukiwarka jest bezuzyteczna dla kogos, kto pisze bez ogonkow.
    try:
        db.executescript(
            "CREATE VIRTUAL TABLE place_fts USING fts5("
            "  name, city, content='place', content_rowid='id',"
            "  tokenize=\"unicode61 remove_diacritics 2\");"
        )
    except sqlite3.OperationalError:
        sys.exit("SQLite bez FTS5 - geokoder nie ma na czym stanac")

    rows = []
    next_id = 0
    by_kind = {}

    def add(name, kind, osm_type, osm_id, key, value, lat, lon, rank, city, population):
        nonlocal next_id
        next_id += 1
        by_kind[kind] = by_kind.get(kind, 0) + 1
        rows.append((next_id, name, kind, osm_type, osm_id, key, value,
                     lat, lon, rank, city, population))

    for name, value, lat, lon, rank, population, osm_type, osm_id in handler.places:
        # Dla dzielnicy czy przysiolka `city` to miasto obok - stad opis
        # „Baranowek, Kielce" zamiast samego „Baranowek".
        city = grid.nearest(lat, lon) if rank > 2 else None
        add(name, "place", osm_type, osm_id, "place", value, lat, lon, rank,
            city if city != name else None, population)

    for name, kind, osm_type, osm_id, key, value, lat, lon, rank in handler.rows:
        add(name, kind, osm_type, osm_id, key, value, lat, lon, rank,
            grid.nearest(lat, lon), None)

    for name, kind, osm_type, osm_id, key, value, lat, lon, rank in handler.streets.values():
        add(name, kind, osm_type, osm_id, key, value, lat, lon, rank,
            grid.nearest(lat, lon), None)

    for row in handler.addresses.values():
        name, kind, osm_type, osm_id, key, value, lat, lon, rank, city = row
        # `addr:city` bije siatke: tag jest tym, co wpisal mapujacy na
        # miejscu, a siatka tylko zgaduje po odleglosci.
        add(name, kind, osm_type, osm_id, key, value, lat, lon, rank,
            city or grid.nearest(lat, lon), None)

    db.executemany(
        "INSERT INTO place (id, name, kind, osm_type, osm_id, osm_key, osm_value,"
        " lat, lon, rank, city, population) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
        rows,
    )
    db.execute(
        "INSERT INTO place_fts(rowid, name, city) SELECT id, name, coalesce(city, '') FROM place"
    )
    db.execute("CREATE INDEX idx_place_rank ON place(rank)")
    db.executemany(
        "INSERT INTO meta (key, value) VALUES (?, ?)",
        [
            ("source", os.path.basename(opts.input)),
            ("generated_at", time.strftime("%Y-%m-%dT%H:%M:%S%z")),
            ("count", str(next_id)),
            ("kinds", json.dumps(by_kind, ensure_ascii=False)),
            ("state", opts.state or ""),
            ("country", opts.country or ""),
            ("attribution", "(c) OpenStreetMap contributors, ODbL"),
            # Wersja 2: doszedl `kind='address'` (za flaga --addresses).
            ("schema_version", "2"),
        ],
    )
    db.commit()
    db.execute("VACUUM")
    db.close()

    print("==> %d wpisow, %.1f MB, %.0fs"
          % (next_id, os.path.getsize(opts.output) / 1e6, time.time() - t0))
    for kind in sorted(by_kind, key=lambda k: -by_kind[k]):
        print("    %-8s %d" % (kind, by_kind[kind]))
    if handler.skipped_noloc:
        print("    %d way bez lokalizacji (niepelny wycinek?)" % handler.skipped_noloc)


if __name__ == "__main__":
    main()
