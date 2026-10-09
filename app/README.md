# Aplikacja (Flutter)

Licencja: **GPL-3.0** (patrz `LICENSE` w korzeniu repo).
Stan: faza 5 zamknięta, faza 3 na ostatniej prostej — planer, nawigacja,
regiony offline, pętle, planowanie zdaniem, podawanie tras linkiem, jazda
w grupie oraz korytarze i cała warstwa Dart routingu bez zasięgu. Brakuje
biblioteki natywnej silnika.

## Podział na warstwy

```
packages/moto_core/     logika domenowa, ZERO Fluttera, testowana bez emulatora
app/lib/src/data/       HTTP, ustawienia, /instance.json, assety profili
app/lib/src/map/        styl mapy i warstwa kafli PMTiles
app/lib/src/planner/    stan planera, ekran mapy, eksport GPX i linkiem
app/lib/src/navigation/ pozycja, TTS, ekran jazdy
app/lib/src/group/      MQTT, sesja grupy, ekran grupy, skaner zaproszeń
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

## Podpisywanie wydania

Google Play nie przyjmie pliku podpisanego kluczem debug, a bez
`android/key.properties` release podpisuje się właśnie nim. Klucz
generuje się raz i trzyma **poza repo** (zgubiony klucz uploadu da się
zresetować przez Play Console, ale trwa to kilka dni):

```bash
keytool -genkey -v -keystore ~/moto-azymut-upload.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
cp android/key.properties.example android/key.properties   # i uzupełnij
flutter build appbundle --release
```

`storeFile` w `key.properties` jest względny wobec `android/` — można też
podać ścieżkę bezwzględną. Gotowy plik leży w
`build/app/outputs/bundle/release/app-release.aab`. Teksty i grafiki do
sklepów: [`fastlane/metadata/android/`](../fastlane/metadata/android/).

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
| Grupa | `mqtt_client` po WebSockecie | czysty Dart (MIT), zero zależności natywnych; jeden adres instancji zamiast osobnego portu brokera |
| Kod QR | `qr_flutter` (rysowanie), `camera` + `zxing2` (skanowanie) | wszystko poza samym podglądem to czysty Dart; `mobile_scanner` ciągnie Google MLKit — blob, koniec z F-Droidem |
| Pozycja w tle | własna usługa pierwszoplanowa (Kotlin) + `UIBackgroundModes` (Swift) | bez tego kolega ze schowanym telefonem znika grupie z mapy po 90 s; usługa startuje z pierwszego planu, więc `ACCESS_BACKGROUND_LOCATION` jest zbędne |

Czego tu nie ma i nie będzie: Google Play Services, Mapbox SDK, Firebase,
MLKit. Pilnuje tego CI (job „Licencje"), a nie pamięć recenzenta — patrz
`ARCHITECTURE.md` → „Gotowość na F-Droid”.

## Styl mapy

`assets/style/moto-basic.json` — styl w formacie MapLibre pod schemat
OpenMapTiles, który produkuje Planetiler. Celowo ubogi: na motocyklu liczy
się czytelność drogi, nie budynki i POI. Test przepuszcza go przez ten sam
`ThemeReader`, którego używa aplikacja, więc literówka w stylu jest błędem
CI, a nie niespodzianką na trasie.

Wariant nocny to **osobny plik**, `assets/style/moto-basic-dark.json`: te same
warstwy, filtry i zakresy zoomu, inna wyłącznie paleta. Przyciemnianie kafli
filtrem gasi razem z tłem także drogi i etykiety, czyli dokładnie to, po co się
na mapę patrzy. Oba warianty wczytują się razem (`MapStyle.theme` /
`MapStyle.darkTheme`) i dzielą jedno źródło PMTiles, więc przełączenie jasności
nie pobiera niczego z sieci ani z dysku. Wyboru dokonuje się w dwóch miejscach
i z dwóch różnych powodów: planer bierze jasność z motywu aplikacji, a ekran
jazdy z pory doby (`SolarClock`) — telefon w uchwycie ma świecić w słońcu i
zgasnąć po zmierzchu niezależnie od ustawienia systemu. Test pilnuje, że oba
pliki mają identyczny zbiór warstw: droga dodana tylko do jasnego wariantu
znika po zmroku i nikt tego nie zauważy przed pierwszą nocną trasą.

## Warstwa natywna

Silnik offline to Valhalla **ze źródeł, jako submoduł** — cztery symbole C
nad `tyr::actor_t`, wołane przez `dart:ffi`. Gotowy AAR z Mavena byłby
prostszy, ale to blob, którego F-Droid nie zbuduje.

```
git submodule update --init --recursive
```

Bez tego kroku aplikacja buduje się jak wcześniej, tylko bez silnika: Gradle
sprawdza obecność źródeł, a ekran „Routing bez zasięgu" mówi wprost, że ta
wersja aplikacji nie ma silnika. Szczegóły — w tym dlaczego protobuf buduje
się dwa razy — są w [`native/README.md`](native/README.md).

## Co jeszcze nie działa

- **silnik offline nie był uruchomiony na fizycznym urządzeniu.** Biblioteka
  natywna buduje się (arm64, 7,0 MB po strippingu) i liczy trasę z kafli
  Andory, ale sprawdzone to zostało na maszynie budującej, nie na telefonie.
  Nieznane zostaje: czas `dlopen`, czas startu aktora na tarze wielkości
  województwa i zużycie pamięci przy pętli z ośmioma kandydatami.
- **iOS nie ma zbudowanego `xcframework`.** `app/native/build_ios.sh`
  i `valhalla_ffi.podspec` są napisane, ale nikt ich nie uruchomił — na
  telefonie z jabłkiem routing offline jeszcze nie działał.
- nawigacja nie była jeszcze uruchomiona **na fizycznym urządzeniu**;
  logika ma testy, kanały w Kotlinie i Swifcie (lokalizacja, linki, usługa
  pierwszoplanowa) nie — CI je kompiluje, ale nie uruchamia
- **jazda w grupie nie była sprawdzona na dwóch telefonach naraz.** Cała
  logika (kadencja, kolumna, alerty, pożegnania) ma testy bez brokera,
  transport MQTT ma testy części czystych, ale połączenie przez WebSocket
  za Caddym weryfikuje się dopiero w terenie
- **iOS nie był uruchomiony na urządzeniu.** Kanały platformowe są komplet
  i lustrzane wobec Androida, projekt buduje się w CI (`--no-codesign`), ale
  nikt nie przejechał na tym trasy

## Do sprawdzenia na urządzeniu

Czego `flutter test` nie dotknie, a co decyduje o tym, czy to działa
w terenie:

- **grupa przez Caddy, nie po `localhost:9001`.** Proxy WebSocketowe to
  osobny punkt awarii i najbardziej prawdopodobne miejsce, w którym to padnie
  (podprotokół `mqtt` w handshake'u)
- **dwa telefony naraz**: kolejność kolumny, alert „odpadł" po oddaleniu,
  znikanie uczestnika po wyjściu z grupy
- **tunel**: czy po powrocie zasięgu pozycja idzie od razu, czy dopiero po
  minucie heartbeatu
- **zgaszony ekran**: czy drugi telefon nadal widzi znacznik (na iOS ma być
  widoczna niebieska plakietka, na Androidzie powiadomienie)
- **skaner w słońcu**, z cudzego ekranu, w rękawicach
- **bateria na 200 km** w scenariuszu „grupa włączona, nawigacja wyłączona" —
  to jedyny przypadek, w którym GPS i usługa chodzą bez ekranu jazdy
- ładowanie `libvalhalla_ffi.so` i czas startu aktora (czytanie indeksu tara)
- czas pierwszej i kolejnej trasy; pamięć podczas pętli z ośmioma kandydatami
- trasa Kielce → Bieszczady **w trybie samolotowym**
- przeliczenie po zjeździe z trasy bez zasięgu
- kanały Kotlina: lokalizacja (`pl.motoazymut/location`) i linki
- czy pobranie 200 MB grafu wznawia się po zerwaniu połączenia
