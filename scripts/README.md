# Pipeline danych

Zamienia surowy plik OSM w cztery artefakty, z których żyje reszta systemu.
Licencja katalogu: Apache-2.0. Dane wynikowe: ODbL.

```bash
pip install -r requirements.txt
./build-data.sh                          # domyślnie europe/poland, ~1–2 h
REGION=europe/andorra ./build-data.sh    # poligon testowy, kilkanaście sekund
```

Wymagania: `curl`, `osmium-tool`, `python3` + `pyosmium`, `java 21+`
(Planetiler). Opcjonalnie `tippecanoe` — bez niego powstaje wszystko poza
kaflami „mapy krętości".

## Co powstaje

| Plik | Kto tego używa |
|---|---|
| `tiles/<region>.pmtiles` | mapa w aplikacji (`TileProvider`) |
| `tiles/curvy.pmtiles` | warstwa „mapa krętości" |
| `curvy_corridors_<region>.sqlite` | generator pętli — snap do krętego korytarza |
| `poi_<region>.sqlite` | warstwa AI — źródło współrzędnych |
| graf GraphHoppera | buduje się przy pierwszym starcie kontenera |

## `curvature_index.py`

Krętość liczona tak samo jak encoded value `curvature` w GraphHopperze:

```
curvature = odległość w linii prostej / długość odcinka     (0..1]
```

**Im niżej, tym kręciej.** Prosta ≈ 1.0, półokrąg = 2/π ≈ 0.64,
serpentyna potrafi zejść poniżej 0.3.

Droga jest cięta na okna po 250 m; okno poniżej progu jest „kręte",
a ciągi sąsiednich krętych okien scalane są w jeden korytarz. Dzięki temu
w bazie leży *odcinek do przejechania*, a nie pojedyncze zakręty.

```bash
python3 curvature_index.py --input region.osm.pbf --output curvy.sqlite \
  --max-sinuosity 0.92 --min-length 300 --window 250 --geojson curvy.geojsonl
```

Zapytanie, które robi generator pętli:

```sql
SELECT c.id, c.name, c.curvature, c.length_m, c.mid_lat, c.mid_lon
FROM corridors_rtree r JOIN corridors c ON c.id = r.id
WHERE r.min_lon < ?maxLon AND r.max_lon > ?minLon
  AND r.min_lat < ?maxLat AND r.max_lat > ?minLat
ORDER BY c.curvature ASC LIMIT 20;
```

**Znane ograniczenie.** Krętość liczona jest w obrębie pojedynczego
`way`. W OSM długa serpentyna bywa pocięta na odcinki po 100–200 m
(zmiana nawierzchni, granica gminy) i wtedy wypada przez `--min-length`.
Łączenie ciągów `way` po wspólnych węzłach jest do zrobienia w fazie 3,
razem z generatorem pętli, który i tak potrzebuje topologii.

## `poi_to_sqlite.py`

Wejście musi pochodzić z `osmium tags-filter -r`. Bez `-r` obiekty typu
`way` (zamki, muzea) nie mają współrzędnych i cicho wypadają — skrypt
liczy takie przypadki i mówi o nich na końcu.

Kategorie (`zamek`, `widok`, `szczyt`, `paliwo`, ...) są tym samym
słownikiem, którego używa `TripIntent.poi_tags[]` w warstwie AI.
Dodając kategorię, dopisz ją w obu miejscach oraz do listy tagów
w `build-data.sh`.

## `poi_server.py`

HTTP nad `poi_<region>.sqlite` dla warstwy AI: `GET /poi?lat=&lon=&r=`
oddaje kandydatów na punkty trasy, `GET /poi/categories` — co ta instancja
w ogóle ma. Ten sam wzorzec, co `corridor_server.py`: `sqlite3` plus
`http.server` z biblioteki standardowej, więc chodzi na gołym
`python:alpine`, bez budowania obrazu.

Model językowy **nie dostaje** stąd nic do wyboru poza kategoriami —
współrzędne pochodzą z bazy i tylko z niej. POI bez nazwy nie wchodzą do
wyniku: nie da się ich zapowiedzieć ani opisać, a limit zajmują.

W compose usługa siedzi w profilu `ai` (`docker compose --profile ai up -d`),
bo bez modelu językowego nikt o te punkty nie pyta.

## Cron

```cron
0 3 1 * * cd /opt/moto-router/scripts && ./build-data.sh >> /var/log/moto-data.log 2>&1
```

Po przebudowie zrestartuj GraphHoppera — graf nie przeładowuje się sam.
