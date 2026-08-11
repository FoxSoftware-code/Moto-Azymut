# Aplikacja (Flutter)

Licencja: **GPL-3.0** (patrz `LICENSE` w korzeniu repo).
Stan: faza 4 — planer, nawigacja, regiony offline, pętle, planowanie
zdaniem i podawanie tras linkiem. Trasy liczy instancja; routing bez
zasięgu to reszta fazy 3.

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
bezpośrednio**. Wszystko idzie przez `RoutingProvider` z rdzenia. To warunek
dołożenia iOS (`ValhallaFfi`) i offline'u na Androidzie (`EmbeddedGraphHopper`)
bez przepisywania połowy kodu.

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

- **offline routing** — graf na telefonie to reszta fazy 3. Pobrany region
  daje mapę, nie trasy, i ekran regionów mówi to wprost
- **korytarze na urządzeniu** — snap punktów pętli do krętych dróg idzie
  przez instancję (`/corridors`); bez zasięgu pętla wychodzi gorsza
- nawigacja nie była jeszcze uruchomiona **na fizycznym urządzeniu**;
  logika ma testy, kanały w Kotlinie (lokalizacja, linki) nie
- **jazda w grupie i iOS** — faza 5
