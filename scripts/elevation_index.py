#!/usr/bin/env python3
"""Raster wysokosci regionu na telefon (`offline/elevation_<region>.bin`).

Po co: trasa policzona na telefonie nie zna przewyzszen. Valhalla nie
zwraca ich w `/route`, a jej `elevation_interval` i tak wymagaloby wyslania
danych wysokosciowych na urzadzenie - wiec wysylamy je od razu i probkujemy
sami po geometrii trasy (`ElevationSource` w rdzeniu). Tar z kaflami zostaje
nietkniety, warstwa natywna tez.

Zrodlo: te same pliki SRTM `.hgt`/`.hgt.zip`, ktorych uzywa GraphHopper na
instancji (`server/data/elevation`, patrz `graph.elevation.cache_dir`).

Rozdzielczosc wyjscia to 9 sekund katowych (~280 m), czyli **co trzeci post
SRTM3**. Wybor jest kompromisem, ktory trzeba nazwac wprost: raster wazy
wtedy ~5 MB na Polske po gzipie (wobec ~90 MB tara Valhalli), ale
przewyzszenia policzone z niego sa ZGRUBNIEJSZE niz te z instancji. To ma
byc powiedziane w UI, a nie schowane.

9" jest wielokrotnoscia 3", a siatke wyjsciowa przyciagamy do calkowitych
wielokrotnosci kroku - dzieki temu kazdy post wyjscia POKRYWA SIE co do
sekundy z postem zrodla i nie ma tu zadnej interpolacji. Wynik jest wiec
w pelni odtwarzalny, co jest warunkiem golden fixture'a dzielonego
z testem Darta.

    python3 elevation_index.py --pmtiles ../server/data/tiles/poland.pmtiles \\
                               --hgt ../server/data/elevation \\
                               --output ../server/data/offline/elevation_poland.bin

Format pliku (little-endian, naglowek 40 bajtow):

    0  8B  magic "MOTOELEV"
    8  1B  wersja formatu (1)
    9  3B  wyrownanie, zera
   12 16B  bbox siatki: min_lat, min_lon, max_lat, max_lon jako int32 * 1e7
   28  4B  width  (liczba kolumn, uint32)
   32  4B  height (liczba wierszy, uint32)
   36  2B  wartosc "brak danych" (int16, -32768)
   38  2B  wyrownanie, zera
   40 ...  height * width probek int16, wiersz 0 to POLNOC, kolumna 0 to ZACHOD

Licencja: Apache-2.0. Dane wynikowe: SRTM (public domain, NASA/USGS).
"""

import argparse
import array
import math
import os
import struct
import sys
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from regions_index import NotPmTiles, read_header  # noqa: E402

MAGIC = b"MOTOELEV"
VERSION = 1
HEADER_LEN = 40

# Krok siatki w stopniach: 9 sekund katowych. Patrz docstring - to jest
# TA decyzja, ktora wazy rozmiarem paczki i dokladnoscia przewyzszen.
STEP_DEG = 9.0 / 3600.0

# Brak danych. Ta sama wartosc, ktorej SRTM uzywa na dziury (jeziora,
# cienie radarowe) - nie ma powodu wprowadzac drugiej.
NODATA = -32768

# Rozmiary bokow znanych wariantow SRTM. Plik .hgt nie ma naglowka, wiec
# rozdzielczosc poznaje sie WYLACZNIE po dlugosci.
HGT_SIDES = {
    1201 * 1201 * 2: 1201,   # SRTM3, 3 sekundy
    3601 * 3601 * 2: 3601,   # SRTM1, 1 sekunda
}


def tile_name(lat, lon):
    """`N50E020` - nazwa kafla SRTM dla jego poludniowo-zachodniego rogu."""
    return "%s%02d%s%03d" % (
        "N" if lat >= 0 else "S", abs(lat),
        "E" if lon >= 0 else "W", abs(lon),
    )


def load_tile(directory, lat, lon):
    """Kafel SRTM jako (array('h'), bok) albo None, gdy go nie ma.

    Brak kafla NIE jest bledem: region przy granicy siega poza pobrany
    zestaw, a dziura w rastrze jest uczciwsza od przerwanego pipeline'u.
    """
    base = tile_name(lat, lon)
    raw = None
    plain = os.path.join(directory, base + ".hgt")
    packed = os.path.join(directory, base + ".hgt.zip")
    if os.path.exists(plain):
        with open(plain, "rb") as f:
            raw = f.read()
    elif os.path.exists(packed):
        with zipfile.ZipFile(packed) as z:
            names = [n for n in z.namelist() if n.lower().endswith(".hgt")]
            if not names:
                return None
            raw = z.read(names[0])
    if raw is None:
        return None

    side = HGT_SIDES.get(len(raw))
    if side is None:
        print("    pomijam %s: nieznany rozmiar %d B" % (base, len(raw)), file=sys.stderr)
        return None

    samples = array.array("h")
    samples.frombytes(raw)
    # .hgt jest big-endian; `array` czyta w kolejnosci maszyny.
    if sys.byteorder == "little":
        samples.byteswap()
    return samples, side


def snap_down(value):
    return math.floor(value / STEP_DEG) * STEP_DEG


def snap_up(value):
    return math.ceil(value / STEP_DEG) * STEP_DEG


def build(bounds, hgt_dir):
    """Siatka wysokosci dla prostokata `bounds`.

    Zwraca (grid, meta). Siatka jest przyciagnieta do wielokrotnosci kroku
    i rozszerzona na zewnatrz - trasa przy samej krawedzi regionu ma miec
    z czego sie probkowac.
    """
    min_lat = snap_down(bounds["min_lat"])
    min_lon = snap_down(bounds["min_lon"])
    max_lat = snap_up(bounds["max_lat"])
    max_lon = snap_up(bounds["max_lon"])

    width = int(round((max_lon - min_lon) / STEP_DEG)) + 1
    height = int(round((max_lat - min_lat) / STEP_DEG)) + 1

    grid = array.array("h", [NODATA]) * (width * height)
    filled = 0
    missing = []

    # Idziemy kaflami zrodla, a nie probkami wyjscia: kazdy .hgt czytamy
    # raz. Przy odwrotnej kolejnosci region wielkosci Polski otwieralby
    # ten sam plik miliony razy.
    for tile_lat in range(math.floor(min_lat), math.ceil(max_lat)):
        for tile_lon in range(math.floor(min_lon), math.ceil(max_lon)):
            loaded = load_tile(hgt_dir, tile_lat, tile_lon)
            if loaded is None:
                missing.append(tile_name(tile_lat, tile_lon))
                continue
            samples, side = loaded
            src_step = 1.0 / (side - 1)

            # Zakres kolumn i wierszy wyjscia, ktore leza w tym kaflu.
            col0 = max(0, int(math.ceil((tile_lon - min_lon) / STEP_DEG)))
            col1 = min(width - 1, int(math.floor((tile_lon + 1 - min_lon) / STEP_DEG)))
            row0 = max(0, int(math.ceil((max_lat - (tile_lat + 1)) / STEP_DEG)))
            row1 = min(height - 1, int(math.floor((max_lat - tile_lat) / STEP_DEG)))

            for row in range(row0, row1 + 1):
                lat = max_lat - row * STEP_DEG
                # Wiersz 0 kafla .hgt to jego POLNOCNA krawedz.
                src_row = int(round((tile_lat + 1 - lat) / src_step))
                if src_row < 0 or src_row >= side:
                    continue
                base = src_row * side
                out_base = row * width
                for col in range(col0, col1 + 1):
                    lon = min_lon + col * STEP_DEG
                    src_col = int(round((lon - tile_lon) / src_step))
                    if src_col < 0 or src_col >= side:
                        continue
                    value = samples[base + src_col]
                    if value == NODATA:
                        continue
                    grid[out_base + col] = value
                    filled += 1

    meta = {
        "min_lat": min_lat, "min_lon": min_lon,
        "max_lat": max_lat, "max_lon": max_lon,
        "width": width, "height": height,
        "filled": filled, "missing": missing,
    }
    return grid, meta


def pack(grid, meta):
    header = struct.pack(
        "<8sB3xiiiiIIh2x",
        MAGIC, VERSION,
        round(meta["min_lat"] * 1e7), round(meta["min_lon"] * 1e7),
        round(meta["max_lat"] * 1e7), round(meta["max_lon"] * 1e7),
        meta["width"], meta["height"], NODATA,
    )
    assert len(header) == HEADER_LEN, len(header)
    payload = array.array("h", grid)
    # Zapis jest big-endian, zeby plik byl taki sam na kazdej maszynie
    # i zeby czytnik w Darcie mial jedna kolejnosc do obslugi.
    if sys.byteorder == "little":
        payload.byteswap()
    return header + payload.tobytes()


def main(argv=None):
    ap = argparse.ArgumentParser(description="Raster wysokosci regionu z SRTM.")
    ap.add_argument("--pmtiles", help="kafle regionu - zrodlo prostokata")
    ap.add_argument(
        "--bbox",
        help="prostokat wprost: min_lat,min_lon,max_lat,max_lon (zamiast --pmtiles)",
    )
    ap.add_argument("--hgt", required=True, help="katalog z plikami .hgt / .hgt.zip")
    ap.add_argument("--output", required=True, help="wynikowy .bin")
    opts = ap.parse_args(argv)

    if opts.bbox:
        parts = [float(x) for x in opts.bbox.split(",")]
        if len(parts) != 4:
            sys.exit("--bbox oczekuje min_lat,min_lon,max_lat,max_lon")
        bounds = dict(zip(("min_lat", "min_lon", "max_lat", "max_lon"), parts))
    elif opts.pmtiles:
        try:
            bounds, _min_zoom, _max_zoom = read_header(opts.pmtiles)
        except (NotPmTiles, OSError) as e:
            sys.exit("nie umiem odczytac zakresu: %s" % e)
    else:
        sys.exit("podaj --pmtiles albo --bbox")

    if not os.path.isdir(opts.hgt):
        sys.exit("nie ma katalogu z SRTM: %s" % opts.hgt)

    grid, meta = build(bounds, opts.hgt)
    if meta["filled"] == 0:
        sys.exit("ani jednej probki - czy w %s sa kafle SRTM dla tego regionu?" % opts.hgt)

    os.makedirs(os.path.dirname(os.path.abspath(opts.output)) or ".", exist_ok=True)
    with open(opts.output, "wb") as f:
        f.write(pack(grid, meta))

    total = meta["width"] * meta["height"]
    print("==> %s: %dx%d probek (%.0f%% z danymi), %.1f MB"
          % (os.path.basename(opts.output), meta["width"], meta["height"],
             100.0 * meta["filled"] / total, os.path.getsize(opts.output) / 1e6))
    if meta["missing"]:
        # Dziura w rastrze znaczy „nie znam przewyzszen tutaj", a to
        # aplikacja umie powiedziec. Cicha dziura byloby gorsza.
        print("    brak kafli SRTM: %s" % ", ".join(sorted(meta["missing"])))


if __name__ == "__main__":
    main()
