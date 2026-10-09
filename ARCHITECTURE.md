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
   │       → geocode SQLite   │
   └──────────────────────────┘
```

## Rdzeń nie układa zdań

`moto_core` nie wie o Flutterze, MQTT, GPS-ie ani FFI — i tak samo **nie wie
o polszczyźnie**. Wszystko, co użytkownik ma zobaczyć albo usłyszeć, wychodzi
z rdzenia jako **wartość z parametrami**, a zdanie powstaje w `app/lib/src/text/`.

| rdzeń oddaje | zamiast | zdanie składa |
|---|---|---|
| `RoutingReason` (25 wariantów, `sealed`) | komunikatu w `RoutingException` | `MessagePhrases.routing` |
| `AiReason`, `TripNote` (`sealed`) | komunikatu w `AiException`, `List<String> notes` | `MessagePhrases.ai`, `.tripNote` |
| `Announcement` (`sealed`) | gotowego zdania z `NavigationSession` | `Phrases.announcement` |
| `RouteNote`, `HazardKind`, `CoverageResult`, `GroupAlert` | getterów `.message` / etykiet | `MessagePhrases.routeNote`, `HazardPhrases`, `StatusPhrases` |
| `RouteProfile.id` + `needsWarning` | polskich nazw profili | `MessagePhrases.profileLabel`, `.profileDescription`, `.profileWarning` |
| `SolarClock.arrivesAfterDark` + `sunsetLocal` | `darknessWarning()` | `MessagePhrases.darkness` |
| `WaypointKind`, `isAtPlace` | `waypointDisplayLabel`, „k. Łopuszno” | `MessagePhrases.waypointLabel`, `.nearPlace` |
| `OpeningHours.isOpen` | `closedUntilMessage()` | `MessagePhrases.closedNow` |
| `GpxImportException(GpxProblem)` | polskiego `FormatException` | ARB (`gpxEmpty`, `gpxNotGpx`…) |

Ostatnie cztery wiersze to wycieki znalezione w fazie 7, przy dokładaniu
drugiego języka: rdzeń składał tam gotowe polskie zdania, a angielski
interfejs pokazywałby je bez zmian. Ta sama zasada obowiązuje warstwę danych
aplikacji: `RegionStore.error` to `RegionError`, `GroupLinkState` niesie
`GroupLinkProblem`, `TrackStore.save` oddaje `TrackStoreWarning`.

`sealed` nie jest ozdobą: aplikacja tłumaczy przez `switch` po typie, więc
**kompilator wyłapuje brakujące tłumaczenie**. Dołożenie powodu w rdzeniu bez
zdania w aplikacji nie przejdzie `dart analyze`. Przy dwóch językach i ~40
powodach to jedyna obrona, która nie polega na czyjejś pamięci.

Twardym testem tej granicy jest `packages/moto_core/pubspec.yaml`: sekcja
`dependencies:` ma zostać **pusta**. Gdyby do rdzenia trafiło `intl`, znaczyłoby
to, że zdania wróciły.

**Co zostaje w rdzeniu po polsku i dlaczego:**

- Wyjątki, które nigdy nie docierają do użytkownika: `ArgumentError`
  („Pętla poniżej 10 km nie ma sensu”), `StateError`, `FormatException`
  z `route_link.dart` i `group_link.dart` — aplikacja woła je wyłącznie przez
  `tryParse`, więc treść widzi tylko programista. Zostają w języku kodu.
- `toString()` do logu (`LoopScore`).
- Treść pliku GPX (`Punkt pośredni`, opis trasy) — to zawartość pliku
  wymienianego z innymi programami, nie interfejs.
- Prompt systemowy w `openai_provider.dart` — osobna sprawa: nie jest tekstem
  UI, tylko instrukcją dla modelu. Język opisu trasy dostaje jako
  **parametr** (`OpenAiCompatibleProvider.language`), a nie tłumaczenie.

### Mowa nawigacji nie idzie do ARB

Reszta interfejsu — tak; zapowiedzi nawigacji — nie, i to jest decyzja, nie
przeoczenie. Polszczyzna wymaga rządu przyimka („w prawo w **Kwiatową**”,
biernik), a ICU, na którym stoi format ARB, nie odmienia rzeczowników.
Przepisanie szablonów tak, żeby nazwa ulicy została w mianowniku, byłoby
regresją w podstawowym języku produktu — a ten generator powstał właśnie po to,
żeby zapowiedzi nie brzmiały jak tłumaczenie dosłowne.

Stąd `ManeuverPhrases` i `HazardPhrases`: interfejsy w `app/lib/src/text/`,
implementacja per język w Darcie. Dwadzieścia zdań mowy na język kosztuje mniej
niż utrata tej jakości.

### Dwie warstwy tekstu

| co | gdzie | dlaczego tam |
|---|---|---|
| statyczne napisy widgetów (przyciski, tytuły, podpowiedzi) | `app/lib/l10n/app_<język>.arb` → `AppLocalizations` | zwykłe tłumaczenie, ICU wystarcza; szablonem jest polski |
| zdania z typów rdzenia, mowa nawigacji, stan grupy | `app/lib/src/text/<język>_phrases.dart` → `Phrases` | odmiana rzeczowników, wyczerpujący `switch` po typach rdzenia |

Widget bierze `AppLocalizations.of(context)` i `Phrases.of(context)`. Modele
nie znają `BuildContext`, więc trzymają komunikat jako **przepis**
(`String Function(Phrases)`), a getter składa zdanie przy odczycie — po
zmianie języka nawet wiszący już komunikat przerenderuje się w nowym.
`Phrases` dla modeli (`PlannerModel`, `GroupController`) ustawia `main.dart`
przy każdej zmianie języka; `NavigationController` dostaje je od ekranu jazdy
przy przebudowie. Głos idzie za językiem: `Phrases.speechLocale` trafia do
`TtsSpeaker.language`.

Język: wymuszony w ustawieniach (`SettingsStore.languageCode`, ekran
„Wygląd”) albo pierwszy obsługiwany z listy języków systemu; w jego braku
**angielski**, nie polski — obcokrajowiec w Bieszczadach lepiej zrozumie
angielski. Testy widgetowe chodzą po polsku (`test/flutter_test_config.dart`),
angielski ma własny `l10n_test.dart`, który pilnuje też kompletności ARB
i tego, że w angielskim nie zostało żadne polskie zdanie.

Dodanie języka: `app_<język>.arb`, klasy `*Phrases` dla tego języka, wpis
w `phrasesFor` i `supportedLocales`, wpis w `CFBundleLocalizations` (iOS).
Szczegóły w `CONTRIBUTING.md`.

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
| ValhallaActor | `ValhallaFfiActor` ✓ (`dart:ffi`, izolata robocza) | Android (arm64); iOS (arm64, od 16.4) | 3 |
| CorridorSource | `HttpCorridorSource` ✓ (instancja `/corridors`) | wszystkie | 3 |
| CorridorSource | `SqliteCorridorSource` ✓ (baza na telefonie) | wszystkie | 3 |
| AiProvider | `OpenAiCompatibleProvider` ✓ | wszystkie | 4 |
| AiProvider | `NoopAiProvider` ✓ | wszystkie | 1 |
| TileProvider | PMTiles przez `vector_map_tiles_pmtiles` ✓ | wszystkie | 1 / 2 |
| PoiSource | `HttpPoiSource` ✓ (instancja `/poi`) | wszystkie | 4 |
| Geocoder | `PhotonGeocoder` ✓ (instancja `/geocode`) | wszystkie | 4 |
| GroupTransport | `MqttGroupTransport` ✓ (MQTT po WebSockecie) | wszystkie | 5 |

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

## Start bez zasięgu

Aplikacja nie ma kont ani logowania, więc jedyną bramką startową było
`GET {instancja}/instance.json`. Bez odpowiedzi nie powstawał `PlannerModel`,
a bez niego nie było mapy — także wtedy, gdy kafle, graf Valhalli i baza
korytarzy leżały już pobrane na telefonie. Cały tryb offline był na miejscu,
a wejście do niego prowadziło przez sieć.

Dlatego trwały jest **adres i ostatnia udana odpowiedź** (`instance_url`
i `instance_json` w `SettingsStore`). Przy starcie idzie sonda z własnym,
krótkim timeoutem (4 s w `_probeTransport`, przy 30 s zwykłego transportu —
pół minuty jest właściwe dla trasy przez pół kraju, nie dla ekranu
startowego). Gdy instancja odpowie, zdolności są świeże; gdy nie —
aplikacja wstaje z zapamiętanego opisu i mówi o tym wprost („· offline”
przy nazwie instancji). Zapamiętany opis to surowy tekst odpowiedzi,
a nie własny serializator: wraca przez to samo `InstanceConfig.fromJson`,
co odpowiedź z sieci.

Powrót na instancję jest ręczny (przycisk przy znaczniku) i przy powrocie
aplikacji z tła — bez odpytywania w pętli, które w trasie budziłoby radio
po informację, po którą nikt w tej chwili nie sięga. Gdy odpowiedź jest
identyczna z zapamiętaną, planer **nie** jest przebudowywany: powstaje raz
i trzyma ułożone punkty trasy.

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

- **`curvy_hills` offline nie istnieje.** Valhalla nie zna `average_slope`
  i nie ma kosztu po nachyleniu dla `motorcycle` (`use_hills` jest tylko
  rowerowo-pieszy), a korytarze nie mają wysokości — nie ma czym premiować
  serpentyn. Stąd `degraded_to: "curvy"` i zdanie w UI. Raster wysokości
  tego **nie** odblokowuje: pozwala policzyć przewyższenia gotowej trasy,
  ale nie wpływa na wybór drogi. Żeby cofnąć zejście, trzeba kolumny
  wysokości w bazie korytarzy i kryterium deniwelacji w `CorridorShaper`.
- **`backroads` działa innym mechanizmem.** GraphHopper karze `road_class`
  per krawędź; Valhalla ma jedno globalne `use_highways`, nieodróżniające
  wojewódzkiej od powiatowej. Trasa będzie mniej boczna.
- **Przewyższenia liczymy sami, z rastra.** Valhalla nie podaje ich
  w `/route`, a jej `elevation_interval` i tak wymagałby danych
  wysokościowych na telefonie — więc region niesie własny raster
  (`scripts/elevation_index.py`), a `ValhallaRoutingProvider` próbkuje go
  po gotowej geometrii. Oczko 9″ (~280 m) wobec pełnego SRTM na instancji:
  liczba jest **przybliżona**, a nie zmyślona, i ekran „Routing bez
  zasięgu” mówi to wprost. Bez pobranego rastra `ascendM` zostaje `null`.
- **Udział dróg głównych jest liczony węziej.** Online to `road_class`
  per krawędź, czyli `{motorway, trunk, primary}`. Offline zostaje flaga
  `highway` manewru, ważona jego długością — obejmuje autostrady
  i ekspresówki, ale **nie drogi krajowe**. Klasy drogi w `/route` nie ma
  (jest w `/trace_attributes`, którego przez FFI nie wystawiamy: nowy symbol
  to rebuild obu bibliotek i drugie pełne zapytanie na każdy z 16 wariantów
  pętli). Liczba jest więc porównywalna między trasami offline, a nie
  z trasą z instancji. Gdy silnik flagi w ogóle nie podał — `null`, nie zero.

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

1. `R = D / (2π) × k`, gdzie `k = 0.55` — **zmierzone**, patrz niżej
2. 4–6 punktów na okręgu, losowy offset kąta startowego
3. **snap wg wybranego trybu** (`LoopAnchors`) w promieniu **R/2**,
   w granicach 3–15 km
4. routing przez punkty profilem `curvy`
5. scoring: odchyłka dystansu, średnia krętość, udział dróg głównych,
   kara za powtórzone odcinki
6. 15–20 kandydatów → **odsiew powyżej progu powtórek** → 3 najlepsze

### Kalibracja `k` i promienia snapowania

Pomiar z października 2026 (`packages/moto_core/tool/calibrate_loop.dart`,
lokalna instancja ze świętokrzyskim): 6 startów w głębi województwa × pętle
60/100/150 km × `k` od 0,30 do 0,90, 8 wariantów na pomiar, mierzony wariant,
który użytkownik widzi jako pierwszy.

| snap | najlepsze `k` | mediana odchyłki | p90 | uwagi |
|---|---|---|---|---|
| stały 15 km (do fazy 6) | 0,45 | 7,5% | 84% | p90 70–138% dla **każdego** `k` |
| R/2, 3–15 km | 0,55 | 5,1% | 12,5% | znak przechodzi przez zero między 0,50 a 0,55 |
| R/2, 3–15 km | 0,65 (stare) | 3,2% | 20,8% | |

Najważniejszy wniosek nie dotyczy `k`, tylko snapu. Przy stałych 15 km
i pętli 100 km (okrąg ~10 km) kotwica uciekała do krętego korytarza dalej od
startu niż sam okrąg, więc `k` przestawał cokolwiek sterować, a co dziesiąta
pętla wychodziła niemal dwa razy dłuższa od zamówionej. Skalowany snap
przywraca zależność dystansu od `k` i przy okazji zmniejsza udział powtórek
(mediana 17–19% zamiast 20–25%).

Z kandydatów przy snapie skalowanym wybrane jest 0,55, a nie 0,65 z niższą
medianą: dla kierowcy liczy się ogon. Pętla o 30 km za długa psuje dzień
bardziej niż 3 km różnicy w typowym przypadku.

Ograniczenia pomiaru: jedno województwo (bez prawdziwych gór i bez nizin
północy), sześć pomiarów na komórkę, brak pętli 250 km (graf jednego
województwa ich nie pomieści). Krótkie pętle (60 km) dalej przestrzeliwują
o kilkanaście procent, a długie (150 km) lekko niedostrzeliwują. Jeśli
powtórka na większym grafie to potwierdzi, następnym krokiem jest `k`
zależne od dystansu, a nie jedna liczba.

### Czym obsadzamy okrąg (`LoopAnchors`)

Wybór charakteru, nie strojenie tego samego wyniku — te same 100 km z tego
samego miejsca dają trzy różne wycieczki:

| Tryb | Snap do | Wymaga |
|---|---|---|
| `corridors` | krętych odcinków z bazy | `curvy_corridors` |
| `places` | miast, miasteczek i wsi | `/geocode/near` |
| `circle` | niczego — punkt zostaje na okręgu | — |

Tryb bez pokrycia w instancji jest w arkuszu **wyszarzony, nie ukryty**:
inaczej nie widać, że aplikacja umie więcej, niż ten serwer daje.

### Próg powtórek

Sama kara w scoringu nie wystarczała. Powtórki ważą teraz tyle, co dystans
i krętość (0,30 zamiast 0,15), ale przy starcie w ślepym końcu doliny
**każdy** kandydat ma ich dużo i ranking i tak pokazywał pętlę z 48% trasy
przejechanej dwa razy — czyli jazdę tam i z powrotem podaną jako pętlę.

Dlatego twardy sufit `maxRepeatShare = 0.35` odsiewa takie warianty
z listy. Gdy nie zostaje nic, wracają najlepsze z flagą
`LoopCandidate.overRepeatLimit`: pusta lista byłaby gorsza (kierowca stoi
na poboczu i chce jechać), więc UI pokazuje je z ostrzeżeniem i mówi
wprost, że z tego miejsca się nie da.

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

### Krętość samej trasy

Warstwa pod trasą odpowiada na pytanie „którędy warto jechać", ale po
policzeniu trasy linia ją zasłania — a kolory pod spodem i tak dotyczą dróg
**obok** trasy, nie jej samej. Dlatego przy włączonej mapie krętości trasa
koloruje się sama: `curvatureRuns()` w rdzeniu tnie ją na odcinki tym samym
oknem 250 m i tymi samymi progami, co `curvature_index.py`, a rysowane są
tym samym kolorem, co legenda. Test pilnuje, żeby progi się nie rozjechały —
trasa mówiąca co innego niż mapa pod nią byłaby gorsza niż brak koloru.

Liczy się to z geometrii, więc działa bez zasięgu i bez kafli krętości —
czyli dokładnie tam, gdzie warstwa i tak by nie pomogła. Odcinek prosty
zostaje kolorem trasy: brak krętości to brak wyróżnienia, a nie czwarty
kolor do odczytania.

## Geokoder (wyszukiwarka miejsc)

Dwa pytania, jeden endpoint: `/geocode?q=` to „gdzie jest to, co wpisałem",
a `/geocode/near?lat=&lon=&radius=` to „co tu jest" — miejscowości
w promieniu, z `rank` (0 miasto … 4 przysiółek) i `population`. Drugiego
używa generator pętli w trybie `places`; goły Photon go nie ma i odpowiada
404, więc `HttpPlaceSource` zwraca wtedy pustą listę zamiast rzucać, a tryb
jest w UI wyszarzony.

Pole „szukaj" w plannerze woła `/geocode` i dostaje GeoJSON w kształcie
Photona. Klientem jest `PhotonGeocoder` z rdzenia i **nie wie**, co stoi
po drugiej stronie — instancja może podać jedno z dwóch:

| źródło | kiedy |
|---|---|
| `scripts/geocode_server.py` (domyślnie) | indeks liczony z regionalnego `.osm.pbf`, kilka MB |
| Photon (profil `full`) | gdy ktoś ma miejsce i chce pełnego geokodera |

Domyślnie stoi własny indeks, bo Photona **nie da się postawić na
region**: zrzuty są publikowane per kontynent (Europa to 12,9 GB JSONL
i kilkadziesiąt GB indeksu po imporcie), a zapytanie o pojedynczy kraj
kończy się 404 na mirrorze. Instancja rozwożąca jedno województwo
płaciłaby za geokoder kilkaset razy więcej miejsca niż za wszystkie
pozostałe dane razem wzięte.

Cena tej decyzji: własny indeks zna miejscowości, nazwane obiekty
i ulice, ale **nie zna numerów domów** i nie ma rozmytego dopasowania
literówek. Dla planowania trasy motocyklowej to wymiana korzystna —
punkt startowy bierze się z GPS-a albo z mapy, a celem jest miejscowość,
przełęcz albo zamek. Kto potrzebuje adresów, przełącza `reverse_proxy`
w `Caddyfile` na Photona; aplikacja tej zmiany nie zauważy.

Bez indeksu (i bez Photona) instancja nie deklaruje zdolności
`geocoding`, a aplikacja **chowa wyszukiwarkę** zamiast wysyłać
zapytania tam, gdzie nikt nie odpowiada.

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

## Wygląd: jeden system, nie siedem ekranów

Wszystko, co widać, bierze kolor, odstęp i czas animacji z `app/lib/src/ui/`:

- `tokens.dart` — skala odstępów, promienie, cele dotykowe (**52 dp**, nie
  domyślne 40: celuje w nie palec w rękawicy), czasy animacji oraz
  `MotoTokens` jako `ThemeExtension` na kolory, których nie ma w
  `ColorScheme`: linia trasy, jej obwódka, odcinek przejechany, kropka
  pozycji, ostrzeżenie, tarcza ograniczenia. Wcześniej siedziały wprost
  w widgetach (`Colors.white`, `black38`, `green.shade700`) i ciemny motyw
  dostawał białe obwódki na czarnej mapie;
- `palettes.dart` — **dwie palety**: „Ziemia” (dotychczasowy brąz) i
  „Azymut” (grafit z bursztynem, mocniejszy kontrast na ciepłych kaflach).
  Wybór jest ustawieniem, a nie decyzją w kodzie, bo rozstrzyga się go
  patrząc na mapę w słońcu, nie na próbkę w edytorze;
- `theme.dart` — `motoTheme()` ustala raz to, co każdy widget wcześniej
  dobierał sobie sam (wysokość przycisku, promień arkusza, kształt pola).
  Osobno `motoDrivingTheme()`: ekran jazdy ma **własną jasność**, wyliczaną
  z pory doby i pozycji (`SolarClock` w rdzeniu, wzór astronomiczny, bez
  sieci). Telefon w uchwycie w pełnym słońcu ma świecić jasno mimo
  ciemnego motywu systemu, a po zmierzchu zgasnąć mimo jasnego — nikt nie
  grzebie w ustawieniach o zmierzchu, w kasku, na poboczu;
- `components/` — komponenty wspólne dla planera i nawigacji (przycisk
  mapy, znacznik ostrzeżenia, tarcza ograniczenia, baner stanu). Były po
  dwa razy, w dwóch plikach, i po cichu się rozjeżdżały.

Układ obu ekranów z mapą jest **nakładkowy**: mapa idzie przez cały ekran,
a dane pływają nad nią. W planerze dolny arkusz ma trzy stany (akcja →
podsumowanie → punkty i warianty), a kadr trasy liczy margines z jego
aktualnej wysokości, zamiast ze stałej. Ekran jazdy stracił cztery pasy
ułożone nad mapą na rzecz jednej karty manewru — przy komplecie pasów
mapie zostawało niecałe pół wysokości, co w izometrii znaczyło „widzisz
drogę na sto metrów przed sobą”.

### Układ poziomy (faza 8)

Nawigacje motocyklowe z Androidem mają ekran szeroki i niski: 5" 800×480
(533×320 dp), paski 1280×480 i 1920×720 (960×360 dp). Do tego telefon bokiem
na uchwycie (~844×390 dp). Układ nakładkowy z pionu nie skaluje się tam
w dół — karta manewru nad mapą i pasek pod nią zostawiały mapie kilka
centymetrów wysokości.

- **Decyduje rozmiar, nie orientacja systemu.** `MotoLayout.of(context)`
  (`ui/layout_mode.dart`) daje układ poziomy, gdy ekran jest szerszy niż
  wyższy **i** niższy niż 600 dp. Tablet w poziomie zostaje na zwykłym
  układzie, bo ma miejsce; domyślne 800×600 testów widgetowych też —
  stare testy nie zmieniły znaczenia.
- **Ekran jazdy: panel z lewej, mapa w reszcie.** Panel (36% szerokości,
  30% na paskach ≥ 2,2:1, zawsze 260–380 dp) niesie te same kawałki co
  pion — kartę manewru w wersji `compact`, postęp, pasy ostrzeżeń
  i grupy — a u dołu przypięty `_BottomBar(panel: true)`: statystyki
  ściskane `FittedBox`em zamiast zawijane, prędkość, „Koniec”
  i atrybucja ODbL. Górna część panelu przewija się, dół nie. Przyciski
  (widok, wyciszenie, nagrywanie; zoom dopiero od 400 dp wysokości)
  stoją przy prawej krawędzi mapy, powrót „Wróć do mnie” w jej lewym
  dolnym rogu. Mapa ma własny `ClipRect`, więc izometria z zapasem
  rysowania nie wylewa się pod panel.
- **Wcięcie systemowe doliczane do panelu** (`MotoLayout.panelExtent`).
  Telefon bokiem ma z lewej wyspę (~59 dp na iPhonie); liczone bez niej
  `SafeArea` zjadała szerokość treści i podsumowanie trasy kurczyło się
  do kilku pikseli. W kompaktowej karcie manewru dystans stoi obok glifu,
  zdanie pod nimi w najwyżej dwóch liniach, a tarcza ograniczenia przeszła
  do dolnego paska, obok prędkości.
- **Planer: panel zamiast arkusza.** Zatrzaski `DraggableScrollableSheet`
  liczone w ułamkach wysokości degenerują na 320 dp, więc w poziomie
  ta sama treść (`PlannerSheet`) stoi w panelu z lewej i przewija się
  sama. Pasek górny, chipy, legendy i kadr trasy (`_kadrPadding`)
  zaczynają się za panelem. Kolumna przycisków mapy dostaje górną granicę
  pod paskiem i zawija się `Wrap`em w drugą kolumnę, zamiast wjeżdżać
  pod pasek.
- **Orientacja jako ustawienie.** „Wygląd” → auto / poziomo / pionowo,
  stosowane przez `SystemChrome.setPreferredOrientations` od startu
  aplikacji. Na nawigacji albo uchwycie „Poziomo” blokuje obrót na
  wyboju — zmiana całego układu w ruchu jest gorsza niż zły układ.

Pozostałe ekrany (ustawienia, grupa, biblioteka) w poziomie tylko się
nie łamią; arkusze modalne trzyma domyślny limit szerokości Material 3
(640 dp). Testy: `layout_landscape_test.dart` (nawigacja, macierz
czterech ekranów × dwie czcionki, wybór orientacji) i grupa „planer
w poziomie” w `layout_phone_test.dart`.

Komunikat, który jest **właściwością trasy** (poza pobranym regionem,
policzone na telefonie, pętla bez korytarzy), zostaje na ekranie jako
baner. SnackBar zostaje tam, gdzie mówi o zdarzeniu sprzed sekundy —
przy cofnięciu skasowanego punktu.

## Jazda w grupie

MQTT (Mosquitto), temat `grupa/{uuid}/{rider}`. Dołączenie przez QR/link,
bez rejestracji. Zaproszenie wygasa po **ośmiu godzinach** (jeden dzień
jazdy), a broker stoi z `persistence false` — **żadna pozycja nie ląduje na
dysku**. To jednocześnie decyzja produktowa i zdjęcie z siebie ciężaru RODO.
Payload ~40 B co 12 s przy ruchu, heartbeat 60 s na postoju. Kompatybilność
z protokołem OwnTracks daje darmowych klientów zapasowych.

Alerty: „uczestnik odpadł od grupy", „ktoś stoi >3 min", „nie daje znaku
życia", odległość do ostatniego w kolumnie. Wszystkie z potwierdzeniami
i histerezą, jak zjazd z trasy w nawigacji — jedna zgubiona wiadomość
w tunelu nie ma prawa ogłosić, że ktoś odpadł.

Podział warstw jest ten sam, co przy nawigacji: `GroupSession` w rdzeniu to
czysta funkcja stanu (kadencja publikacji, kolumna, wygaszanie), a
`GroupTransport` jest jedynym miejscem, które wie o MQTT. Całość testuje się
bez brokera i bez telefonu.

Rozstrzygnięcia, które wyszły z pisania tej warstwy:

- **QoS 0, nigdy 1.** `retain_available false` i tak zabrania retain,
  a przy `max_queued_messages 100` QoS 1 dostarczyłby po powrocie zasięgu
  pozycję sprzed dwóch minut — czyli kłamstwo na mapie. Pozycja jest próbką,
  którą i tak zastąpi następna za kilkanaście sekund;
- **keepalive 45 s** przy brokerowym `max_keepalive 120`: bindowanie NAT
  w sieci komórkowej pada wcześniej niż limit brokera;
- **podprotokół WebSocketa `mqtt`, ustawiony ręcznie.** Domyślna lista
  `mqtt_client` zawiera `mqttv3.1`, którego Mosquitto na listenerze
  `protocol websockets` odrzuca już w handshake'u. To jest najczęstsza
  przyczyna „działa po 1883, nie działa przez Caddy", a komunikat błędu nic
  o tym nie mówi;
- **„ostatnia wola" nie usuwa uczestnika z sesji.** LWT idzie w formacie
  OwnTracks (`_type: lwt`), więc widzą go klienci zapasowi, ale rdzeń
  odrzuca go jako „nie pozycję" — usunięcie jest osobnym strumieniem
  `departures` po stronie transportu. Rdzeń nadal nie zna pojęcia last will;
- **adres brokera wyprowadzamy z adresu instancji** (`https → wss`,
  `http → ws`), bo `endpoints.mqtt_ws` jest ścieżką względną. Port brokera
  wpisany na sztywno w `instance.json` jest błędny u każdego poza autorem
  instancji;
- **identyfikator klienta MQTT ≠ identyfikator uczestnika.** Losowy człon
  doklejamy raz na dołączenie, a nie na próbę połączenia: ponowienie po
  tunelu ma wykopać własnego ducha, ale dwa telefony tej samej osoby nie
  mogą wykopywać się nawzajem w pętli.

Gdzie to widać: osobny ekran „Grupa" (kolumna, alerty, zaproszenie z kodem
QR), znaczniki uczestników na mapie planera i na ekranie jazdy oraz alerty
czytane tym samym głosem, co manewry. Podział komunikatów jest ten sam, co
w reszcie aplikacji: stan połączenia to **baner** (właściwość), alert
w trakcie jazdy to **pas** znikający po 20 s (zdarzenie), a SnackBar nie
wchodzi na ekran jazdy w ogóle — zakrywa dolny pasek i nie da się go zamknąć
w rękawicy.

### Pozycja przy zgaszonym ekranie

Bez tego kolega, który schowa telefon do kieszeni, znika reszcie grupy
z mapy po 90 sekundach jako „przestarzały" — funkcja wygląda na zepsutą
dokładnie wtedy, gdy działa.

Na Androidzie robi to **usługa pierwszoplanowa** (`LocationService`) ze
stałym powiadomieniem; nasłuch odbiornika przenosi się wtedy z `MainActivity`
do usługi, bo listener przypięty do ekranu gaśnie razem z nim. W danej chwili
nasłuchuje dokładnie jedno z dwojga. Na iOS wystarcza `UIBackgroundModes:
location` plus `allowsBackgroundLocationUpdates` — z niebieską plakietką,
która mówi użytkownikowi wprost, że coś czyta jego położenie.

**`ACCESS_BACKGROUND_LOCATION` świadomie nie ma**, tak samo jak zgody
`Always` na iOS: usługa startuje z pierwszego planu (użytkownik właśnie
dołączył do grupy albo ruszył w trasę), więc system ich nie wymaga. To jedno
uprawnienie mniej do audytu przed F-Droidem i brak osobnego przeglądu
„background location" w sklepach. Pilnuje tego CI.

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
| `geocode_<region>.sqlite` | własny skrypt (`geocode_index.py`) | kilka MB |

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
- **skanowanie kodów QR przez `camera` + `zxing2`, nigdy `mobile_scanner`.**
  Ta ostatnia ciągnie `com.google.mlkit:barcode-scanning`, czyli blob
  z repozytorium Google — koniec drogi do F-Droida. `camera_android_camerax`
  stoi na androidx (zero Play Services), a dekoder jest czystym Dartem, więc
  cały tor skanowania testuje się bez telefonu
- jazda w grupie na `mqtt_client` — czysty Dart, MIT, zero zależności
  natywnych. Kod QR z zaproszeniem rysuje `qr_flutter`, też czysty Dart
- lista zakazanych pakietów jest **sprawdzana w CI** (job „Licencje"), a nie
  pamiętana przez recenzenta: każda z nich wchodzi do projektu jako „tylko
  jedna wtyczka"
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
| 3 | Generator pętli, offline routing | **gotowe** — generator wpięty w UI (trzy warianty); korytarze **na urządzeniu**; cała warstwa Dart; `libvalhalla_ffi.so` z Valhalli ze źródeł (submoduł, arm64, 7,0 MB po strippingu) i `ValhallaFfiActor` w izolacie roboczej; kafle routingu w `build-data.sh`; na iOS `valhalla_ffi.xcframework` zbudowany i wlinkowany w aplikację (binarka Runnera 8,9 MB, cztery symbole na miejscu) — **kosztem progu iOS 16.4**, bo poniżej 16.3 Apple nie daje `std::to_chars`, którego wymaga `std::format` z Valhalli. **Nie uruchomione na fizycznym urządzeniu** |
| 4 | Warstwa AI, udostępnianie tras linkiem | **gotowe** — planowanie zdaniem (`/ai` + `/poi`), link z planem, otwieranie linku z systemu |
| 5 | Jazda w grupie, start prac nad iOS | **gotowe** — grupa po MQTT (ekran, znaczniki na obu mapach, alerty głosem, zaproszenie linkiem i kodem QR ze skanerem), pozycja przy zgaszonym ekranie na obu platformach; iOS ma komplet kanałów platformowych i buduje się w CI. **Nie sprawdzone na fizycznych urządzeniach** |
| 6 | Braki w danych trasy | **gotowe** — przewyższenia offline z własnego rastra (`elevation_index.py`, ~0,8 MB na województwo, oczko 9″), udział dróg głównych offline z flagi `highway` manewrów, geokoder z numerami domów (za flagą) i odpornością na literówki, harness kalibracji `k` dla generatora pętli |
| 7 | Kalibracja pętli, drugi język | **gotowe** — `k` zmierzone (0,55) i snap skalowany z promieniem okręgu (p90 odchyłki dystansu z 83% do 12,5%); interfejs po angielsku: ARB dla widgetów, `En*Phrases` dla mowy i komunikatów, wybór języka w „Wyglądzie”, głos w języku interfejsu, język opisu AI jako parametr; rdzeń oczyszczony z ostatnich gotowych zdań. **Pomiar `k` tylko na świętokrzyskim, angielski bez korekty native speakera** |
| 8 | Tryb poziomy | **gotowe** — `MotoLayout` z rozmiaru ekranu; ekran jazdy z panelem bocznym (karta manewru, postęp, ostrzeżenia, prędkość, „Koniec”, atrybucja) i przyciskami przy krawędzi mapy; planer z panelem zamiast arkusza; wybór orientacji w „Wyglądzie”. Testy na 533×320, 844×390, 960×360 i 1280×480 przy czcionce ×1,0 i ×1,3. **Nie sprawdzone na fizycznej nawigacji motocyklowej** |

Generator pętli powstał wcześniej, niż zakładała kolejność faz: jest czystą
logiką, więc dało się go napisać i przetestować razem z rdzeniem, bez
czekania na UI i offline'owy routing. Wpięcie go w planer poszło tą samą
drogą — składa pętlę ze zwykłych zapytań o trasę, więc nie wymaga od
instancji zdolności `round_trip` i działa na każdym silniku, który umie
policzyć trasę przez punkty.
