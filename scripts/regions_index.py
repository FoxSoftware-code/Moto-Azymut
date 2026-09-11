#!/usr/bin/env python3
"""Katalog regionów do pobrania na telefon (`/regions.json`).

Aplikacja pyta instancję, co da się ściągnąć na czas jazdy bez zasięgu.
Zakres regionu bierze się **z nagłówka PMTiles**, a nie z listy wpisanej
w kod: pobrany plik i tak jest wycinkiem prostokątnym, a klient sprawdza
potem, czy trasa się w nim mieści (`RegionCoverage` w rdzeniu).

Wynik ląduje obok `instance.json`, czyli w katalogu, który Caddy montuje
jako `/srv/meta`.

    python3 regions_index.py --tiles ../server/data/tiles \\
                             --output ../server/meta/regions.json

Nagłówek PMTiles v3 ma stałe 127 bajtów i trzyma bbox w int32 * 1e7
(spec: github.com/protomaps/PMTiles). Czytamy go sami — żadnej zależności
poza biblioteką standardową, tak jak reszta pipeline'u.

Licencja: Apache-2.0. Dane wynikowe: ODbL (© OpenStreetMap contributors).
"""

import argparse
import datetime
import json
import os
import struct
import sys

HEADER_LEN = 127
MAGIC = b"PMTiles"

# Nakladka "mapa kretosci" nie jest osobnym regionem, tylko drugim plikiem
# tego samego. Nazwa jest stala, bo tippecanoe dostaje -o tiles/curvy.pmtiles.
CURVY_NAME = "curvy.pmtiles"

# Pliki, ktore daja regionowi zdolnosci bez zasiegu poza sama mapa. Wzorzec
# dostaje id regionu; brak pliku po prostu znaczy, ze instancja tej zdolnosci
# dla tego regionu nie wystawia.
OFFLINE_KINDS = (
    ("graph", "valhalla_%s.tar"),
    ("corridors", "curvy_corridors_%s_mobile.sqlite"),
    ("elevation", "elevation_%s.bin"),
)


class NotPmTiles(Exception):
    pass


def read_header(path):
    """Zwraca (bounds, min_zoom, max_zoom) z nagłówka PMTiles v3."""
    with open(path, "rb") as f:
        head = f.read(HEADER_LEN)
    if len(head) < HEADER_LEN or head[:7] != MAGIC:
        raise NotPmTiles("%s nie jest plikiem PMTiles" % path)
    version = head[7]
    if version != 3:
        raise NotPmTiles("%s: PMTiles v%d, obslugujemy v3" % (path, version))

    min_zoom, max_zoom = head[100], head[101]
    min_lon, min_lat, max_lon, max_lat = struct.unpack("<iiii", head[102:118])
    bounds = {
        "min_lat": min_lat / 1e7,
        "min_lon": min_lon / 1e7,
        "max_lat": max_lat / 1e7,
        "max_lon": max_lon / 1e7,
    }
    if bounds["min_lat"] >= bounds["max_lat"] or bounds["min_lon"] >= bounds["max_lon"]:
        raise NotPmTiles("%s: pusty zakres w naglowku" % path)
    return bounds, min_zoom, max_zoom


def label(region_id):
    """`europe_poland` -> `Europe poland`. Zgrubnie, ale czytelniej niz slug;
    administrator instancji moze podmienic w regions.json recznie."""
    text = region_id.replace("_", " ").replace("-", " ").strip()
    return text[:1].upper() + text[1:] if text else region_id


def build(
    tiles_dir,
    url_prefix="/tiles",
    data_built=None,
    labels=None,
    offline_dir=None,
    offline_url_prefix="/offline",
):
    """Katalog regionow z naglowkow PMTiles.

    Zakres regionu czytamy WYLACZNIE z naglowka PMTiles - dlatego region bez
    mapy nie trafia do katalogu, choćby mial kafle routingu. Zmyslony bbox
    kazalby aplikacji twierdzic, ze trasa miesci sie w pobranych danych.
    """
    labels = labels or {}
    regions = []
    curvy_path = os.path.join(tiles_dir, CURVY_NAME)
    curvy = None
    if os.path.exists(curvy_path):
        curvy = {
            "kind": "curvy",
            "url": "%s/%s" % (url_prefix, CURVY_NAME),
            "size_bytes": os.path.getsize(curvy_path),
        }

    for name in sorted(os.listdir(tiles_dir)):
        if not name.endswith(".pmtiles") or name == CURVY_NAME:
            continue
        path = os.path.join(tiles_dir, name)
        try:
            bounds, min_zoom, max_zoom = read_header(path)
        except NotPmTiles as e:
            print("    pomijam: %s" % e, file=sys.stderr)
            continue

        region_id = name[: -len(".pmtiles")]
        files = [
            {
                "kind": "tiles",
                "url": "%s/%s" % (url_prefix, name),
                "size_bytes": os.path.getsize(path),
            }
        ]
        # Kretosc dokladamy tylko wtedy, gdy jej zakres pokrywa sie z regionem.
        # Instancja z jednym regionem to typowy przypadek, ale nie jedyny.
        if curvy is not None:
            files.append(dict(curvy))

        # Kafle routingu i baza korytarzy sa per region i nazywaja sie po jego
        # id, wiec dokladamy je tylko tam, gdzie faktycznie leza na dysku.
        if offline_dir:
            for kind, pattern in OFFLINE_KINDS:
                fname = pattern % region_id
                fpath = os.path.join(offline_dir, fname)
                if not os.path.exists(fpath):
                    continue
                files.append(
                    {
                        "kind": kind,
                        "url": "%s/%s" % (offline_url_prefix, fname),
                        "size_bytes": os.path.getsize(fpath),
                    }
                )

        regions.append(
            {
                "id": region_id,
                "name": labels.get(region_id, label(region_id)),
                "bounds": bounds,
                "min_zoom": min_zoom,
                "max_zoom": max_zoom,
                "data_built": data_built,
                "files": files,
                # Suma po plikach, zeby UI nie musialo dodawac samo -
                # to jest liczba, ktora uzytkownik oglada przed pobraniem.
                "total_bytes": sum(f["size_bytes"] for f in files),
            }
        )
    return {"generated": datetime.date.today().isoformat(), "regions": regions}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--tiles", required=True, help="katalog z plikami *.pmtiles")
    ap.add_argument("--output", required=True, help="docelowy regions.json")
    ap.add_argument("--url-prefix", default="/tiles", help="prefiks URL kafli")
    ap.add_argument("--data-built", help="data przebudowy danych (YYYY-MM-DD)")
    ap.add_argument(
        "--offline",
        help="katalog z kaflami routingu i mobilnymi bazami korytarzy",
    )
    ap.add_argument(
        "--url-prefix-offline", default="/offline",
        help="prefiks URL plikow routingu offline",
    )
    ap.add_argument(
        "--label",
        action="append",
        default=[],
        metavar="ID=NAZWA",
        help="czytelna nazwa regionu, np. --label swietokrzyskie=Świętokrzyskie",
    )
    opts = ap.parse_args(argv)

    if not os.path.isdir(opts.tiles):
        sys.exit("nie ma katalogu %s" % opts.tiles)

    labels = {}
    for item in opts.label:
        if "=" not in item:
            sys.exit("--label oczekuje ID=NAZWA, dostalem %r" % item)
        key, value = item.split("=", 1)
        labels[key] = value

    index = build(
        opts.tiles,
        url_prefix=opts.url_prefix,
        data_built=opts.data_built,
        labels=labels,
        offline_dir=opts.offline,
        offline_url_prefix=opts.url_prefix_offline,
    )
    with open(opts.output, "w") as f:
        json.dump(index, f, indent=2, ensure_ascii=False)
        f.write("\n")

    total = sum(r["total_bytes"] for r in index["regions"])
    print(
        "==> %d region(ow), razem %.1f GB -> %s"
        % (len(index["regions"]), total / 1e9, opts.output),
        flush=True,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
