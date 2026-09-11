#!/usr/bin/env bash
# Pipeline danych. Odpalany recznie lub z crona (raz w miesiacu).
# Wymaga: curl, java 21+, docker (opcjonalnie), osmium-tool, python3 + pyosmium
#          (pip install -r requirements.txt)
# Opcjonalnie: tippecanoe - kafle "mapy kretosci"
set -euo pipefail

REGION="${REGION:-europe/poland}"
NAME="$(basename "$REGION")"
DATA_DIR="${DATA_DIR:-$(pwd)/../server/data}"
# Katalog metadanych instancji: instance.json, hazards.geojson, regions.json.
# To on jest montowany w Caddym jako /srv/meta.
META_DIR="${META_DIR:-$(cd "$(dirname "$0")/../server/meta" && pwd)}"
PLANETILER_VER="0.8.3"
HERE="$(cd "$(dirname "$0")" && pwd)"

command -v curl >/dev/null || { echo "brak curl"; exit 1; }
command -v osmium >/dev/null || { echo "brak osmium-tool (brew install osmium-tool)"; exit 1; }
python3 -c "import osmium" 2>/dev/null || {
  echo "brak pyosmium: pip install -r $HERE/requirements.txt"; exit 1; }

# `offline/` to pliki pobierane NA TELEFON: kafle routingu Valhalli i mobilna
# baza korytarzy. Caddy serwuje ten katalog pod /offline z obsluga Range.
mkdir -p "$DATA_DIR"/{tiles,graph,offline}
cd "$DATA_DIR"

# --- 1. Surowe dane OSM ------------------------------------------------------
echo "==> Pobieram $REGION z Geofabrik"
# -z: serwer odda 304 i nie zassiemy 2 GB drugi raz tego samego dnia.
curl -fL --progress-bar -o "${NAME}-latest.osm.pbf" \
  ${SKIP_FRESH:+-z "${NAME}-latest.osm.pbf"} \
  "https://download.geofabrik.de/${REGION}-latest.osm.pbf"

# --- 2. Kafle wektorowe (PMTiles) -------------------------------------------
echo "==> Generuje PMTiles (Planetiler)"
[ -f planetiler.jar ] || curl -fL -o planetiler.jar \
  "https://github.com/onthegomap/planetiler/releases/download/v${PLANETILER_VER}/planetiler.jar"

java -Xmx4g -jar planetiler.jar \
  --osm-path="${NAME}-latest.osm.pbf" \
  --output="tiles/${NAME}.pmtiles" \
  --force \
  --download

# --- 3. Graf GraphHoppera ----------------------------------------------------
# Buduje sie sam przy pierwszym starcie kontenera, ale mozna wymusic:
echo "==> Graf GH zbuduje sie przy starcie kontenera (tryb flexible)"
echo "    Pamietaj: BEZ contraction hierarchies - inaczej custom models nie dzialaja."

# --- 3b. Kafle routingu Valhalli (offline) -----------------------------------
# Plik, ktory pobiera telefon, zeby liczyc trase bez zasiegu. Krok jest MIEKKI:
# bez dockera pipeline idzie dalej, a instancja po prostu nie oglasza routingu
# offline (sekcja 8 i regions_index.py sprawdzaja obecnosc pliku). Tak samo
# zachowuje sie brak tippecanoe przy mapie kretosci.
#
# Wersja jest przypieta razem z biblioteka natywna w app/native/VALHALLA_VERSION:
# format kafli zmienia sie miedzy wersjami minor, a rozjazd nie objawia sie
# bledem - silnik wstaje i "nie zna zadnej drogi".
VALHALLA_VER="$(sed -n 's/^TAG=//p' "$HERE/../app/native/VALHALLA_VERSION")"
if command -v docker >/dev/null && [ -n "$VALHALLA_VER" ]; then
  echo "==> Kafle routingu Valhalli ($VALHALLA_VER)"
  VALHALLA_IMG="ghcr.io/valhalla/valhalla:${VALHALLA_VER}"
  valhalla() {
    # $PWD, nie $DATA_DIR: skrypt jest juz w katalogu danych, a domyslna wartosc
    # DATA_DIR zawiera ".." - docker nie zamontuje sciezki, ktorej sam nie rozwinie.
    docker run --rm -v "$PWD:/data" -w /data --entrypoint "$1" "$VALHALLA_IMG" "${@:2}"
  }

  # Konfiguracja BUDOWANIA kafli. Pokretla profili (motorcycle) tu nie wchodza -
  # sa w profiles/offline/*.json i ida do zapytania, nie do konfiguracji silnika.
  valhalla valhalla_build_config \
    --mjolnir-tile-dir /data/valhalla_tiles \
    --mjolnir-tile-extract "/data/offline/valhalla_${NAME}.tar" \
    > valhalla.json

  # Swiadomie BEZ valhalla_build_admins: wymaga spatialite i bazy granic, a daje
  # glownie komunikaty "wjezdzasz do..." i czesc regul krajowych. To jedna ze
  # znanych roznic miedzy trasa z instancji a trasa z telefonu.
  valhalla valhalla_build_tiles -c /data/valhalla.json "/data/${NAME}-latest.osm.pbf"
  valhalla valhalla_build_extract -c /data/valhalla.json -v

  # Katalog kafli wazy drugie tyle, co tar, i po spakowaniu nie jest do niczego
  # potrzebny - telefon czyta wylacznie archiwum, przez mmap.
  [ -n "${KEEP_VALHALLA_TILES:-}" ] || rm -rf valhalla_tiles
  ls -lh "offline/valhalla_${NAME}.tar"
else
  echo "    (brak dockera - pomijam kafle routingu offline)"
fi

# --- 3c. Raster wysokosci (offline) ------------------------------------------
# Przewyzszenia trasy liczonej na telefonie. Valhalla nie podaje ich w /route,
# a jej elevation_interval i tak wymagalby danych wysokosciowych na urzadzeniu -
# wiec wysylamy raster i probkujemy go sami po geometrii trasy.
# Zrodlem sa te same pliki SRTM, ktorych uzywa GraphHopper (server/data/elevation).
# Krok MIEKKI, jak kafle Valhalli wyzej: bez SRTM pipeline idzie dalej, a region
# po prostu nie oglasza tego pliku w regions.json.
ELEVATION_DIR="${ELEVATION_DIR:-$DATA_DIR/elevation}"
if [ -d "$ELEVATION_DIR" ] && [ -f "tiles/${NAME}.pmtiles" ]; then
  echo "==> Raster wysokosci"
  python3 "$HERE/elevation_index.py" \
    --pmtiles "tiles/${NAME}.pmtiles" \
    --hgt "$ELEVATION_DIR" \
    --output "offline/elevation_${NAME}.bin" \
    || echo "    (raster wysokosci pominiety)"
else
  echo "    (brak $ELEVATION_DIR albo kafli regionu - pomijam raster wysokosci)"
fi

# --- 4. Korytarze krete ------------------------------------------------------
# Wyciaga z OSM odcinki o niskiej sinuosity i zapisuje do SQLite z R-tree.
# Sluzy generatorowi petli ORAZ warstwie wizualnej "mapa kretosci".
echo "==> Licze korytarze krete"
python3 "$HERE/curvature_index.py" \
  --input "${NAME}-latest.osm.pbf" \
  --output "curvy_corridors_${NAME}.sqlite" \
  --max-sinuosity 0.92 \
  --min-length 300 \
  --geojson "curvy_${NAME}.geojsonl"

# Ta sama baza w drugiej postaci: kafle warstwy wizualnej "mapa kretosci".
# Tippecanoe jest opcjonalne - bez niego dziala wszystko poza ta warstwa.
if command -v tippecanoe >/dev/null; then
  echo "==> Kafle mapy kretosci"
  tippecanoe -o "tiles/curvy.pmtiles" --force \
    -Z6 -z14 --drop-densest-as-needed \
    -l curvy "curvy_${NAME}.geojsonl"
else
  echo "    (brak tippecanoe - pomijam kafle mapy kretosci)"
fi

# Ta sama baza w wersji na telefon. Roznica to kolumna `geometry` (GeoJSON
# przebiegu kazdego korytarza): aplikacja snapuje do SRODKA korytarza, a
# przebieg rysuja kafle PMTiles - wiec na urzadzeniu jest to martwy ciezar.
echo "==> Mobilna baza korytarzy (bez geometrii)"
python3 "$HERE/curvature_index.py" \
  --input "${NAME}-latest.osm.pbf" \
  --output "offline/curvy_corridors_${NAME}_mobile.sqlite" \
  --max-sinuosity 0.92 \
  --min-length 300 \
  --no-geometry

# --- 5. POI do trybu AI offline ---------------------------------------------
echo "==> Eksportuje POI"
# -r jest konieczne: bez referencji POI zapisane jako way (zamki, muzea)
# nie maja wspolrzednych i wypadaja z bazy.
osmium tags-filter -r "${NAME}-latest.osm.pbf" \
  nwr/historic=castle,ruins,monument \
  nwr/tourism=viewpoint,attraction,museum,artwork \
  nwr/natural=peak,waterfall \
  nwr/amenity=fuel \
  -o "poi_${NAME}.osm.pbf" --overwrite

python3 "$HERE/poi_to_sqlite.py" \
  --input "poi_${NAME}.osm.pbf" \
  --output "poi_${NAME}.sqlite"

# --- 5b. Indeks geokodera ----------------------------------------------------
# Wyszukiwarka miejsc w plannerze. Photon (profil "full") potrzebuje zrzutu
# per kontynent - 12.9 GB pobierania i kilkadziesiat GB indeksu na region,
# ktory wazy 86 MB. Ten indeks liczy sie z tego samego pliku i wazy kilka MB,
# a odpowiada w ksztalcie Photona, wiec aplikacja nie widzi roznicy.
echo "==> Buduje indeks geokodera"
# GEOCODE_ADDRESSES=1 dolozy numery domow (kind=address). Domyslnie ich nie
# ma: to setki tysiecy wezlow addr:* na region, a punkt startowy trasy
# wybiera sie zwykle z mapy. O rozmiar bazy dba administrator instancji.
python3 "$HERE/geocode_index.py" \
  --input "${NAME}-latest.osm.pbf" \
  --output "geocode_${NAME}.sqlite" \
  ${GEOCODE_ADDRESSES:+--addresses} \
  ${REGION_LABEL:+--state "$REGION_LABEL"} \
  ${GEOCODE_COUNTRY:+--country "$GEOCODE_COUNTRY"}

# --- 6. Warstwa ostrzezen ----------------------------------------------------
# Fotoradary i miejsca podwyzszonego ryzyka. Zrodla: OSM (ODbL) oraz - dla
# Polski - otwarty wykaz GITD/CANARD (CC0). Komercyjne bazy (SCDB, Blitzer)
# sa wykluczone licencja, patrz naglowek hazards.py.
# Wynik laduje obok instance.json (patrz META_DIR na gorze).
echo "==> Buduje warstwe ostrzezen"
CANARD_FLAG=""
case "$REGION" in
  *poland*) CANARD_FLAG="--fetch-canard" ;;
esac
# HAZARD_KINDS=all dolozy m.in. przejazdy kolejowe - w skali kraju jest ich
# kilkadziesiat tysiecy i zdominowalyby warstwe, stad domyslnie ich nie ma.
python3 "$HERE/hazards.py" \
  --input "${NAME}-latest.osm.pbf" \
  ${CANARD_FLAG} \
  ${HAZARD_KINDS:+--kinds "$HAZARD_KINDS"} \
  --output "$META_DIR/hazards.geojson" || echo "    (warstwa ostrzezen pominieta)"

# --- 7. Katalog regionow do pobrania -----------------------------------------
# Aplikacja pyta /regions.json, co da sie sciagnac na czas jazdy bez zasiegu.
# Zakres kazdego regionu czytamy z naglowka PMTiles, wiec katalog nie moze
# sie rozjechac z tym, co instancja naprawde serwuje.
echo "==> Buduje katalog regionow"
python3 "$HERE/regions_index.py" \
  --tiles "$DATA_DIR/tiles" \
  --offline "$DATA_DIR/offline" \
  --output "$META_DIR/regions.json" \
  --data-built "$(date +%F)" \
  ${REGION_LABEL:+--label "$NAME=$REGION_LABEL"}

# --- 8. Stempel dla klienta --------------------------------------------------
# Aplikacja pyta /instance.json i pokazuje date danych. Bez tego uzytkownik
# nie wie, czy jedzie po mapie sprzed roku.
META="$META_DIR/instance.json"
if [ -f "$META" ]; then
  python3 - "$META" "$NAME" "$DATA_DIR/tiles" "$DATA_DIR" <<'EOF'
import json, sys, datetime
path, name, tiles_dir, data_dir = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
with open(path) as f:
    m = json.load(f)
m["region"] = name
m["data_built"] = datetime.date.today().isoformat()
m["endpoints"]["tiles"] = "/tiles/%s.pmtiles" % name
# Mapa kretosci jest opcjonalna: powstaje tylko z tippecanoe. Klient pyta
# o zdolnosc, wiec instancja bez tych kafli po prostu nie pokazuje
# przelacznika - zamiast rysowac pusta warstwe.
import os.path
has_curvy = os.path.exists(os.path.join(tiles_dir, "curvy.pmtiles"))
m["capabilities"]["curvy_map"] = has_curvy
m["endpoints"]["curvy"] = "/tiles/curvy.pmtiles"
# Baza korytarzy: generator petli snapuje do niej punkty okregu. Uslugi
# `corridors` z compose nie ma sensu oglaszac, gdy plik nie powstal.
has_corridors = os.path.exists(
    os.path.join(data_dir, "curvy_corridors_%s.sqlite" % name))
m["capabilities"]["corridors"] = has_corridors
m["endpoints"]["corridors"] = "/corridors"
# Routing na telefonie. Zdolnosc opisuje INSTANCJE ("mam pliki do pobrania"),
# a nie aplikacje: o tym, czy trasa policzy sie bez zasiegu, decyduje to, co
# uzytkownik faktycznie sciagnal. Bez tego ekran regionow nie umialby
# powiedziec, ze ta instancja w ogole nie wystawia kafli routingu.
has_graph = os.path.exists(
    os.path.join(data_dir, "offline", "valhalla_%s.tar" % name))
m["capabilities"]["offline_routing"] = has_graph
# Przewyzszenia bez zasiegu. Osobna zdolnosc, bo raster wysokosci powstaje
# tylko wtedy, gdy instancja ma pliki SRTM - a trasa offline liczy sie
# i bez niego, po prostu bez przewyzszen.
has_elevation = os.path.exists(
    os.path.join(data_dir, "offline", "elevation_%s.bin" % name))
m["capabilities"]["elevation_offline"] = has_elevation
# Katalog regionow offline. Pusty katalog to brak zdolnosci - lepiej, zeby
# aplikacja nie pokazywala ekranu pobierania, niz zeby pokazala pusta liste.
regions_path = os.path.join(os.path.dirname(path), "regions.json")
regions = []
if os.path.exists(regions_path):
    with open(regions_path) as rf:
        regions = json.load(rf).get("regions", [])
m["capabilities"]["offline_regions"] = bool(regions)
m["endpoints"]["regions"] = "/regions.json"
# Ostrzezenia sa opcjonalne: gdy pliku nie ma, klient ma o tym wiedziec
# wprost, zamiast dostawac 404 w trakcie jazdy.
has_hazards = os.path.exists(os.path.join(os.path.dirname(path), "hazards.geojson"))
m["capabilities"]["hazards"] = has_hazards
m["endpoints"]["hazards"] = "/hazards.geojson"
# Baza POI: zrodlo wspolrzednych dla warstwy AI. Bez niej planowanie
# zdaniem jest wylaczone w aplikacji - model nie ma z czego ulozyc trasy,
# a wspolrzednych nie wolno mu wymyslac.
has_poi = os.path.exists(os.path.join(data_dir, "poi_%s.sqlite" % name))
m["capabilities"]["poi"] = has_poi
m["endpoints"]["poi"] = "/poi"
# Geokoder: bez indeksu aplikacja chowa wyszukiwarke miejsc, zamiast
# wysylac zapytania pod /geocode, gdzie nikt nie odpowiada.
has_geocode = os.path.exists(os.path.join(data_dir, "geocode_%s.sqlite" % name))
m["capabilities"]["geocoding"] = has_geocode
m["endpoints"]["geocode"] = "/geocode"
m["endpoints"].setdefault("ai", "/ai")
# Jazda w grupie. Broker jedzie w compose zawsze, ale telefon ma dostac
# adres WZGLEDNY instancji (/mqtt przez Caddy), a nie port do zapamietania.
# Wpisany na sztywno host jest tu blednym adresem u kazdego poza autorem.
m["capabilities"]["group_ride"] = True
m["endpoints"]["mqtt_ws"] = "/mqtt"
with open(path, "w") as f:
    json.dump(m, f, indent=2, ensure_ascii=False)
    f.write("\n")
EOF
  echo "==> instance.json zaktualizowany"
fi

echo "==> Gotowe. Artefakty w $DATA_DIR"
du -sh "$DATA_DIR"/* 2>/dev/null || true
