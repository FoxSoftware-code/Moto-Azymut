#!/usr/bin/env python3
"""Serwer krętych korytarzy — HTTP nad `curvy_corridors_<region>.sqlite`.

Generator pętli w aplikacji snapuje punkty okręgu do **środka krętego
korytarza**, a nie do najbliższej drogi (ARCHITECTURE.md → „Trasa pętlowa",
punkt 3). Baza powstaje w preprocessingu i siedzi po stronie instancji —
telefon nie ma jej u siebie, więc pyta o nią tędy.

Endpoint:

    GET /corridors?lat=50.86&lon=20.63&r=15000&limit=5&max_curvature=0.92

    -> {"corridors": [{"id": 1, "curvature": 0.71, "length_m": 1840.0,
                       "lat": 50.9, "lon": 20.7, "name": "...",
                       "road_class": "tertiary", "surface": "asphalt"}, ...]}

Świadomie bez frameworka: `sqlite3` i `http.server` z biblioteki
standardowej. Dzięki temu usługa chodzi na gołym `python:3-alpine`, bez
budowania obrazu i bez pilnowania kolejnego drzewka zależności — a robi
jedno zapytanie po R-tree.

Licencja: Apache-2.0. Dane wynikowe: ODbL (© OpenStreetMap contributors).
"""

import argparse
import json
import math
import os
import sqlite3
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

EARTH_R = 6371008.8

# Twardy sufit na liczbe zwracanych rekordow. Generator prosi o piec;
# limit chroni instancje przed "limit=100000" z ciekawosci.
MAX_LIMIT = 100

# Sufit promienia. Snap ponad 50 km od punktu okregu i tak dawalby trase,
# ktora z zalozonym ksztaltem nie ma juz nic wspolnego.
MAX_RADIUS_M = 50000


def haversine(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lon2 - lon1)
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_R * math.asin(math.sqrt(h))


def bbox(lat, lon, radius_m):
    """Prostokat otaczajacy okrag. R-tree odsiewa gruby material, dokladny
    dystans liczymy juz tylko dla trafien."""
    dlat = radius_m / 111320.0
    # Na biegunie cos(lat) -> 0 i szerokosc okna leci do nieskonczonosci.
    # Nikt tam nie jezdzi motocyklem, ale dzielenie przez zero i tak boli.
    scale = max(math.cos(math.radians(lat)), 0.01)
    dlon = radius_m / (111320.0 * scale)
    return (lat - dlat, lat + dlat, lon - dlon, lon + dlon)


class Corridors:
    """Dostęp do bazy. Połączenie per wątek — sqlite3 nie lubi dzielenia
    jednego uchwytu między wątki, a serwer jest wielowątkowy."""

    def __init__(self, path):
        self.path = path
        self._local = threading.local()

    @property
    def db(self):
        conn = getattr(self._local, "conn", None)
        if conn is None:
            # Tylko do odczytu: pipeline moze podmienic plik pod spodem,
            # ale serwer nie ma prawa go tknac.
            conn = sqlite3.connect(
                "file:%s?mode=ro" % self.path, uri=True, check_same_thread=False
            )
            conn.row_factory = sqlite3.Row
            self._local.conn = conn
        return conn

    def near(self, lat, lon, radius_m, limit, max_curvature):
        min_lat, max_lat, min_lon, max_lon = bbox(lat, lon, radius_m)
        rows = self.db.execute(
            """
            SELECT c.id, c.curvature, c.length_m, c.mid_lat, c.mid_lon,
                   c.name, c.road_class, c.surface
              FROM corridors_rtree r
              JOIN corridors c ON c.id = r.id
             WHERE r.max_lat >= ? AND r.min_lat <= ?
               AND r.max_lon >= ? AND r.min_lon <= ?
               AND c.curvature <= ?
            """,
            (min_lat, max_lat, min_lon, max_lon, max_curvature),
        ).fetchall()

        hits = []
        for row in rows:
            d = haversine(lat, lon, row["mid_lat"], row["mid_lon"])
            if d <= radius_m:
                hits.append((row["curvature"], d, row))
        # Ta sama kolejnosc, co w InMemoryCorridorSource w rdzeniu:
        # najpierw kretosc, przy remisie blizej. Odwrotnie zawsze wygrywaloby
        # osiedle pod domem zamiast drogi w gorach.
        hits.sort(key=lambda h: (h[0], h[1]))

        return [
            {
                "id": row["id"],
                "curvature": round(row["curvature"], 4),
                "length_m": round(row["length_m"], 1),
                "lat": round(row["mid_lat"], 6),
                "lon": round(row["mid_lon"], 6),
                "name": row["name"],
                "road_class": row["road_class"],
                "surface": row["surface"],
            }
            for _, _, row in hits[:limit]
        ]

    def stats(self):
        row = self.db.execute("SELECT count(*) AS n FROM corridors").fetchone()
        meta = {
            r["key"]: r["value"] for r in self.db.execute("SELECT key, value FROM meta")
        }
        return {"corridors": row["n"], "meta": meta}


def _number(params, key, default, lo, hi):
    raw = params.get(key, [None])[0]
    if raw is None:
        return default
    try:
        value = float(raw)
    except ValueError:
        raise ValueError("%s: oczekiwano liczby" % key) from None
    if not lo <= value <= hi:
        raise ValueError("%s poza zakresem <%g, %g>" % (key, lo, hi))
    return value


def make_handler(corridors):
    class Handler(BaseHTTPRequestHandler):
        # Wersja protokolu z Content-Length pozwala na keep-alive.
        # Generator petli robi kilkanascie zapytan pod rzad.
        protocol_version = "HTTP/1.1"
        server_version = "moto-router-corridors"

        def _send(self, status, payload):
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):  # noqa: N802 (nazwa narzucona przez http.server)
            url = urlparse(self.path)
            if url.path in ("/health", "/corridors/health"):
                self._send(200, corridors.stats())
                return
            if url.path not in ("/corridors", "/corridors/"):
                self._send(404, {"error": "nieznana sciezka"})
                return

            params = parse_qs(url.query)
            try:
                lat = _number(params, "lat", None, -90, 90)
                lon = _number(params, "lon", None, -180, 180)
                if lat is None or lon is None:
                    raise ValueError("wymagane parametry: lat, lon")
                radius = _number(params, "r", 15000, 1, MAX_RADIUS_M)
                limit = int(_number(params, "limit", 5, 1, MAX_LIMIT))
                max_curvature = _number(params, "max_curvature", 0.92, 0.01, 1.0)
            except ValueError as e:
                self._send(400, {"error": str(e)})
                return

            self._send(200, {"corridors": corridors.near(lat, lon, radius, limit, max_curvature)})

        def log_message(self, fmt, *args):
            # Domyslny log sypie adresem klienta do stderr przy kazdym
            # zapytaniu. Instancja domowa nie ma powodu tego zbierac.
            pass

    return Handler


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--db",
        default=os.environ.get("CORRIDORS_DB"),
        help="plik curvy_corridors_<region>.sqlite (albo CORRIDORS_DB)",
    )
    ap.add_argument(
        "--wait",
        action="store_true",
        help="czekaj na plik bazy zamiast konczyc bledem "
        "(kontener startuje, zanim pipeline zdazy ja zbudowac)",
    )
    ap.add_argument("--host", default=os.environ.get("CORRIDORS_HOST", "0.0.0.0"))
    ap.add_argument("--port", type=int, default=int(os.environ.get("CORRIDORS_PORT", "8081")))
    opts = ap.parse_args(argv)

    if not opts.db:
        sys.exit("podaj --db albo CORRIDORS_DB")
    while not os.path.exists(opts.db):
        if not opts.wait:
            sys.exit("nie ma pliku %s — odpal najpierw scripts/build-data.sh" % opts.db)
        # Restart-petla kontenera zasypalaby logi co sekunde. Lepiej
        # poczekac: pipeline chodzi z crona i plik pojawi sie sam.
        print("czekam na %s (build-data.sh jeszcze nie zbudowal bazy)" % opts.db, flush=True)
        time.sleep(30)

    corridors = Corridors(opts.db)
    stats = corridors.stats()
    print(
        "==> korytarze: %d rekordow z %s" % (stats["corridors"], opts.db),
        flush=True,
    )
    server = ThreadingHTTPServer((opts.host, opts.port), make_handler(corridors))
    print("==> nasluchuje na %s:%d" % (opts.host, opts.port), flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
