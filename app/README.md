# Aplikacja (Flutter)

Licencja: **GPL-3.0** (patrz `LICENSE` w korzeniu repo).
Stan: faza 4 zamknięta, faza 3 na ostatniej prostej — planer, nawigacja,
regiony offline, pętle, planowanie zdaniem, podawanie tras linkiem oraz
korytarze i cała warstwa Dart routingu bez zasięgu. Brakuje biblioteki
natywnej silnika.

## Podział na warstwy

```
packages/moto_core/     logika domenowa, ZERO Fluttera, testowana bez emulatora
app/lib/src/data/       HTTP, ustawienia, /instance.json, assety profili
app/lib/src/map/        styl mapy i warstwa kafli PMTiles
app/lib/src/planner/    stan planera, ekran mapy, eksport GPX i linkiem
app/lib/src/navigation/ pozycja, TTS, ekran jazdy
app/lib/src/settings/   podłączanie instancji, regiony offline, warstwa AI
```

Reguła, której nie wolno obchodzić: **aplikacja nie woła silnika routingu
bezpośrednio**. Wszystko idzie przez `RoutingProvider` z rdzenia. Dzięki
temu `CompositeRoutingProvider` mógł stanąć między planerem a dwoma
silnikami (instancja i telefon) bez ruszania planera, i tą samą drogą
dojdzie iOS.

Podobnie `HttpTransport`: rdzeń nie zna `package:http`, więc jego testy nie
ruszają sieci i nie potrzebują mocków HTTP.

## Uruchomienie

```bash
flutter pub get
flutter run
```

Przy pierwszym starcie aplikacja pyta o adres instancji — nie ma żadnego
serwera wpisanego w kod. Podaj własny (`docker compose up` w `server/`)
albo publiczny, któremu ufasz.

## Assety profili

`app/assets/profiles/` to kopia katalogu `profiles/` z korzenia repo —
Flutter pakuje tylko pliki leżące w katalogu pakietu. Edytuje się
**wyłącznie** źródło, a potem:

```bash
./scripts/sync_profile_assets.sh
```

CI porównuje oba katalogi i nie przepuści rozjazdu.

## Wybory technologiczne

| Rzecz | Wybór | Dlaczego |
|---|---|---|
| Mapa | `flutter_map` + `vector_map_tiles_pmtiles` | czysty Dart, czyta PMTiles bez tileservera, bez natywnych zależności utrudniających F-Droid |
| Stan | `ChangeNotifier` | jedna zależność mniej; `PlannerModel` testuje się bez widgetów |
| Sieć | `package:http` za interfejsem `HttpTransport` | rdzeń zostaje przenośny |
| Lokalizacja | własny `EventChannel` do `LocationManager` | `geolocator` ciągnie `play-services-location` — zamknięta zależność, koniec z F-Droidem |
| Mowa | `flutter_tts` (silnik systemowy) | działa offline, bez konta i bez chmury |

Czego tu nie ma i nie będzie: Google Play Services, Mapbox SDK, Firebase.
Patrz `ARCHITECTURE.md` → „Gotowość na F-Droid”.

## Styl mapy

`assets/style/moto-basic.json` — styl w formacie MapLibre pod schemat
OpenMapTiles, który produkuje Planetiler. Celowo ubogi: na motocyklu liczy
się czytelność drogi, nie budynki i POI. Test przepuszcza go przez ten sam
`ThemeReader`, którego używa aplikacja, więc literówka w stylu jest błędem
CI, a nie niespodzianką na trasie.

## Co jeszcze nie działa

- **biblioteka natywna silnika offline** — jedyne, czego brakuje do
  domknięcia fazy 3. Cała warstwa Dart jest gotowa i przetestowana
  (`ValhallaRoutingProvider`, budowanie zapytania, parser odpowiedzi,
  tabela manewrów, mapowanie błędów, wybór silnika, UI). Zostaje:
  - `app/native/valhalla_ffi/` — cztery symbole C nad `valhalla::tyr::actor_t`
    (`create` / `route` / `free` / `destroy`), Valhalla jako submoduł
    przypięty SHA, CMake z `ENABLE_SERVICES=OFF`, `ENABLE_HTTP=OFF`,
    `ENABLE_DATA_TOOLS=OFF` (kafle budujemy na serwerze),
  - `ValhallaFfiActor implements ValhallaActor` — uchwyt `actor_t` **nie jest
    bezpieczny wątkowo**, więc powstaje w izolacie roboczej przez
    `Isolate.spawn` i nigdy jej nie opuszcza; izolata UI dostaje sam string,
  - krok `valhalla_build_tiles` + `valhalla_build_extract` w `build-data.sh`,
  - podpięcie w `main.dart`: pole `_offlineRouting` czeka gotowe (dziś `null`,
    więc kompozyt widzi sam `remote` i zachowuje się jak wcześniej).
- nawigacja nie była jeszcze uruchomiona **na fizycznym urządzeniu**;
  logika ma testy, kanały w Kotlinie (lokalizacja, linki) nie
- **jazda w grupie i iOS** — faza 5

## Do sprawdzenia na urządzeniu

Czego `flutter test` nie dotknie, a co decyduje o tym, czy to działa
w terenie:

- ładowanie `libvalhalla_ffi.so` i czas startu aktora (czytanie indeksu tara)
- czas pierwszej i kolejnej trasy; pamięć podczas pętli z ośmioma kandydatami
- trasa Kielce → Bieszczady **w trybie samolotowym**
- przeliczenie po zjeździe z trasy bez zasięgu
- kanały Kotlina: lokalizacja (`org.motorouter/location`) i linki
- czy pobranie 200 MB grafu wznawia się po zerwaniu połączenia
