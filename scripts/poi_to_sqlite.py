#!/usr/bin/env python3
"""POI z OSM PBF do SQLite (R-tree + wyszukiwanie po nazwie).

Baza jest zrodlem WSPOLRZEDNYCH dla warstwy AI. Model jezykowy nigdy nie
podaje pozycji - dostaje kandydatow stad albo z Overpassa i tylko ustala
kolejnosc oraz pisze opis (ARCHITECTURE.md, "Warstwa AI").

Wejscie: plik przefiltrowany przez `osmium tags-filter ... -r`.
Flaga -r jest istotna: bez niej wezly drog nie maja lokalizacji i POI
zapisane jako way (zamek, muzeum) wypadaja z wyniku.

Wymaga: pyosmium.
Licencja: Apache-2.0. Dane wynikowe: ODbL ((c) OpenStreetMap contributors).
"""

import argparse
import json
import os
import sqlite3
import sys
import time

try:
    import osmium
except ImportError:  # pragma: no cover
    sys.exit("Brak pyosmium. Zainstaluj:  pip install osmium")

# (klucz, wartosc) -> kategoria uzywana w UI i w TripIntent.poi_tags[]
CATEGORIES = {
    ("historic", "castle"): "zamek",
    ("historic", "ruins"): "ruiny",
    ("historic", "monument"): "pomnik",
    ("tourism", "viewpoint"): "widok",
    ("tourism", "attraction"): "atrakcja",
    ("tourism", "museum"): "muzeum",
    ("tourism", "artwork"): "sztuka",
    ("natural", "peak"): "szczyt",
    ("natural", "waterfall"): "wodospad",
    ("amenity", "fuel"): "paliwo",
    ("amenity", "cafe"): "kawa",
    ("amenity", "restaurant"): "jedzenie",
    ("tourism", "camp_site"): "kemping",
    ("tourism", "guest_house"): "nocleg",
    ("tourism", "hostel"): "nocleg",
    ("tourism", "hotel"): "nocleg",
}

SCHEMA = """
PRAGMA journal_mode=OFF;
PRAGMA synchronous=OFF;

CREATE TABLE poi (
  id        INTEGER PRIMARY KEY,
  osm_type  TEXT NOT NULL,          -- n | w
  osm_id    INTEGER NOT NULL,
  category  TEXT NOT NULL,
  name      TEXT,
  lat       REAL NOT NULL,
  lon       REAL NOT NULL,
  elevation REAL,
  tags      TEXT NOT NULL           -- JSON, tylko wybrane klucze
);

CREATE VIRTUAL TABLE poi_rtree USING rtree(id, min_lon, max_lon, min_lat, max_lat);

CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
"""

# Klucze, ktore wozimy dalej. Reszta tagow OSM to balast na telefonie.
KEEP_TAGS = (
    "name", "name:en", "ele", "website", "opening_hours", "fee",
    "wikipedia", "wikidata", "description", "operator", "brand",
)


class PoiHandler(osmium.SimpleHandler):
    def __init__(self, sink):
        super().__init__()
        self.sink = sink
        self.skipped_noloc = 0

    def _category(self, tags):
        for (k, v) in CATEGORIES:
            if tags.get(k) == v:
                return CATEGORIES[(k, v)]
        return None

    def _record(self, osm_type, osm_id, tags, lat, lon):
        cat = self._category(tags)
        if cat is None:
            return
        kept = {}
        for k in KEEP_TAGS:
            val = tags.get(k)
            if val:
                kept[k] = val
        ele = None
        try:
            ele = float(tags.get("ele")) if tags.get("ele") else None
        except ValueError:
            ele = None
        self.sink(
            {
                "osm_type": osm_type,
                "osm_id": osm_id,
                "category": cat,
                "name": tags.get("name"),
                "lat": lat,
                "lon": lon,
                "elevation": ele,
                "tags": kept,
            }
        )

    def node(self, n):
        if not n.location.valid():
            return
        self._record("n", n.id, n.tags, n.location.lat, n.location.lon)

    def way(self, w):
        # Srodek obwiedni wystarczy: zamek jako obrys, nie punkt.
        try:
            lats = [nd.lat for nd in w.nodes if nd.location.valid()]
            lons = [nd.lon for nd in w.nodes if nd.location.valid()]
        except osmium.InvalidLocationError:
            self.skipped_noloc += 1
            return
        if not lats:
            self.skipped_noloc += 1
            return
        self._record("w", w.id, w.tags, (min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2)


def main():
    ap = argparse.ArgumentParser(description="POI z OSM PBF do SQLite.")
    ap.add_argument("--input", required=True, help="przefiltrowany .osm.pbf")
    ap.add_argument("--output", required=True, help="wynikowy .sqlite")
    ap.add_argument("--index", default="flex_mem", help="indeks lokalizacji pyosmium")
    opts = ap.parse_args()

    if not os.path.exists(opts.input):
        sys.exit("Nie ma pliku wejsciowego: %s" % opts.input)

    if os.path.exists(opts.output):
        os.remove(opts.output)
    db = sqlite3.connect(opts.output)
    db.executescript(SCHEMA)

    # FTS5 bywa wykompilowane out. Bez niego szukanie po nazwie leci LIKE-iem.
    has_fts = True
    try:
        db.executescript(
            "CREATE VIRTUAL TABLE poi_fts USING fts5(name, content='poi', content_rowid='id');"
        )
    except sqlite3.OperationalError:
        has_fts = False
        print("    (SQLite bez FTS5 - pomijam indeks pelnotekstowy)")

    batch = []
    rtree_batch = []
    counter = {"n": 0}
    by_cat = {}
    t0 = time.time()

    def flush():
        if batch:
            db.executemany(
                "INSERT INTO poi (id, osm_type, osm_id, category, name, lat, lon, elevation, tags)"
                " VALUES (?,?,?,?,?,?,?,?,?)",
                batch,
            )
            db.executemany("INSERT INTO poi_rtree VALUES (?,?,?,?,?)", rtree_batch)
            db.commit()
            del batch[:]
            del rtree_batch[:]

    def sink(rec):
        counter["n"] += 1
        pid = counter["n"]
        by_cat[rec["category"]] = by_cat.get(rec["category"], 0) + 1
        batch.append(
            (
                pid, rec["osm_type"], rec["osm_id"], rec["category"], rec["name"],
                rec["lat"], rec["lon"], rec["elevation"],
                json.dumps(rec["tags"], separators=(",", ":"), ensure_ascii=False),
            )
        )
        rtree_batch.append((pid, rec["lon"], rec["lon"], rec["lat"], rec["lat"]))
        if len(batch) >= 5000:
            flush()

    print("==> Czytam %s" % opts.input, flush=True)
    h = PoiHandler(sink)
    h.apply_file(opts.input, locations=True, idx=opts.index)
    flush()

    db.execute("CREATE INDEX idx_poi_category ON poi(category)")
    if has_fts:
        db.execute("INSERT INTO poi_fts(rowid, name) SELECT id, name FROM poi WHERE name IS NOT NULL")
    db.executemany(
        "INSERT INTO meta (key, value) VALUES (?, ?)",
        [
            ("source", os.path.basename(opts.input)),
            ("generated_at", time.strftime("%Y-%m-%dT%H:%M:%S%z")),
            ("count", str(counter["n"])),
            ("categories", json.dumps(by_cat, ensure_ascii=False)),
            ("attribution", "(c) OpenStreetMap contributors, ODbL"),
            ("schema_version", "1"),
        ],
    )
    db.commit()
    db.execute("VACUUM")
    db.close()

    print("==> %d POI, %.1f MB, %.0fs" % (counter["n"], os.path.getsize(opts.output) / 1e6, time.time() - t0))
    for cat in sorted(by_cat, key=lambda c: -by_cat[c]):
        print("    %-12s %d" % (cat, by_cat[cat]))
    if h.skipped_noloc:
        print("    %d obiektow way bez lokalizacji - czy tags-filter dostal -r ?" % h.skipped_noloc)


if __name__ == "__main__":
    main()
