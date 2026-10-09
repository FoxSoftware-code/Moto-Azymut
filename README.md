<div align="center">

<img src="docs/brand/icon-rounded-256.png" width="128" height="128" alt="Ikona Moto Azymut: kręta droga prowadząca do strzałki azymutu">

# Moto Azymut

**Otwarty planer i nawigacja tras motocyklowych.**<br>
Kręte drogi, boczne asfalty, szutry. Dane z OpenStreetMap. Działa offline.
Bez kont, bez śledzenia.

![Flutter](https://img.shields.io/badge/Flutter-3.35-02569B?logo=flutter&logoColor=white)
![Platformy](https://img.shields.io/badge/platformy-Android%20%7C%20iOS%2016.4%2B-3DDC84)
![Offline](https://img.shields.io/badge/routing-offline%20(Valhalla)-B3411A)
![Dane](https://img.shields.io/badge/dane-OpenStreetMap-7EBC6F?logo=openstreetmap&logoColor=white)
![Licencja](https://img.shields.io/badge/licencja-GPL--3.0%20%7C%20Apache--2.0-C97B1E)

[Jak to wygląda](#jak-to-wygląda) ·
[Czym to ma być](#czym-to-ma-być) ·
[Self-hosting](#start-self-hosting) ·
[Roadmapa](#roadmapa-skrót) ·
[Architektura](ARCHITECTURE.md) ·
[Prywatność](docs/PRIVACY.md) ·
[Współpraca](CONTRIBUTING.md)

</div>

---

> [!NOTE]
> **Fazy 0–7 zamknięte** — trasa liczy się też bez zasięgu, grupa jedzie
> razem, planer ma bibliotekę tras, import GPX i nagrywanie śladów, pętle mają
> zmierzoną długość, a aplikacja mówi po polsku i po angielsku.
> **Przed pierwszą trasą w terenie.**

Stoi pipeline danych, stos serwerowy i aplikacja: kafle z własnej instancji
albo z regionu pobranego na telefon, mapa krętości jako warstwa do włączenia,
pięć profili, dwa suwaki strojenia, pętle w trzech wariantach snapowane do
krętych dróg, eksport GPX i linkiem, turn-by-turn z zapowiedziami po polsku,
planowanie językiem naturalnym, jazda w grupie, lokalna biblioteka tras,
import plików GPX, profil wysokości trasy oraz warstwa Odkrywcy (mgła mapy
i zapisane przejazdy).

Grupa działa **bez kont i bez zapisu**: dołącza się kodem QR albo linkiem,
pozycje lecą przez MQTT na własnej instancji, broker nie zapisuje ich na
dysk, a zaproszenie wygasa po ośmiu godzinach. Format na drucie jest zgodny
z OwnTracks, więc kolega z inną aplikacją nadal jest widoczny na mapie.
Pozycja idzie także przy zgaszonym ekranie — inaczej ktoś, kto schowa telefon
do kieszeni, znikałby reszcie po półtorej minuty.

Pobrany region daje mapę, kafle routingu, bazę krętych korytarzy i raster
przewyższeń — każde do pobrania osobno, bo graf waży kilkakrotnie więcej niż
reszta. Korytarze działają na urządzeniu, więc pętle snapują do krętych dróg
bez zasięgu. Silnik na telefonie to Valhalla zbudowana ze źródeł
(`libvalhalla_ffi.so` na Androidzie, `valhalla_ffi.xcframework` na iOS;
submoduł przypięty SHA), wołana przez `dart:ffi` z izolaty roboczej.

> [!WARNING]
> Silnik offline **na fizycznym telefonie jeszcze nie jeździł**. Wymaga
> Androida z arm64 albo **iOS 16.4**: Valhalla stoi na C++20, a Apple daje
> potrzebne symbole dopiero od 16.3.

> [!IMPORTANT]
> Trasa policzona na telefonie **różni się** od tej z instancji: silnik offline
> nie zna krętości dróg, więc zakręty biorą się z bazy korytarzy.
> Przewyższenia liczy się z osobnego rastra wysokości w paczce regionu
> (oczko ~280 m), więc są przybliżone — a bez pobranego rastra nie ma ich
> wcale. Aplikacja mówi to wprost przy każdej takiej trasie, zamiast pozwolić
> odkryć to w Bieszczadach.

## Jak to wygląda

<table>
  <tr>
    <td align="center" width="20%"><img src="docs/screenshots/01-planer.png" width="190" alt="Planer: trasa przez Łysogóry z mapą krętości"></td>
    <td align="center" width="20%"><img src="docs/screenshots/02-profile.png" width="190" alt="Wybór profilu trasy i suwaki strojenia"></td>
    <td align="center" width="20%"><img src="docs/screenshots/03-nawigacja.png" width="190" alt="Nawigacja: manewr, ograniczenie prędkości, czas przyjazdu"></td>
    <td align="center" width="20%"><img src="docs/screenshots/04-petla-wybor.png" width="190" alt="Pętla: dystans albo czas i czym obsadzić okrąg"></td>
    <td align="center" width="20%"><img src="docs/screenshots/05-petla-warianty.png" width="190" alt="Pętla 100 km z Kielc z wariantami do wyboru"></td>
  </tr>
  <tr>
    <td align="center"><sub>Trasa przez Łysogóry,<br>nakładka krętości</sub></td>
    <td align="center"><sub>Profile i strojenie</sub></td>
    <td align="center"><sub>Nawigacja z zapowiedziami</sub></td>
    <td align="center"><sub>Pętla spod domu</sub></td>
    <td align="center"><sub>Zamówione 100 km,<br>wyszło 101,6</sub></td>
  </tr>
</table>

iPhone 17 Pro Max (symulator iOS 26), instancja z tego repozytorium dla
województwa świętokrzyskiego. Po zmianie interfejsu odświeża je jedno
polecenie: `app/tool/screenshots_ios.sh` (scenariusz w
`app/integration_test/screenshots_test.dart`). Pozycja w nawigacji pochodzi
z symulatora jadącego trasą — **nie z jazdy w terenie**.

## Dlaczego jeszcze jeden planer

Istniejące narzędzia rozwiązują połowę problemu. Kurviger świetnie liczy
kręte trasy, ale jest zamknięty. OsmAnd ma doskonały offline, ale planowanie
pod motocykl jest w nim wtórne. Mapy.cz mają najlepszą warstwę wizualną
i najgorsze API. Ten projekt bierze z każdego to, co działa, i zostawia
całość otwartą.

## Czym to ma być

- 🏍️ **Profile tras** — maksimum zakrętów, górskie serpentyny, boczne asfalty,
  szutry, szybki dojazd. Plus tryb ekspercki z surowym JSON-em.
- 🌀 **Mapa krętości** — wizualizacja sinuosity dróg, zanim cokolwiek zaplanujesz.
- 🔁 **Pętle** — „daj mi 200 km z powrotem tutaj, jak najbardziej kręte".
- 🧭 **Nawigacja** — turn-by-turn, offline, po polsku; start bez zasięgu, gdy
  region jest już na telefonie.
- 👥 **Jazda w grupie** — pozycje uczestników na żywo, bez zapisu, bez kont.
- 💬 **Planowanie językiem naturalnym** — opcjonalne, konfigurowalne, wyłączone
  domyślnie.
- 🔗 **Trasa linkiem** — cały plan siedzi w linku, bez serwera i bez konta.
- 📚 **Biblioteka tras** — ostatnie i ulubione plany zapisane lokalnie na telefonie.
- 📥 **Import GPX** — waypointy do przeliczenia albo ślad „jak jest", bez silnika.
- 🗺️ **Ślad i Odkrywca** — nagrywanie przejazdu GPS, eksport GPX, mgła mapy
  i wcześniejsze trasy jako warstwa (opcjonalna, wyłączana w ustawieniach).

## Czym to nie ma być

- Nie jest siecią społecznościową. Nie ma profilu, znajomych ani rankingu.
- Nie zbiera telemetrii. Nie ma analytics.
- Nie wymaga naszego serwera. Postaw własny albo użyj publicznego — twój wybór.

Co dokładnie trafia na serwer, a co zostaje na telefonie:
[polityka prywatności](docs/PRIVACY.md) ([English](docs/PRIVACY.en.md)).

## Start (self-hosting)

```bash
git clone https://github.com/FoxSoftware-code/Moto-Azymut.git && cd Moto-Azymut

pip install -r scripts/requirements.txt
cd scripts && ./build-data.sh          # ~1-2 h dla Polski
                                       # REGION=europe/andorra -> kilkanaście sekund

cd ../server && cp .env.example .env
docker compose up -d                   # pierwszy import grafu PL: 30-60 min
```

Instancja wystawia **jeden port — 8080**. Wszystko idzie przez Caddy:

| Ścieżka | Co |
|---|---|
| `/instance.json` | co ta instancja umie (aplikacja pyta o to przy dodawaniu) |
| `/route` | routing (GraphHopper, tryb flexible) |
| `/tiles/*.pmtiles` | mapa (`<region>.pmtiles`) i mapa krętości (`curvy.pmtiles`) |
| `/offline/*` | kafle routingu offline, korytarze i raster przewyższeń do pobrania |
| `/regions.json` | co da się pobrać na telefon i ile to waży |
| `/corridors` | kręte drogi w promieniu od punktu (dla generatora pętli) |
| `/hazards.geojson` | fotoradary i miejsca podwyższonego ryzyka (opcjonalne) |
| `/geocode` | wyszukiwanie miejsc (lokalny indeks; Photon jako alternatywa, profil `full`). Numery domów za `GEOCODE_ADDRESSES=1`, literówki wybaczane |
| `/poi` | miejsca z OSM dla planowania zdaniem (profil `ai`) |
| `/ai` | proxy do modelu językowego, zgodne z OpenAI (profil `ai`) |
| `:1883` / `:9001` | MQTT jazdy w grupie |

Reszta usług słucha tylko na `127.0.0.1` — telefon nie ma do nich dostępu
i nie powinien mieć.

Aplikacja: wskaż w ustawieniach adres swojej instancji.

Operator publicznej instancji: [`server/OPERATOR.md`](server/OPERATOR.md) —
co przechodzi przez brokera, jak długo żyje i jak ustawić `privacy.model`
oraz `api_version`.

Minimum sprzętowe dla Polski: 8 GB RAM, 20 GB dysku.

Pobieranie regionów na telefon wymaga działającego HTTP Range — Caddy
z tego repo ma to włączone. Bez tego przerwane pobieranie 2 GB zaczyna się
od zera zamiast dociągać ogon.

## Co jest w repo

```
profiles/          profile tras (custom modele GraphHoppera)     Apache-2.0
scripts/           pipeline danych OSM -> kafle, korytarze, POI  Apache-2.0
schemas/           schemat JSON profilu                          Apache-2.0
server/            docker compose + konfiguracje usług
tests/             testy pipeline'u (Python)
packages/moto_core/ logika domenowa w Darcie, bez Fluttera       GPL-3.0
app/               klient Flutter                                GPL-3.0
app/native/        Valhalla FFI (C++, submoduły, build Android/iOS)
docs/brand/        ikona i grafiki sklepowe (SVG źródłowe + PNG)
docs/PRIVACY*.md   polityka prywatności (PL, EN)
fastlane/          opisy i grafiki do Google Play i F-Droida
```

Logika, którą da się policzyć bez ekranu — geometria, profile, klient
routingu, generator pętli, GPX — siedzi w `moto_core` i testuje się bez
emulatora. Aplikacja dokłada UI oraz implementacje HTTP i mapy. Teksty
interfejsu (komunikaty routingu, AI, zapowiedzi nawigacji) składa warstwa
`app/lib/src/text/`, a rdzeń oddaje tylko typy z parametrami — patrz
[`ARCHITECTURE.md`](ARCHITECTURE.md).

## Roadmapa (skrót)

| Faza | Zakres | Stan |
|---|---|---|
| 0 | Pipeline danych, docker-compose, CI, licencje | **gotowe** |
| 1 | Mapa, waypointy, routing zdalny, profile, GPX | **gotowe** |
| 2 | Nawigacja, TTS PL, offline PMTiles, mapa krętości | **gotowe** |
| 3 | Pętle, routing offline (Valhalla FFI) | **gotowe** — nie uruchomione na fizycznym urządzeniu |
| 4 | Warstwa AI, trasa linkiem | **gotowe** |
| 5 | Jazda w grupie, iOS w CI | **gotowe** — nie sprawdzone na fizycznych urządzeniach |
| 6 | Przewyższenia offline, geokoder, biblioteka tras, ślad, UI | **gotowe** |
| 7 | Kalibracja pętli, interfejs po angielsku | **gotowe** — pomiar na jednym województwie |
| 8 | Tryb poziomy: nawigacje motocyklowe standalone, telefon bokiem na uchwycie | **gotowe** — nie sprawdzone na fizycznej nawigacji |

Szczegóły faz i decyzji architektonicznych: [`ARCHITECTURE.md`](ARCHITECTURE.md).

## Licencje

| Część | Licencja | Dlaczego |
|---|---|---|
| Aplikacja Flutter | GPL-3.0 | Fork wraca do społeczności |
| `profiles/`, `scripts/`, schematy | Apache-2.0 | Żeby inne projekty mogły brać |
| Dane | ODbL (OpenStreetMap) | Wymóg licencji OSM |

Atrybucja OSM jest wymagana na mapie i w każdym eksportowanym GPX.

## Współpraca

Zobacz [`CONTRIBUTING.md`](CONTRIBUTING.md). Szczególnie potrzebne teraz:

- kalibracja profili na realnych trasach (potrzebni motocykliści z różnych
  regionów — Bieszczady, Sudety, Kaszuby jeżdżą się inaczej)
- **jazda testowa offline** — Valhalla FFI zbudowana, ale nie sprawdzona
  na fizycznym telefonie (Android arm64, iOS 16.4+)
- tłumaczenia (są PL i EN; angielski czeka na korektę native speakera)
- powtórka kalibracji pętli na grafie z górami albo z północą Polski
- testy na iOS (linki, skaner QR, pozycja w tle)
- testy na motocyklowych nawigacjach z Androidem (800×480, paski 1280×480)
  — układ poziomy jest sprawdzony tylko w testach widgetowych

Architektura: [`ARCHITECTURE.md`](ARCHITECTURE.md)

---

<div align="center">
<img src="docs/brand/icon-rounded-256.png" width="48" height="48" alt="">
<br>
<sub>Mapa © współtwórcy <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> · bez kont, bez telemetrii, bez śledzenia</sub>
</div>
