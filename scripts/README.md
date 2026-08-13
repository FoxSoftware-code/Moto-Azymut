# Pipeline danych

Zamienia surowy plik OSM w artefakty, z których żyje reszta systemu.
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
| `geocode_<region>.sqlite` | geokoder instancji — wyszukiwarka miejsc |
| graf GraphHoppera | buduje się przy pierwszym starcie kontenera |
| `offline/valhalla_<region>.tar` | kafle routingu **na telefon** — trasa bez zasięgu |
| `offline/curvy_corridors_<region>_mobile.sqlite` | korytarze na telefonie (bez geometrii) |

### Kafle routingu Valhalli

Krok jest **miękki**: bez dockera pipeline idzie dalej, a instancja po prostu
nie ogłasza routingu offline. Wersja Valhalli jest przypięta w
`app/native/VALHALLA_VERSION` — tym samym plikiem, co biblioteka natywna,
bo format kafli zmienia się między wersjami minor, a rozjazd nie objawia
się błędem: silnik wstaje i „nie zna żadnej drogi".

Świadomie **bez `valhalla_build_admins`** — wymaga spatialite i bazy granic,
a daje głównie komunikaty „wjeżdżasz do…". To jedna ze znanych różnic między
trasą z instancji a trasą z telefonu.

**Rozmiar decyduje o użyteczności.** Cała Polska w kaflach Valhalli to rząd
1,5–2,5 GB — nie jest to plik do pobrania w terenie. Kafle routingu buduje
się **per województwo** (`REGION=europe/poland/swietokrzyskie`), zgodnie
z tym, jak i tak działa katalog regionów. Andora, dla skali: 3,3 MB danych
OSM → 2,9 MB kafli, dziewięć sekund.

## `geocode_index.py` i `geocode_server.py`

Zamiana tekstu na współrzędne, czyli wyszukiwarka miejsc w plannerze.

Photon (profil `full`) zostaje w compose jako alternatywa, ale nie da się
go postawić na region: mirror publikuje zrzuty **per kontynent** — Europa
to 12,9 GB zrzutu JSONL i kilkadziesiąt GB indeksu po imporcie, przy
82 MB pliku województwa. Zapytanie o kraj (`REGION=poland`) kończy się 404.

Indeks liczy się z tego samego `.osm.pbf`, co reszta pipeline'u, i waży
kilka MB (świętokrzyskie: 23,7 tys. wpisów, 2,9 MB, ~60 s). Zawiera:

| rodzaj | co |
|---|---|
| `place` | miejscowości (`place=city..hamlet`) |
| `poi` | nazwane obiekty: zamek, jezioro, przełęcz, stacja, hotel… |
| `street` | drogi z nazwą, zdeduplikowane po nazwie w komórce ~5 km |

Numerów domów **nie** indeksujemy: to setki tysięcy węzłów `addr:*` na
region, a punkt startowy trasy wybiera się z mapy albo z GPS-a.

Serwer odpowiada w **kształcie Photona** (GeoJSON `FeatureCollection`
z `properties.name` / `street` / `city` / `state` / `osm_value`), więc
`PhotonGeocoder` w rdzeniu obsługuje oba źródła bez jednej linijki
różnicy — przełączenie to zmiana `reverse_proxy` w `Caddyfile`.

Szukanie jest odporne na to, jak się pisze w rękawicy: FTS5 z
`remove_diacritics 2` („checiny" → Chęciny), ostatni token jako prefiks
(podpowiedzi w trakcie pisania), a ranking stawia miasto przed
przystankiem o tej samej nazwie i bliskie przed dalekimi (`lat`/`lon`
kierowcy w zapytaniu — „Nowa Wieś" bez tego jest bezużyteczna).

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
