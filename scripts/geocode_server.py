#!/usr/bin/env python3
"""Serwer geokodera — HTTP nad `geocode_<region>.sqlite`.

Odpowiada w ksztalcie Photona (GeoJSON `FeatureCollection` z wlasciwosciami
`name`, `street`, `city`, `state`, `country`, `osm_value`), bo tego wlasnie
oczekuje `PhotonGeocoder` w rdzeniu aplikacji. Dzieki temu instancja moze
podac /geocode z lokalnego indeksu albo z prawdziwego Photona (profil
„full") - telefon nie widzi roznicy.

Powod istnienia: zrzuty Photona sa publikowane per kontynent (Europa to
12.9 GB zrzutu i kilkadziesiat GB indeksu po imporcie), a instancja rozwozi
jeden region. Indeks z `geocode_index.py` wazy kilka MB.

Endpointy:

    GET /geocode?q=checiny&limit=8&lat=50.86&lon=20.63

    -> {"type": "FeatureCollection",
        "features": [{"type": "Feature",
                      "geometry": {"type": "Point", "coordinates": [20.46, 50.79]},
                      "properties": {"name": "Chęciny", "city": null,
                                     "state": "świętokrzyskie", "country": "Polska",
                                     "osm_key": "place", "osm_value": "town"}}],
        "attribution": "© OpenStreetMap contributors, ODbL"}

    GET /geocode/near?lat=50.86&lon=20.63&radius=15000&limit=12&max_rank=3

    -> ten sam ksztalt, ale bez `q`: miejscowosci w promieniu, od najblizszej.
       Wlasciwosci nosza dodatkowo `rank` (0 miasto ... 4 przysiolek)
       i `population`. Uzywa tego planer petli w trybie „przez miejscowosci";
       goly Photon takiego zapytania nie ma i aplikacja to przezywa.

    GET /geocode/health -> {"places": 23655, "meta": {...}}

Swiadomie bez frameworka — `sqlite3` i `http.server` z biblioteki
standardowej, dokladnie jak `corridor_server.py` i `poi_server.py`.

Licencja: Apache-2.0. Dane wynikowe: ODbL (© OpenStreetMap contributors).
"""

import argparse
import difflib
import json
import math
import os
import sqlite3
import sys
import threading
import time
import unicodedata
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

ATTRIBUTION = "© OpenStreetMap contributors, ODbL"

# Sufit wynikow. Lista podpowiedzi w plannerze ma kilka pozycji; reszta to
# transfer bez odbiorcy.
MAX_LIMIT = 25

# Ile kandydatow ciagniemy z FTS przed sortowaniem. Musi byc wyraznie
# wiecej niz limit, bo o kolejnosci decyduje dopiero ranking ponizej.
CANDIDATES = 300


def fold(text):
    """Bez ogonkow i bez wielkosci liter — „checiny" ma rownac sie
    „Chęciny". FTS5 robi to samo swoim tokenizerem, ale ranking liczymy
    tutaj i musi widziec te same napisy."""
    if not text:
        return ""
    stripped = unicodedata.normalize("NFKD", text)
    return "".join(c for c in stripped if not unicodedata.combining(c)).lower().strip()


def tokens(query):
    out = []
    for raw in fold(query).replace(",", " ").split():
        cleaned = "".join(c for c in raw if c.isalnum())
        if cleaned:
            out.append(cleaned)
    return out


def fts_query(toks):
    """Ostatni token dostaje `*`: uzytkownik jeszcze pisze. Kazdy token
    moze trafic w nazwe ALBO w miejscowosc, wiec „sienkiewicza kielce"
    znajduje ulice w Kielcach, a nie nic."""
    parts = []
    for i, tok in enumerate(toks):
        star = "*" if i == len(toks) - 1 else ""
        parts.append('(name:"%s"%s OR city:"%s"%s)' % (tok, star, tok, star))
    return " AND ".join(parts)


# Ile pierwszych znakow tokena musi sie zgadzac, zeby wpis w ogole trafil
# pod ocene podobienstwa. Literowka siedzi zwykle dalej niz na trzeciej
# pozycji („kielcy", „checniy"), a krotszy prefiks wciagalby pol bazy.
FUZZY_PREFIX = 3

# Prog podobienstwa nazwy do zapytania. Nizej zaczynaja wchodzic slowa,
# ktore z zapytaniem nie maja nic wspolnego poza pierwsza sylaba.
FUZZY_RATIO = 0.72


def fuzzy_query(toks):
    """Zapytanie ratunkowe: kazdy token skrocony do prefiksu i z gwiazdka.

    Odpalane WYLACZNIE wtedy, gdy dokladne nie znalazlo nic. FTS5 nie ma
    odleglosci edycyjnej, a `spellfix1` nie wchodzi w sklad sqlite3
    z Pythona - wiec prefiks wyciaga kandydatow, a o kolejnosci decyduje
    dopiero podobienstwo liczone w `_fuzzy_ratio`.
    """
    parts = []
    for tok in toks:
        prefix = tok[:FUZZY_PREFIX]
        parts.append('(name:"%s"* OR city:"%s"*)' % (prefix, prefix))
    return " AND ".join(parts)


def _fuzzy_ratio(name, folded):
    """Podobienstwo nazwy do calego zapytania, 0..1.

    `difflib` jest w bibliotece standardowej i liczy to na kilkuset
    kandydatach w ulamku milisekundy - a wyszukiwarka i tak dziala po
    zapytaniu, ktore nic nie znalazlo, wiec nie ma czego spowalniac.
    """
    return difflib.SequenceMatcher(None, name, folded).ratio()


def haversine(lat1, lon1, lat2, lon2):
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


class Places:
    """Dostep do bazy. Polaczenie per watek — sqlite3 nie lubi dzielenia
    jednego uchwytu miedzy watki, a serwer jest wielowatkowy."""

    def __init__(self, path):
        self.path = path
        self._local = threading.local()
        self.meta = {r["key"]: r["value"] for r in self.db.execute("SELECT key, value FROM meta")}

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

    def _match(self, expression):
        """Kandydaci z FTS. Blad skladni FTS5 (np. same znaki specjalne)
        to pusty wynik, nie 500 w srodku wyjazdu."""
        try:
            return self.db.execute(
                """
                SELECT p.* FROM place_fts f JOIN place p ON p.id = f.rowid
                 WHERE place_fts MATCH ? LIMIT ?
                """,
                (expression, CANDIDATES),
            ).fetchall()
        except sqlite3.OperationalError:
            return []

    def search(self, query, near=None, limit=8):
        toks = tokens(query)
        if not toks:
            return []
        rows = self._match(fts_query(toks))

        folded = " ".join(toks)

        # Dopiero gdy dokladne zapytanie nie znalazlo NIC, probujemy
        # literowki. Kolejnosc jest istotna: fuzzy nigdy nie ma prawa
        # wypchnac trafienia dokladnego, a przy pustym wyniku nie ma
        # czego psuc.
        fuzzy = {}
        if not rows:
            for row in self._match(fuzzy_query(toks)):
                ratio = _fuzzy_ratio(fold(row["name"]), folded)
                if ratio >= FUZZY_RATIO:
                    fuzzy[row["id"]] = ratio
                    rows.append(row)

        scored = [(self._score(row, toks, folded, near, fuzzy.get(row["id"])), row)
                  for row in rows]
        scored.sort(key=lambda s: s[0])

        # Dwa rodzaje powtorzen na jednej liscie podpowiedzi:
        #
        #  * ten sam obiekt bywa w OSM i miejscowoscia, i droga o tej samej
        #    nazwie („Swiety Krzyz") - stad klucz po nazwie i pozycji
        #    z dokladnoscia ~1 km, niezaleznie od rodzaju. Wygrywa ten,
        #    ktory wyzej w rankingu, czyli zwykle miejscowosc;
        #  * OSM tnie ulice na odcinki, a indeks skleja je tylko w obrebie
        #    komorki ~5 km - stad drugi klucz, po nazwie ulicy w
        #    miejscowosci (a poza miejscowoscia - w komorce ~10 km).
        out, seen = [], set()
        for _, row in scored:
            name, city = fold(row["name"]), fold(row["city"])
            # ~1 km i ~10 km. Bez pozycji w kluczu deduplikacja sklejalaby
            # dwie rozne „Nowe Wsie" oddalone o 100 km w jeden wynik.
            keys = [(name, city, round(row["lat"], 2), round(row["lon"], 2))]
            if row["kind"] == "street":
                keys.append(
                    ("street", name, city or (round(row["lat"], 1), round(row["lon"], 1)))
                )
            if any(k in seen for k in keys):
                continue
            seen.update(keys)
            out.append(row)
            if len(out) >= limit:
                break
        return out

    def _score(self, row, toks, folded, near, fuzzy=None):
        """Mniej = wyzej. Kolejno: jak dobrze trafia w nazwe, jak wazny
        jest obiekt, jak daleko od kierowcy.

        `fuzzy` to podobienstwo (0..1) dla wpisu, ktory przeszedl dopiero
        przez zapytanie ratunkowe - albo `None` dla trafienia dokladnego.
        """
        name = fold(row["name"])
        if fuzzy is not None:
            # Wlasny, najgorszy tier. Wpis, ktory pasuje tylko po
            # poprawieniu literowki, stoi ZA kazdym dokladnym - nawet za
            # takim, ktory trafil wylacznie przez miejscowosc.
            tier = 4
        elif name == folded:
            tier = 0
        elif name.startswith(folded):
            tier = 1
        elif all(tok in name for tok in toks):
            tier = 2
        else:
            # Trafienie tylko przez miejscowosc — „Kielce" nie ma zwracac
            # najpierw wszystkiego, co w Kielcach.
            tier = 3

        score = tier * 100.0 + row["rank"]

        if fuzzy is not None:
            # Wewnatrz tieru literowek o kolejnosci decyduje podobienstwo,
            # a nie waga obiektu: kto pomylil litere w nazwie wsi, chce tej
            # wsi, a nie miasta o podobnym poczatku.
            score -= fuzzy * 10.0

        population = row["population"] or 0
        if population > 0:
            # Wieksza miejscowosc wyzej przy remisie nazw: „Nowa Wies"
            # jest w kazdej gminie.
            score -= min(math.log10(population), 4.0)

        if near is not None:
            # Dystans wazy, ale nie przebija dopasowania nazwy: 25 km to
            # jeden punkt, i to z sufitem, zeby cel po drugiej stronie
            # regionu nie wypadl z listy.
            d = haversine(near[0], near[1], row["lat"], row["lon"])
            score += min(d / 25000.0, 12.0)
        return score

    def near(self, lat, lon, radius_m, limit=12, max_rank=3):
        """Miejscowosci w promieniu, od najblizszej.

        Po co: planer petli obsadza punkty na okregu miejscowosciami, a nie
        tylko krętymi korytarzami — „przez Checiny, Bodzentyn i Lagow" jest
        dla wiekszosci ludzi lepszym opisem wycieczki niz nazwy drog.

        Tylko `kind='place'`: ulice i POI nie sa celem podrozy, a w bazie
        jest ich o rzedy wielkosci wiecej. `max_rank` odcina drobnice —
        0 to miasto, 2 wies, 4 przysiolek.

        Filtr idzie po prostokacie (tanio, korzysta z indeksu), a dokladny
        promien liczymy juz w Pythonie na kilkudziesieciu wierszach.
        """
        dlat = radius_m / 111320.0
        # Na 50 rownolezniku stopien dlugosci to ~71 km, wiec bez cosinusa
        # prostokat bylby o polowe za waski.
        cos_lat = max(math.cos(math.radians(lat)), 0.01)
        dlon = dlat / cos_lat
        rows = self.db.execute(
            "SELECT * FROM place WHERE kind = 'place' AND rank <= ?"
            " AND lat BETWEEN ? AND ? AND lon BETWEEN ? AND ?"
            " ORDER BY rank LIMIT ?",
            (max_rank, lat - dlat, lat + dlat, lon - dlon, lon + dlon,
             CANDIDATES),
        ).fetchall()

        out = []
        for row in rows:
            dy = (row["lat"] - lat) * 111320.0
            dx = (row["lon"] - lon) * 111320.0 * cos_lat
            dist = math.hypot(dx, dy)
            if dist <= radius_m:
                out.append((dist, row))
        out.sort(key=lambda pair: pair[0])
        return [row for _dist, row in out[:limit]]

    def feature(self, row):
        return {
            "type": "Feature",
            "geometry": {
                "type": "Point",
                "coordinates": [round(row["lon"], 6), round(row["lat"], 6)],
            },
            "properties": {
                # `street` zamiast `name` dla drog: klient sklada z tego
                # etykiete razem z numerem domu, ktorego tu nie mamy.
                "name": row["name"] if row["kind"] != "street" else None,
                "street": row["name"] if row["kind"] == "street" else None,
                "city": row["city"],
                "state": self.meta.get("state") or None,
                "country": self.meta.get("country") or None,
                "osm_type": row["osm_type"],
                "osm_id": row["osm_id"],
                "osm_key": row["osm_key"],
                "osm_value": row["osm_value"],
                "type": row["kind"],
                # Poza ksztaltem Photona, dla planera petli: waga miejsca
                # decyduje o tym, czy trasa idzie przez miasteczka, czy
                # przez samotne zagrody.
                "rank": row["rank"],
                "population": row["population"],
            },
        }

    def stats(self):
        row = self.db.execute("SELECT count(*) AS n FROM place").fetchone()
        return {"places": row["n"], "meta": self.meta}


def _near(places, params):
    """Odpowiedz `/geocode/near` w ksztalcie Photona.

    Bledne parametry zwracaja pusta kolekcje, a nie 400: to zapytanie
    obsluguje planer petli w tle, a nie czlowiek piszacy w pole. Pusta
    lista jest dla niego poprawna odpowiedzia („nic tu nie ma"), 400
    wywrocilby generowanie calej petli.
    """
    try:
        lat = _number(params, "lat", None, -90, 90)
        lon = _number(params, "lon", None, -180, 180)
        radius = _number(params, "radius", 15000, 100, 100000)
        limit = int(_number(params, "limit", 12, 1, MAX_LIMIT))
        max_rank = int(_number(params, "max_rank", 3, 0, 9))
    except ValueError:
        lat = lon = None
    found = []
    if lat is not None and lon is not None:
        found = places.near(lat, lon, radius, limit=limit, max_rank=max_rank)
    return {
        "type": "FeatureCollection",
        "features": [places.feature(row) for row in found],
        "attribution": ATTRIBUTION,
    }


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


def make_handler(places):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        server_version = "moto-azymut-geocode"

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
            if url.path in ("/health", "/geocode/health"):
                self._send(200, places.stats())
                return
            if url.path in ("/geocode/near", "/near"):
                self._send(200, _near(places, parse_qs(url.query)))
                return
            if url.path not in ("/geocode", "/geocode/", "/api", "/api/"):
                self._send(404, {"error": "nieznana sciezka"})
                return

            params = parse_qs(url.query)
            query = (params.get("q", [""])[0] or "").strip()
            try:
                limit = int(_number(params, "limit", 8, 1, MAX_LIMIT))
                lat = _number(params, "lat", None, -90, 90)
                lon = _number(params, "lon", None, -180, 180)
            except ValueError as e:
                self._send(400, {"error": str(e)})
                return

            # Puste zapytanie to nie blad: pole wyszukiwania jest puste,
            # zanim ktos zacznie pisac.
            near = (lat, lon) if lat is not None and lon is not None else None
            found = places.search(query, near=near, limit=limit) if query else []
            self._send(
                200,
                {
                    "type": "FeatureCollection",
                    "features": [places.feature(row) for row in found],
                    # Atrybucja jedzie z kazda odpowiedzia, nie z dokumentacja:
                    # wynik laduje na mapie i w GPX-ie, a ODbL wymaga jej wszedzie.
                    "attribution": ATTRIBUTION,
                },
            )

        def log_message(self, fmt, *args):
            # Wpisane zapytanie zdradza, dokad ktos jedzie. Instancja domowa
            # nie ma powodu tego zbierac — tak samo jak przy korytarzach.
            pass

    return Handler


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument(
        "--db",
        default=os.environ.get("GEOCODE_DB"),
        help="plik geocode_<region>.sqlite (albo GEOCODE_DB)",
    )
    ap.add_argument(
        "--wait",
        action="store_true",
        help="czekaj na plik bazy zamiast konczyc bledem",
    )
    ap.add_argument("--host", default=os.environ.get("GEOCODE_HOST", "0.0.0.0"))
    ap.add_argument("--port", type=int, default=int(os.environ.get("GEOCODE_PORT", "8083")))
    opts = ap.parse_args(argv)

    if not opts.db:
        sys.exit("podaj --db albo GEOCODE_DB")
    while not os.path.exists(opts.db):
        if not opts.wait:
            sys.exit("nie ma pliku %s — odpal najpierw scripts/build-data.sh" % opts.db)
        print("czekam na %s (build-data.sh jeszcze nie zbudowal indeksu)" % opts.db, flush=True)
        time.sleep(30)

    places = Places(opts.db)
    print("==> geokoder: %d wpisow z %s" % (places.stats()["places"], opts.db), flush=True)
    server = ThreadingHTTPServer((opts.host, opts.port), make_handler(places))
    print("==> nasluchuje na %s:%d" % (opts.host, opts.port), flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
