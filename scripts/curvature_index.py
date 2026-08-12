#!/usr/bin/env python3
"""Indeks korytarzy krętych z pliku OSM PBF.

Wynik służy dwóm rzeczom naraz:

1. generatorowi pętli — snap punktów okręgu do *krętego korytarza*,
   a nie do najbliższej drogi (ARCHITECTURE.md, "Trasa pętlowa");
2. warstwie wizualnej "mapa krętości" — samodzielnej funkcji produktowej.

Miara krętości jest ta sama, co encoded value `curvature` w GraphHopperze:

    curvature = odległość w linii prostej / długość odcinka   (0..1]

Im NIŻEJ, tym kręciej. Prosta droga ma ~1.0, serpentyna ~0.5.
Nazwa "sinuosity" w CLI jest odwrotnością klasycznej definicji i została
zachowana dla zgodności z build-data.sh oraz z nazewnictwem GH.

Wymaga: pyosmium (pip install osmium).
Licencja: Apache-2.0. Dane wynikowe: ODbL (© OpenStreetMap contributors).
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
    sys.exit(
        "Brak pyosmium. Zainstaluj:  pip install osmium\n"
        "(macOS/Linux: instaluje sie z kol binarnych, nie trzeba budowac ze zrodel)"
    )

EARTH_R = 6371008.8

# Drogi, ktore w ogole biora udzial. Motorway/trunk pomijamy domyslnie -
# nie po to liczymy kretosc, zeby snapowac petle na ekspresowke.
DEFAULT_CLASSES = {
    "primary", "primary_link",
    "secondary", "secondary_link",
    "tertiary", "tertiary_link",
    "unclassified", "residential", "living_street", "road",
    "track",
}
MAJOR_CLASSES = {"motorway", "motorway_link", "trunk", "trunk_link"}

BLOCKED_ACCESS = {"private", "no", "customers", "permit", "agricultural", "forestry"}


def haversine(a, b):
    """Odleglosc w metrach miedzy (lat, lon)."""
    lat1, lon1 = a
    lat2, lon2 = b
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lon2 - lon1)
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_R * math.asin(math.sqrt(h))


def windows(coords, window_m):
    """Tnie polilinie na kolejne okna o dlugosci >= window_m.

    Zwraca liste (start_idx, end_idx, length_m). Ostatnie okno bywa
    krotsze - odrzuca je wolajacy, jesli nie spelnia minimum.
    """
    out = []
    start = 0
    acc = 0.0
    for i in range(1, len(coords)):
        acc += haversine(coords[i - 1], coords[i])
        if acc >= window_m:
            out.append((start, i, acc))
            start = i
            acc = 0.0
    if acc > 0 and start < len(coords) - 1:
        out.append((start, len(coords) - 1, acc))
    return out


def curvature_of(coords, i, j, length_m):
    if length_m <= 0:
        return 1.0
    beeline = haversine(coords[i], coords[j])
    return min(1.0, beeline / length_m)


class CurvatureHandler(osmium.SimpleHandler):
    def __init__(self, opts, sink):
        super().__init__()
        self.opts = opts
        self.sink = sink
        self.classes = set(DEFAULT_CLASSES)
        if opts.include_major:
            self.classes |= MAJOR_CLASSES
        self.seen_ways = 0
        self.kept = 0
        self.t0 = time.time()

    def way(self, w):
        tags = w.tags
        hw = tags.get("highway")
        if hw is None or hw not in self.classes:
            return
        if tags.get("area") == "yes" or tags.get("junction") == "roundabout":
            return
        if tags.get("access") in BLOCKED_ACCESS and tags.get("motor_vehicle") != "yes":
            return
        if tags.get("motor_vehicle") in BLOCKED_ACCESS:
            return

        self.seen_ways += 1
        if self.seen_ways % 200000 == 0:
            print(
                "    ...%d drog przejrzanych, %d korytarzy, %.0fs"
                % (self.seen_ways, self.kept, time.time() - self.t0),
                flush=True,
            )

        try:
            coords = [(n.lat, n.lon) for n in w.nodes if n.location.valid()]
        except osmium.InvalidLocationError:
            return
        if len(coords) < 3:
            return

        # Zamkniete petle (parkingi, ronda bez tagu) psuja miare beeline.
        if haversine(coords[0], coords[-1]) < 1.0:
            return

        wins = windows(coords, self.opts.window)
        run = None  # scalany ciag kolejnych kretych okien

        for (i, j, length) in wins:
            if length < self.opts.window * 0.5:
                curvy = False
                c = 1.0
            else:
                c = curvature_of(coords, i, j, length)
                curvy = c <= self.opts.max_sinuosity
            if curvy:
                if run is None:
                    run = {"i": i, "j": j, "len": 0.0, "wsum": 0.0}
                run["j"] = j
                run["len"] += length
                run["wsum"] += c * length
            elif run is not None:
                self._emit(w, coords, run)
                run = None
        if run is not None:
            self._emit(w, coords, run)

    def _emit(self, w, coords, run):
        if run["len"] < self.opts.min_length:
            return
        pts = coords[run["i"]: run["j"] + 1]
        if len(pts) < 2:
            return
        self.kept += 1
        t = w.tags
        self.sink(
            {
                "way_id": w.id,
                "name": t.get("name"),
                "ref": t.get("ref"),
                "road_class": t.get("highway"),
                "surface": t.get("surface"),
                "length_m": round(run["len"], 1),
                "curvature": round(run["wsum"] / run["len"], 4),
                "beeline_ratio": round(curvature_of(pts, 0, len(pts) - 1, run["len"]), 4),
                "points": pts,
            }
        )


SCHEMA = """
PRAGMA journal_mode=OFF;
PRAGMA synchronous=OFF;

CREATE TABLE corridors (
  id            INTEGER PRIMARY KEY,
  way_id        INTEGER NOT NULL,
  name          TEXT,
  ref           TEXT,
  road_class    TEXT,
  surface       TEXT,
  length_m      REAL NOT NULL,
  curvature     REAL NOT NULL,   -- srednia wazona dlugoscia okien, 0..1, nizej = krecej
  beeline_ratio REAL NOT NULL,   -- to samo liczone dla calego korytarza
  mid_lat       REAL NOT NULL,
  mid_lon       REAL NOT NULL,
  geometry      TEXT NOT NULL    -- GeoJSON LineString
);

-- R-tree: zapytanie "krete korytarze w promieniu 15 km od punktu okregu"
-- musi byc tanie, bo generator petli robi je kilkadziesiat razy na zadanie.
CREATE VIRTUAL TABLE corridors_rtree USING rtree(
  id, min_lon, max_lon, min_lat, max_lat
);

CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
"""


def main():
    ap = argparse.ArgumentParser(
        description="Indeks korytarzy kretych (OSM PBF -> SQLite + R-tree).",
    )
    ap.add_argument("--input", required=True, help="plik .osm.pbf")
    ap.add_argument("--output", required=True, help="wynikowy .sqlite")
    ap.add_argument(
        "--max-sinuosity", type=float, default=0.92,
        help="prog curvature; odcinek trafia do bazy gdy <= prog (domyslnie 0.92)",
    )
    ap.add_argument("--min-length", type=float, default=300, help="minimalna dlugosc korytarza w metrach")
    ap.add_argument("--window", type=float, default=250, help="dlugosc okna pomiarowego w metrach")
    ap.add_argument("--include-major", action="store_true", help="dorzuc motorway/trunk")
    ap.add_argument("--geojson", help="opcjonalnie: zrzuc tez GeoJSONL (do kafli 'mapy kretosci')")
    ap.add_argument(
        "--no-geometry", action="store_true",
        help="nie zapisuj kolumny geometry (baza mobilna; telefon uzywa tylko srodka korytarza)",
    )
    ap.add_argument("--index", default="flex_mem",
                    help="indeks lokalizacji pyosmium (flex_mem | sparse_file_array,plik)")
    opts = ap.parse_args()

    if not os.path.exists(opts.input):
        sys.exit("Nie ma pliku wejsciowego: %s" % opts.input)
    if not (0 < opts.max_sinuosity <= 1):
        sys.exit("--max-sinuosity musi byc w (0, 1]")

    if os.path.exists(opts.output):
        os.remove(opts.output)
    db = sqlite3.connect(opts.output)
    db.executescript(SCHEMA)

    gj = open(opts.geojson, "w") if opts.geojson else None
    batch = []
    rtree_batch = []
    counter = {"n": 0}

    def flush():
        if batch:
            db.executemany(
                "INSERT INTO corridors (id, way_id, name, ref, road_class, surface,"
                " length_m, curvature, beeline_ratio, mid_lat, mid_lon, geometry)"
                " VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
                batch,
            )
            db.executemany("INSERT INTO corridors_rtree VALUES (?,?,?,?,?)", rtree_batch)
            db.commit()
            del batch[:]
            del rtree_batch[:]

    def sink(rec):
        counter["n"] += 1
        cid = counter["n"]
        pts = rec["points"]
        lats = [p[0] for p in pts]
        lons = [p[1] for p in pts]
        mid = pts[len(pts) // 2]
        geom = json.dumps(
            {"type": "LineString", "coordinates": [[round(p[1], 6), round(p[0], 6)] for p in pts]},
            separators=(",", ":"),
        )
        # Baza mobilna nie potrzebuje przebiegu korytarza: aplikacja snapuje do
        # jego SRODKA (mid_lat/mid_lon), a warstwe wizualna rysuja kafle PMTiles.
        # Kolumna zostaje w schemacie (NOT NULL), zeby corridor_server.py i
        # zapytania dzialaly na obu wersjach bazy bez rozgalezien.
        batch.append(
            (
                cid, rec["way_id"], rec["name"], rec["ref"], rec["road_class"], rec["surface"],
                rec["length_m"], rec["curvature"], rec["beeline_ratio"], mid[0], mid[1],
                "" if opts.no_geometry else geom,
            )
        )
        rtree_batch.append((cid, min(lons), max(lons), min(lats), max(lats)))
        if gj is not None:
            gj.write(
                json.dumps(
                    {
                        "type": "Feature",
                        "geometry": json.loads(geom),
                        "properties": {
                            "curvature": rec["curvature"],
                            "length_m": rec["length_m"],
                            "road_class": rec["road_class"],
                            "surface": rec["surface"],
                            "name": rec["name"],
                        },
                    },
                    separators=(",", ":"),
                    ensure_ascii=False,
                )
                + "\n"
            )
        if len(batch) >= 5000:
            flush()

    print("==> Skanuje %s (prog curvature <= %.2f, okno %dm, min %dm)"
          % (opts.input, opts.max_sinuosity, opts.window, opts.min_length), flush=True)
    h = CurvatureHandler(opts, sink)
    h.apply_file(opts.input, locations=True, idx=opts.index)
    flush()

    db.execute("CREATE INDEX idx_corridors_curvature ON corridors(curvature)")
    db.execute("CREATE INDEX idx_corridors_length ON corridors(length_m)")
    db.executemany(
        "INSERT INTO meta (key, value) VALUES (?, ?)",
        [
            ("source", os.path.basename(opts.input)),
            ("generated_at", time.strftime("%Y-%m-%dT%H:%M:%S%z")),
            ("max_sinuosity", str(opts.max_sinuosity)),
            ("min_length_m", str(opts.min_length)),
            ("window_m", str(opts.window)),
            ("corridors", str(counter["n"])),
            ("attribution", "(c) OpenStreetMap contributors, ODbL"),
            ("schema_version", "1"),
        ],
    )
    db.commit()
    db.execute("VACUUM")
    db.close()
    if gj is not None:
        gj.close()

    size = os.path.getsize(opts.output) / 1e6
    print("==> %d korytarzy, %.1f MB, %.0fs" % (counter["n"], size, time.time() - h.t0))
    if counter["n"] == 0:
        print("    UWAGA: zero wynikow. Podnies --max-sinuosity albo obniz --min-length.")


if __name__ == "__main__":
    main()
