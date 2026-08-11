#!/usr/bin/env python3
"""Serwer POI — HTTP nad `poi.sqlite`.

Zrodlo WSPOLRZEDNYCH dla warstwy AI. Model jezykowy nigdy ich nie podaje:
dostaje kandydatow stad i co najwyzej ustala kolejnosc (ARCHITECTURE.md ->
„Warstwa AI"). Baza powstaje w `poi_to_sqlite.py` i wazy kilkaset MB, wiec
zostaje na instancji — telefon pyta o okolice punktu.

Endpointy:

    GET /poi?lat=50.86&lon=20.63&r=40000&categories=zamek,widok&limit=40

    -> {"poi": [{"id": 1, "category": "zamek", "name": "Chęciny",
                 "lat": 50.8, "lon": 20.4, "distance_m": 21400.0,
                 "tags": {...}}, ...],
        "attribution": "© OpenStreetMap contributors, ODbL"}

    GET /poi/categories  -> {"categories": {"zamek": 128, ...}}

Swiadomie bez frameworka — `sqlite3` i `http.server` z biblioteki
standardowej, dokladnie jak `corridor_server.py`. Ta sama usluga chodzi
na golym `python:alpine`.

Licencja: Apache-2.0. Dane wynikowe: ODbL (© OpenStreetMap contributors).
"""

import argparse
import json
import os
import sqlite3
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

# Geometria jest ta sama, co przy korytarzach — drugi raz jej nie piszemy.
from corridor_server import bbox, haversine

ATTRIBUTION = "© OpenStreetMap contributors, ODbL"

# Sufit promienia. Kandydaci na POI dalej niz 150 km od punktu nie sa
# juz "po drodze" przy zadnym sensownym dystansie dziennym.
MAX_RADIUS_M = 150000

# Twardy sufit na liczbe POI w odpowiedzi. Warstwa AI prosi o kilkanascie;
# reszta to material na filtr po stronie klienta, nie na transfer.
MAX_POI = 200


class Poi:
    """Dostep do bazy. Polaczenie per watek — sqlite3 nie lubi dzielenia
    jednego uchwytu miedzy watki, a serwer jest wielowatkowy."""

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

    def near(self, lat, lon, radius_m, categories, limit, named_only=True):
        min_lat, max_lat, min_lon, max_lon = bbox(lat, lon, radius_m)
        sql = [
            """
            SELECT p.id, p.category, p.name, p.lat, p.lon, p.elevation, p.tags
              FROM poi_rtree r
              JOIN poi p ON p.id = r.id
             WHERE r.max_lat >= ? AND r.min_lat <= ?
               AND r.max_lon >= ? AND r.min_lon <= ?
            """
        ]
        args = [min_lat, max_lat, min_lon, max_lon]
        if categories:
            sql.append(" AND p.category IN (%s)" % ",".join("?" * len(categories)))
            args.extend(categories)
        if named_only:
            # POI bez nazwy nie da sie zapowiedziec ani opisac. Jako punkt
            # na trasie jest bezuzyteczny, a w wyniku tylko rozpycha limit.
            sql.append(" AND p.name IS NOT NULL AND p.name <> ''")

        rows = self.db.execute("".join(sql), args).fetchall()

        hits = []
        for row in rows:
            d = haversine(lat, lon, row["lat"], row["lon"])
            if d <= radius_m:
                hits.append((d, row))
        # Najblizej najpierw: kolejnosc na trasie ustala dopiero klient,
        # a przyciecie do limitu ma zostawiac to, co realnie po drodze.
        hits.sort(key=lambda h: h[0])

        out = []
        for d, row in hits[:limit]:
            try:
                tags = json.loads(row["tags"]) if row["tags"] else {}
            except (TypeError, ValueError):
                tags = {}
            out.append(
                {
                    "id": row["id"],
                    "category": row["category"],
                    "name": row["name"],
                    "lat": round(row["lat"], 6),
                    "lon": round(row["lon"], 6),
                    "elevation": row["elevation"],
                    "distance_m": round(d, 1),
                    "tags": tags,
                }
            )
        return out

    def categories(self):
        rows = self.db.execute(
            "SELECT category, count(*) AS n FROM poi GROUP BY category ORDER BY n DESC"
        )
        return {r["category"]: r["n"] for r in rows}

    def stats(self):
        row = self.db.execute("SELECT count(*) AS n FROM poi").fetchone()
        meta = {
            r["key"]: r["value"] for r in self.db.execute("SELECT key, value FROM meta")
        }
        return {"poi": row["n"], "meta": meta}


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


def _categories(params):
    raw = params.get("categories", [None])[0]
    if not raw:
        return []
    # Nieznana kategoria nie jest bledem: model jezykowy potrafi wymyslic
    # "zamki_krzyzackie", a to ma dac pusty wynik, nie 400 w polowie planowania.
    return [c.strip() for c in raw.split(",") if c.strip()]


def make_handler(poi):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        server_version = "moto-router-poi"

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
            if url.path in ("/health", "/poi/health"):
                self._send(200, poi.stats())
                return
            if url.path in ("/poi/categories", "/poi/categories/"):
                self._send(200, {"categories": poi.categories()})
                return
            if url.path not in ("/poi", "/poi/"):
                self._send(404, {"error": "nieznana sciezka"})
                return

            params = parse_qs(url.query)
            try:
                lat = _number(params, "lat", None, -90, 90)
                lon = _number(params, "lon", None, -180, 180)
                if lat is None or lon is None:
                    raise ValueError("wymagane parametry: lat, lon")
                radius = _number(params, "r", 40000, 1, MAX_RADIUS_M)
                limit = int(_number(params, "limit", 40, 1, MAX_POI))
            except ValueError as e:
                self._send(400, {"error": str(e)})
                return

            found = poi.near(lat, lon, radius, _categories(params), limit)
            # Atrybucja jedzie z kazda odpowiedzia, nie z dokumentacja:
            # POI trafiaja na mape i do GPX-a, a ODbL wymaga jej wszedzie.
            self._send(200, {"poi": found, "attribution": ATTRIBUTION})

        def log_message(self, fmt, *args):
            # Zapytanie o POI zdradza, dokad ktos jedzie. Instancja domowa
            # nie ma powodu tego zbierac — tak samo jak przy korytarzach.
            pass

    return Handler


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--db",
        default=os.environ.get("POI_DB"),
        help="plik poi.sqlite (albo POI_DB)",
    )
    ap.add_argument(
        "--wait",
        action="store_true",
        help="czekaj na plik bazy zamiast konczyc bledem",
    )
    ap.add_argument("--host", default=os.environ.get("POI_HOST", "0.0.0.0"))
    ap.add_argument("--port", type=int, default=int(os.environ.get("POI_PORT", "8082")))
    opts = ap.parse_args(argv)

    if not opts.db:
        sys.exit("podaj --db albo POI_DB")
    while not os.path.exists(opts.db):
        if not opts.wait:
            sys.exit("nie ma pliku %s — odpal najpierw scripts/build-data.sh" % opts.db)
        print("czekam na %s (build-data.sh jeszcze nie zbudowal bazy)" % opts.db, flush=True)
        time.sleep(30)

    poi = Poi(opts.db)
    stats = poi.stats()
    print("==> POI: %d rekordow z %s" % (stats["poi"], opts.db), flush=True)
    server = ThreadingHTTPServer((opts.host, opts.port), make_handler(poi))
    print("==> nasluchuje na %s:%d" % (opts.host, opts.port), flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
