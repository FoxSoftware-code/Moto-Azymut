# Architektura

> Otwarty planer i nawigacja tras motocyklowych. Preferencja dróg krętych,
> pobocznych i szutrowych. Dane: OpenStreetMap. Bez chmury obowiązkowej.

## Zasady projektowe

1. **Self-hosting first.** Każdy komponent serwerowy uruchamialny jednym
   `docker compose up`. Publiczna instancja jest wygodą, nie zależnością.
2. **Brak twardych endpointów w kodzie.** Wszystko przez konfigurację
   (env po stronie serwera, ustawienia w aplikacji).
3. **LLM nie generuje geometrii.** Model językowy parsuje intencję i pisze
   opis. Współrzędne pochodzą wyłącznie z OSM.
4. **Zero kont obowiązkowych.** Planowanie i nawigacja działają anonimowo.
5. **Gotowość na F-Droid.** Żadnych zależności zamkniętych (patrz niżej).

## Warstwy

```
┌─────────────────────────────────────────────────┐
│  Flutter (Android → iOS)                        │
│  ┌───────────┬────────────┬──────────────────┐  │
│  │ Planer    │ Nawigacja  │ Grupa (MQTT)     │  │
│  └───────────┴────────────┴──────────────────┘  │
│  RoutingProvider │ AiProvider │ TileProvider    │  ← abstrakcje
└────────┬──────────────┬─────────────┬───────────┘
         │              │             │
   ┌─────▼─────┐  ┌─────▼─────┐  ┌────▼─────┐
   │GraphHopper│  │ LLM proxy │  │ Mosquitto│
   │  (flex)   │  │  (opcja)  │  │   MQTT   │
   └─────┬─────┘  └─────┬─────┘  └──────────┘
         │              │
   ┌─────▼──────────────▼─────┐
   │ Dane: OSM PBF → graf GH  │
   │       → PMTiles          │
   │       → curvy_corridors  │
   │       → POI SQLite       │
   └──────────────────────────┘
```

## Abstrakcje w Dart (nie omijać!)

Aplikacja nigdy nie woła silnika bezpośrednio. To jest warunek dołożenia
iOS bez przepisywania połowy kodu.

```dart
abstract class RoutingProvider {
  Future<Route> route(List<Waypoint> pts, RouteProfile profile);
  Future<List<Route>> roundTrip(LatLng start, int distanceM, RouteProfile p);
  bool get isOffline;
  bool get supportsRoundTrip;
}

abstract class AiProvider {
  Future<TripIntent> parseIntent(String prompt);   // → structured
  Future<String> describeRoute(RouteSummary s);    // → tekst
}

abstract class TileProvider {
  Future<Uint8List?> tile(int z, int x, int y);
}
```

Implementacje (✓ = zrobione):

| Interfejs | Implementacja | Platforma | Faza |
|---|---|---|---|
| RoutingProvider | `RemoteGraphHopper` ✓ | wszystkie | 1 |
| RoutingProvider | `ValhallaRoutingProvider` ✓ (warstwa Dart) | wszystkie | 3 |
| RoutingProvider | `CompositeRoutingProvider` ✓ (wybór silnika) | wszystkie | 3 |
| ValhallaActor | `ValhallaFfiActor` (`dart:ffi`) | Android, potem iOS | 3 / 5 |
| CorridorSource | `HttpCorridorSource` ✓ (instancja `/corridors`) | wszystkie | 3 |
| CorridorSource | `SqliteCorridorSource` ✓ (baza na telefonie) | wszystkie | 3 |
| AiProvider | `OpenAiCompatibleProvider` ✓ | wszystkie | 4 |
| AiProvider | `NoopAiProvider` ✓ | wszystkie | 1 |
| TileProvider | PMTiles przez `vector_map_tiles_pmtiles` ✓ | wszystkie | 1 / 2 |
| PoiSource | `HttpPoiSource` ✓ (instancja `/poi`) | wszystkie | 4 |

**`EmbeddedGraphHopper` wypadł z planu.** GraphHopper kompiluje custom
modele Janinem — generuje bytecode JVM i ładuje go klasą w locie. Android
tego nie zrobi (ART nie ładuje bytecode'u JVM w runtime), więc wbudowany
GraphHopper nie zjadłby ani jednego pliku z `profiles/`, czyli rdzenia
tego produktu. Zamiast dwóch silników wbudowanych (GH na Androida,
Valhalla na iOS) jest jeden na obie platformy — patrz „Routing offline”.

Jedna implementacja kafli obsługuje oba przypadki: `PmTilesVectorTileProvider`
przyjmuje adres HTTP **albo** ścieżkę w systemie plików, więc offline to
podmiana źródła, nie druga klasa.

`AiProvider` konfigurowalny: base URL + model + opcjonalny klucz. Domyślnie
wyłączony. Instancja publiczna wskazuje na własny endpoint; użytkownik może
wpisać dowolny zgodny z OpenAI API (w tym własnego Ollamę w LAN).

## Silnik routingu

GraphHopper w trybie **flexible + landmarks** (CH wyklucza custom models
i round-trip). Profile jako pliki JSON wysyłane per request — patrz
`profiles/`.

Kluczowe encoded values:

- `curvature` — beeline / długość krawędzi, 0..1; im niżej, tym kręciej
- `road_class`, `surface`, `track_type`, `road_environment`
- `urban_density` — do omijania miast
- `average_slope` / `max_slope` — do preferencji górskich
- `change_angle` — dostępne tylko w `turn_penalty`

Strojenie: `priority` działa per krawędź, więc sama preferencja krętości
nie wystarczy — trzeba ją zestawiać z `distance_influence` (niski = zgoda
na nadłożenie drogi). W UI dwa suwaki: *agresywność krętości* i
*akceptowane nadłożenie*.

## Routing offline

Silnikiem na telefonie jest **Valhalla** (C++, MIT), wołana przez
`dart:ffi`. Jedna implementacja na Androida i iOS, zamiast dwóch osobnych.

Powody wyboru:

- `tyr::actor_t` bierze **JSON i oddaje JSON** — ten sam schemat, co jej API
  HTTP. Jeden builder zapytań i jeden parser obsługują silnik w procesie
  i ewentualny serwer;
- `valhalla_build_extract` daje **jeden `.tar` z indeksem**, czytany przez
  mmap. Ten sam model dystrybucji co PMTiles, więc plik przechodzi
  istniejącym `RegionStore` bez wyjątków;
- MethodChannel odpadł: aktor to dosłownie `char* in → char* out`, a kanał
  dokładałby serializację kodeka, kopię w Kotlinie i **drugą implementację
  w Swifcie** — czyli dokładnie to, czego wybór Valhalli miał uniknąć.

### Czego Valhalla nie umie i co z tym robimy

**Valhalla nie ma encoded value `curvature` ani języka kosztów.** Costing
`motorcycle` daje kilka pokręteł (`use_highways`, `use_trails`, `use_tolls`,
`avoid_bad_surfaces`, `use_living_streets`, `top_speed`, `shortest`) i tyle.
Pięciu profili z `profiles/` **nie da się przetłumaczyć**.

Odpowiedź: **baza krętych korytarzy jest tym brakującym sygnałem.** I tak
jedzie na telefon jako osobny rodzaj pliku regionu, a zawiera dokładnie tę
miarę, której silnikowi brakuje. Zamiast prosić silnik o krętość, podajemy
mu ją jako punkty pośrednie: `CorridorRouteShaper` co `spacing_m` szuka
krętego korytarza w promieniu `radius_m` i wstrzykuje jego środek jako
punkt **`through`** (przejazd), w odróżnieniu od punktów użytkownika, które
są **`break`** (przystanek). Z „break” w środku nawigacja ogłaszałaby
przyjazd do miejsca, o które nikt nie prosił.

Warunek monotoniczności: rzut środka korytarza na odcinek musi rosnąć.
Bez tego dwa korytarze o zbliżonym rzucie dają trasę, która zawraca —
a Valhalla z punktem `through` posłusznie to policzy.

### Profile offline

`profiles/offline/*.json` — pliki **siostrzane**, nie dodatkowe klucze
w `profiles/*.json`. Tamten plik jedzie do GraphHoppera dosłownie jako
`custom_model`, jego schemat ma `additionalProperties: false`, a
`profiles/` ma zostać czystym custom modelem do wzięcia przez BRoutera
czy OsmAnda (patrz „Licencje”). Walidator
`scripts/validate_offline_profiles.py` wymusza parę w obie strony.

To jest **przybliżenie, nie tłumaczenie**, i każdy plik mówi to wprost
w polu `difference`, które trafia do UI:

| profil | `use_highways` | `use_trails` | korytarze (`spacing_m` / `max_curvature`) | uwaga |
|---|---|---|---|---|
| `direct` | 0.90 | 0.00 | wyłączone | najbliżej oryginału |
| `backroads` | 0.15 | 0.20 | 40 000 / 0.92 | inny mechanizm — patrz niżej |
| `curvy` | 0.05 | 0.30 | 20 000 / 0.88 | zakręty z korytarzy |
| `curvy_hills` | 0.05 | 0.35 | 20 000 / 0.88 | **schodzi do `curvy`** |
| `gravel` | 0.00 | 1.00 | 25 000 / 0.95 + filtr nawierzchni | prawie to samo |

Trzy różnice, których nie wolno zamalować:

- **`curvy_hills` offline nie istnieje.** Valhalla nie zna `average_slope`,
  a korytarze nie mają wysokości — nie ma czym premiować serpentyn. Stąd
  `degraded_to: "curvy"` i zdanie w UI.
- **`backroads` działa innym mechanizmem.** GraphHopper karze `road_class`
  per krawędź; Valhalla ma jedno globalne `use_highways`, nieodróżniające
  wojewódzkiej od powiatowej. Trasa będzie mniej boczna.
- **Przewyższeń i klasy drogi nie ma w odpowiedzi `/route`.** `ascendM`
  i `majorRoadShare` zostają `null` zamiast zmyślonego zera. `LoopScorer`
  czyta `null` jako 0%, więc wszystkie warianty offline dostają w tym
  kryterium tyle samo — ranking między nimi zostaje uczciwy, ale wynik nie
  jest porównywalny z trasą z instancji.

Suwaki: Valhalla nie ma odpowiednika `distance_influence`. „Agresywność
krętości” podnosi pokrętła do potęgi gamma **oraz** zagęszcza korytarze
i zaostrza próg krzywizny — i to drugie jest właściwym nośnikiem krętości.
„Akceptowane nadłożenie” steruje promieniem szukania, a poniżej 0.15
włącza `shortest` i **gasi wstrzykiwanie w całości**: nadkładanie drogi za
zakrętami jest dokładnie tym, czego użytkownik wtedy odmówił.

### Wybór silnika

`CompositeRoutingProvider` — planer widzi zwykły `RoutingProvider` i nie
wie, że silniki są dwa. Trzy tryby (`auto`, `preferOffline`, `onlineOnly`)
w ustawieniach, domyślnie `auto`.

Dwie reguły warte zapamiętania:

- **`isOffline` wymaga silnika I pobranego grafu.** Sam silnik bez kafli nie
  policzy niczego, sama mapa daje tło — stąd `RegionStore.coverageFor('graph')`,
  a nie `coverage`;
- w trybie `auto` na telefon schodzimy **wyłącznie przy
  `RoutingErrorKind.network`**. `pointNotFound`, `noConnection`,
  `pointOutOfBounds` i `server` to odpowiedzi silnika, a nie usterka łącza:
  drugi silnik dałby ten sam wynik, a komunikat straciłby powód.

Każda trasa niesie `RouteSource` (silnik, tryb, nazwy korytarzy, zejście
profilu, notatka o okolicznościach). To jedyny kanał, którym „liczył to
telefon” dociera do UI — **żaden wybór silnika nie jest cichy**.

### Korytarze na urządzeniu

`SqliteCorridorSource` czyta `curvy_corridors_<region>_mobile.sqlite` —
tę samą bazę co instancja, tylko bez kolumny `geometry` (aplikacja snapuje
do środka korytarza, przebieg rysują kafle). Zapytanie jest odtworzeniem
`Corridors.near` ze `scripts/corridor_server.py` co do znaku: to samo okno
R-tree, ten sam dokładny filtr haversine, ta sama kolejność, te same sufity.
Rozjazd oznaczałby inną trasę z zasięgiem i bez niego przy tej samej bazie,
więc pilnuje go wspólny golden (`tests/fixtures/corridors_parity.json`,
czytany przez test Pythona **i** Darta).

Zależność to `sqlite3` + `sqlite3_flutter_libs`, nie `sqflite`:
`corridors_rtree` to `VIRTUAL TABLE USING rtree`, a systemowy SQLite
Androida nie gwarantuje `SQLITE_ENABLE_RTREE` na każdym ROM-ie od API 24 —
padłoby „no such module: rtree” na czyimś telefonie, w terenie.

## Trasa pętlowa (własny generator)

Wbudowany `algorithm=round_trip` traktujemy jako fallback. Właściwy
algorytm:

1. `R = D / (2π) × k`, gdzie `k ≈ 0.65` (do kalibracji empirycznej)
2. 4–6 punktów na okręgu, losowy offset kąta startowego
3. **snap do krętego korytarza** (nie do najbliższej drogi) w promieniu 15 km
4. routing przez punkty profilem `curvy`
5. scoring: odchyłka dystansu, średnia krętość, udział dróg głównych,
   kara za powtórzone odcinki
6. 15–20 kandydatów → zwróć 3 najlepsze z opisem

Baza `curvy_corridors` (SQLite + R-tree) powstaje w preprocessingu i służy
też jako warstwa wizualna „mapa krętości" — samodzielna funkcja produktowa.

Stan wdrożenia: planer w aplikacji liczy pętle tym algorytmem (`LoopPlanner`),
z ośmioma kandydatami zamiast szesnastu — każdy to osobne zapytanie do
silnika, a to ma działać na telefonie w terenie. Trzy najlepsze warianty
trafiają na pasek nad mapą i przełącza się je bez liczenia od nowa.
Wbudowany `round_trip` wchodzi dopiero wtedy, gdy własny generator nie
ułoży niczego — i UI mówi wprost, że to trasa z fallbacku.

Snap z punktu 3 działa z **dwóch źródeł**: z bazy pobranej razem
z regionem (`SqliteCorridorSource`, patrz „Routing offline”), a w jej
braku — z instancji. Plik lokalny wygrywa bezwarunkowo; żadnego łańcucha
„spytaj bazy, a jak pusto to instancję”, bo pusty wynik jest normalną
odpowiedzią („nie ma tu krętych dróg”) i taki łańcuch znaczyłby, że tryb
offline po cichu sięga do sieci.

Wersja po stronie instancji: baza waży kilkadziesiąt megabajtów
i zostaje na serwerze, a telefon pyta o okolicę punktu
(`GET /corridors?lat=&lon=&r=`, `HttpCorridorSource` w rdzeniu). Usługą jest
`scripts/corridor_server.py` — `sqlite3` plus `http.server` z biblioteki
standardowej, więc chodzi na gołym `python:alpine`, bez budowania obrazu
i bez kolejnego drzewka zależności.

Awaria tego zapytania jest **cicha**: generator robi ich kilkadziesiąt na
jedną pętlę, więc wyjątek z jednego kosztowałby całe planowanie. Bez
korytarzy pętla nadal powstaje, tylko gorsza — i UI mówi o tym wprost.
Instancja bez bazy po prostu nie deklaruje zdolności `corridors`.

## Mapa krętości

Ta sama miara, ten sam plik źródłowy, dwa wyjścia: SQLite dla generatora
pętli i `tiles/curvy.pmtiles` (tippecanoe, warstwa `curvy`) dla oka.
Aplikacja rysuje ją **nad** mapą podstawową, ale **pod** policzoną trasą:
warstwa ma pomagać wybrać drogę, nie zasłaniać tej już wybranej.

Trzy pasma koloru zamiast płynnej skali — na słońcu, w rękawicy i w ruchu
gradient jest nieczytelny:

| `curvature` | Znaczenie | Kolor |
|---|---|---|
| ≤ 0.70 | bardzo kręte | `#D4145A` |
| 0.70–0.82 | kręte | `#F26B0F` |
| > 0.82 | lekko kręte | `#F2B705` |

Kafle są opcjonalne: tippecanoe nie jest wymaganą zależnością pipeline'u,
więc instancja może ich po prostu nie mieć. Stąd zdolność `curvy_map`
w `instance.json` — bez niej przełącznik w aplikacji się nie pojawia,
zamiast włączać pustą warstwę.

## Warstwa AI

```
prompt użytkownika
   ↓ LLM (JSON schema, structured output)
TripIntent { start, max_km, days, poi_tags[], avoid[], profile }
   ↓ Overpass API lub lokalny POI SQLite
kandydaci POI (realne współrzędne z OSM)
   ↓ filtr odległość / gęstość / kategoria
8–12 POI
   ↓ kolejność: nearest neighbour + 2-opt na macierzy odległości
   ↓ GraphHopper: routing przez POI
   ↓ LLM: opis WYŁĄCZNIE na podstawie wyniku routingu
```

Halucynacje eliminujemy strukturalnie: model nigdy nie widzi zadania
„podaj współrzędne" i nigdy nie opisuje trasy, której nie policzył silnik.

Stan wdrożenia: cały łańcuch stoi. `OpenAiCompatibleProvider` gada
z dowolnym endpointem zgodnym z OpenAI (proxy instancji, cudzy dostawca,
własna Ollama w LAN-ie), a `TripPlanner` w rdzeniu spina kroki i zwraca
`TripPlan`. Kandydatów daje `/poi` z bazy `poi_<region>.sqlite`
(`scripts/poi_server.py`, ten sam wzorzec co korytarze); kolejność ustala
`Tour` — nearest neighbour plus 2-opt **na odległościach w linii prostej**,
bo macierz realnych tras dla dziesięciu punktów to 45 zapytań do silnika,
czyli minuty czekania na telefonie za zysk w granicach szumu.

Trzy rozstrzygnięcia, które wyszły z pisania tego:

- **schemat odpowiedzi nie ma pola na współrzędne.** Nie „prosimy, żeby
  ich nie podawał” — model nie ma ich gdzie wpisać. Miejsce startu wraca
  jako `start_place` (słowami) i dopiero geokoder robi z niego pozycję;
- **profil spoza tej instancji jest odrzucany, nie podstawiany.** Model
  potrafi zwrócić `gravel` z cudzej listy, a to wysłałoby kogoś w pole;
- **opis jest opcjonalny.** Padnięty endpoint AI po policzeniu trasy nie
  ma prawa skasować dziesięciu zapytań do silnika — trasa zostaje, znika
  tylko zdanie, i UI mówi o tym wprost.

Czego warstwa **nie** robi: nie prosi o zgodę na wysyłkę raz i na zawsze.
Jest wyłączona domyślnie, a ekran ustawień wymienia dosłownie, co wychodzi
z telefonu (zdanie użytkownika, liczby policzonej trasy, nazwy przystanków)
i czego model nie robi. To jedyne miejsce w aplikacji, z którego cokolwiek
jedzie do usługi trzeciej strony.

## Trasa podana linkiem

Link niesie **plan, nie geometrię**: punkty, profil, pozycje suwaków
i zakazy (`SharedPlan` w rdzeniu). Odbiorca przelicza go na swojej
instancji i swoim grafie. Dzięki temu link waży kilkaset bajtów zamiast
kilkudziesięciu kilobajtów i nie starzeje się razem z danymi, po których
trasa biegła.

Ładunek siedzi we **fragmencie** (`#`), a nie w zapytaniu. Fragment nie
trafia do logów serwera, na który link wskazuje, ani do `Referer` —
projekt bez kont i bez telemetrii nie powinien mieć czyjejś trasy
w cudzym access logu. Schemat jest własny (`motorouter://plan#…`), więc
nie ma serwera, który miałby cokolwiek hostować, i nie ma czego wygaszać.

Android oddaje link **własnym kanałem** (`org.motorouter/links`), tą samą
drogą co pozycję — bez `uni_links` i bez `app_links`. Ta sama decyzja,
co przy `LocationManager`: kilkanaście linii Kotlina jest tańsze niż
kolejna zależność do audytu przed F-Droidem.

Link otwiera **plan, nie trasę**: punkty lądują na mapie, ale nic się nie
liczy samo. Link potrafi przyjść w tunelu, a punkty na mapie są warte
więcej niż komunikat o zerwanej sieci.

## Nawigacja

`NavigationSession` w rdzeniu jest czystą funkcją stanu: dostaje kolejne
pozycje, oddaje `NavigationState` (postęp, dystans do manewru, zjazd z trasy,
dojazd, zdanie do wypowiedzenia). Nie zna GPS-u ani syntezatora, więc całość
testuje się bez telefonu.

Rozstrzygnięcia, które wyszły z pisania testów:

- **zjazd z trasy wymaga 3 potwierdzeń** przy progu 50 m. Pojedynczy odczyt
  w tunelu albo między budynkami potrafi odskoczyć o 200 m;
- **postęp nie cofa się** przy skoku GPS w tył — inaczej licznik „do celu”
  skacze, a zapowiedzi odpalają się po raz drugi;
- zapowiedzi na progach 400 / 150 / 40 m, przy czym włączenie nawigacji tuż
  przed skrętem wygasza **wszystkie** minięte progi, nie tylko trafiony;
- manewr znika z ekranu dopiero 15 m za nim, a nie w chwili wjazdu w zakręt.

Głos: `android.speech.tts` przez `flutter_tts` — silnik systemowy, działa
bez zasięgu i bez konta. Odmiana liczebników jest po polsku
(„22 kilometry”, ale „12 kilometrów”).

Lokalizacja: **własny kanał do `android.location.LocationManager`**,
świadomie bez `geolocatora`, który ciągnie `play-services-location`
(patrz „Gotowość na F-Droid”).

## Jazda w grupie

MQTT (Mosquitto), temat `grupa/{uuid}/{rider}`. Dołączenie przez QR/link,
bez rejestracji. Sesja wygasa po N godzinach, **brak trwałego zapisu
pozycji** — to jednocześnie decyzja produktowa i zdjęcie z siebie ciężaru
RODO. Payload ~40 B co 10–15 s przy ruchu, heartbeat 60 s na postoju.
Kompatybilność z protokołem OwnTracks daje darmowych klientów zapasowych.

Alerty: „uczestnik odpadł od grupy", „ktoś stoi >3 min", odległość do
ostatniego w kolumnie.

## Dane

| Artefakt | Narzędzie | Rozmiar (PL) |
|---|---|---|
| `poland-latest.osm.pbf` | Geofabrik | ~1,5–2 GB |
| Graf GH (flex+LM) | GraphHopper import | ~2–4 GB |
| PMTiles do z14 | Planetiler | ~1–2 GB |
| `curvy_corridors.sqlite` | własny skrypt | kilkadziesiąt MB |
| Kafle Valhalli (`tiles.tar`) | `valhalla_build_tiles` + `_extract` | ~80–200 MB / województwo |
| `curvy_corridors_<region>_mobile.sqlite` | ten sam skrypt, `--no-geometry` | kilka MB |
| `poi.sqlite` | osmium + filtr kategorii | kilkaset MB |

Offline na telefonie: podział per województwo. Trasy przecinające granicę
wymagają pobrania sąsiedniego regionu (komunikat w UI, nie cichy błąd).

Katalog `/regions.json` buduje `scripts/regions_index.py`, a zakres każdego
regionu czyta **z nagłówka PMTiles** (127 bajtów, bbox w int32 × 1e7), nie
z listy wpisanej w kod. Gdyby te dwie rzeczy się rozjechały, aplikacja
mówiłaby „trasa mieści się w pobranym regionie” o trasie, której tam nie ma.

Pobieranie idzie po `/tiles/*` i korzysta z HTTP Range: plik rośnie jako
`*.pmtiles.part` i dopiero kompletny ląduje na miejscu docelowym, więc
zerwane 2 GB dociąga się od miejsca zerwania, a przerwane pobieranie nigdy
nie wygląda na gotowe kafle. Serwer bez obsługi Range wymusza start od
zera — sklejenie dwóch różnych wersji pliku byłoby gorsze niż powtórka.

Który region karmi mapę, wybiera użytkownik jawnym przełącznikiem: warstwa
czyta jeden plik PMTiles i aplikacja nie ma jak zgadnąć, który z pobranych
regionów jest teraz właściwy.

**Region to zestaw osobno pobieranych rodzajów** (`RegionKind`), bo każdy
daje co innego i każdy inaczej waży:

| rodzaj | plik | co daje |
|---|---|---|
| `tiles` | `<region>.pmtiles` | mapa jako tło |
| `curvy` | `curvy.pmtiles` | nakładka „mapa krętości” |
| `graph` | `valhalla_<region>.tar` | **liczenie tras bez zasięgu** |
| `corridors` | `curvy_corridors_<region>_mobile.sqlite` | zakręty w trasach offline |

Rozdzielenie jest celowe: graf jest kilkakrotnie większy od reszty i kto
jeździ w zasięgu, ma prawo wziąć samą mapę. Ekran regionów pokazuje
rozbicie rozmiarów i **zmienia obietnicę razem ze stanem** — region bez
grafu mówi „dobierz plik routingu”, region z grafem mówi, że trasy policzą
się bez zasięgu i że będą inne niż te z instancji.

`RegionStore.coverageFor(kind)` istnieje właśnie dlatego: region z samą
mapą zgłaszałby przez `coverage` pokrycie, na podstawie którego wybór
silnika sięgnąłby po routing offline, którego na dysku nie ma.

Cały pipeline w `scripts/`, odpalany z crona co miesiąc.

## Licencje

- **Aplikacja Flutter** — GPLv3. Chroni przed zamkniętym forkiem w sklepie.
- **`profiles/`, schematy danych, skrypty** — Apache-2.0. Chcemy, żeby inne
  projekty (BRouter, OsmAnd) mogły z tego korzystać.
- Dane OSM — ODbL, wymagana atrybucja na mapie i w eksportach GPX.

## Warstwa ostrzeżeń

Fotoradary i miejsca podwyższonego ryzyka. Buduje ją `scripts/hazards.py`,
instancja wystawia jako `/hazards.geojson`, aplikacja pobiera raz na sesję
i przypina do policzonej trasy (`hazardsAlongRoute` w rdzeniu).

Źródła są dobrane **licencją, nie kompletnością**:

| Źródło | Zakres | Licencja |
|---|---|---|
| OSM `highway=speed_camera`, relacje `type=enforcement`, przejazdy kolejowe, `hazard=*` | wszędzie | ODbL, ta sama co kafle |
| GITD/CANARD z dane.gov.pl | Polska | CC0 |

**SCDB.info i Blitzer.de są wykluczone.** Obie bazy (ta sama firma, Eifrig
Media) licencjonują dane wyłącznie do użytku prywatnego i zakazują
przekazywania ich osobom trzecim — czyli dokładnie tego, co robi instancja,
która serwuje warstwę własnym użytkownikom. Nie jest to kwestia ceny.

Przy duplikacie wygrywa GITD: to rejestr urzędu, który te urządzenia stawia,
a nie zapis czyjejś obserwacji sprzed trzech lat. OSM zostaje wszędzie tam,
gdzie rejestru nie ma — poza Polską i przy zagrożeniach, których rejestr
w ogóle nie opisuje.

**Ostrzeżenia o kontroli prędkości dają się wyłączyć osobno** od reszty
(`SettingsStore.enforcementWarnings`), bo w części krajów kierowcy nie wolno
z nich korzystać w czasie jazdy (Niemcy, §23 ust. 1c StVO). Przejazd kolejowy
zostaje ostrzeżeniem niezależnie od tego przełącznika. Instancja może też
po prostu nie wystawiać zasobu — stąd `capabilities.hazards`.

Ostre zakręty liczy sam skrypt z geometrii dróg: miejsce, gdzie **po prostej**
(≥300 m, krętość ≥0.97) zaczyna się ciasny łuk (150 m, krętość ≤0.82).
Serpentyna świadomie się nie kwalifikuje — tam nikt nie jedzie szybko,
a ostrzeżenie co 200 m byłoby szumem. Żadnego dostawcy danych to nie wymaga
i działa w każdym regionie.

Rodzaje da się wybrać (`--kinds`, w pipelinie `HAZARD_KINDS`). Domyślnie bez
przejazdów kolejowych: w samym świętokrzyskim to 1231 z 1861 punktów,
a w skali kraju zdominowałyby warstwę.

Czego **nie** ma i dlaczego: czarnych punktów wypadkowych dla Polski.
Policyjne dane o zdarzeniach są publikowane jako agregaty bez geometrii,
więc nie da się z nich zrobić mapy. Niemiecki Unfallatlas (DL-DE/BY 2.0) ma
punkty i jest kandydatem na później.

## Gotowość na F-Droid

Publikacja w F-Droid wymaga braku zależności zamkniętych. Konsekwencje
podejmowane **teraz**, nie później:

- lokalizacja przez `LocationManager` / GMS-free plugin, nie Google Play Services
- mapy MapLibre, nigdy Mapbox SDK (licencja). W praktyce klient używa
  `flutter_map` + `vector_map_tiles_pmtiles` — to czysty Dart, renderuje
  style w formacie MapLibre i czyta PMTiles bez tileservera, więc spełnia
  ten wymóg bez natywnych zależności.

  Konsekwencja, którą trzeba znać: **`flutter_map` nie ma pochylenia
  kamery.** Widok izometryczny w nawigacji jest robiony perspektywą
  (`Matrix4`) nałożoną na gotową, płaską mapę — wygląda jak pochylenie,
  ale nim nie jest: etykiety pochylają się razem z mapą, a dotknięcia
  w tym trybie przeliczają się tylko przybliżenie. Prawdziwe pochylenie
  (i etykiety stojące pionowo, i budynki 3D) wymaga MapLibre Native
  przez `maplibre_gl` — to dalej FOSS i F-Droid to przyjmie, ale wchodzą
  natywne biblioteki dla każdej platformy i drugi renderer stylów.
  Decyzja do podjęcia dopiero, gdy sama perspektywa okaże się za mało
- `usesCleartextTraffic` jest włączone, bo typowa instancja domowa stoi
  pod `http://192.168.x.x:8080`. Ograniczyć tego do prywatnych zakresów
  się nie da — adres podaje użytkownik
- **silnik offline budowany ze źródeł**, nie z gotowego AAR-a. Istnieje
  `io.github.rallista:valhalla-mobile` na Maven Central, ale to blob,
  którego F-Droid nie zbuduje — a jego API jest JNI, więc wymuszałoby
  MethodChannel i osobną drogę na iOS. Valhalla wchodzi jako submoduł
  przypięty SHA, razem z zależnościami; **zero `FetchContent`**, bo F-Droid
  buduje bez dostępu do sieci
- `sqlite3_flutter_libs` kompiluje amalgamację SQLite ze źródeł (z R-tree),
  więc baza korytarzy na telefonie też nie wnosi żadnego bloba
- brak Firebase — crash reporting przez ACRA lub żaden
- push nie jest potrzebny (grupa działa na MQTT)

Google Play jako kanał równoległy, F-Droid jako kanał wiarygodności
w środowisku open source.

## Roadmapa

| Faza | Zakres | Stan |
|---|---|---|
| 0 | Pipeline danych, docker-compose, CI, licencje, CONTRIBUTING | **gotowe** |
| 1 | Mapa + waypointy + routing zdalny + 5 profili + eksport GPX | **gotowe** (kafle → faza 2) |
| 2 | Nawigacja, TTS PL, offline PMTiles, mapa krętości | **gotowe** — nawigacja, TTS, kafle, mapa krętości, pobieranie regionów z wznawianiem |
| 3 | Generator pętli, offline routing | generator wpięty w UI (trzy warianty); korytarze **na urządzeniu** (`SqliteCorridorSource`); cała warstwa Dart routingu offline gotowa i przetestowana (profile, kształtowanie trasy korytarzami, zapytanie/odpowiedź Valhalli, wybór silnika, UI). **Zostaje warstwa natywna**: `libvalhalla_ffi.so` i `ValhallaFfiActor` |
| 4 | Warstwa AI, udostępnianie tras linkiem | **gotowe** — planowanie zdaniem (`/ai` + `/poi`), link z planem, otwieranie linku z systemu |
| 5 | Jazda w grupie, start prac nad iOS | — |

Generator pętli powstał wcześniej, niż zakładała kolejność faz: jest czystą
logiką, więc dało się go napisać i przetestować razem z rdzeniem, bez
czekania na UI i offline'owy routing. Wpięcie go w planer poszło tą samą
drogą — składa pętlę ze zwykłych zapytań o trasę, więc nie wymaga od
instancji zdolności `round_trip` i działa na każdym silniku, który umie
policzyć trasę przez punkty.
