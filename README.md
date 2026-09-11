# moto-router *(nazwa robocza)*

Otwarty planer i nawigacja tras motocyklowych. Kręte drogi, boczne asfalty,
szutry. Dane z OpenStreetMap. Działa offline. Bez kont, bez śledzenia.

**Status: fazy 0–6 zamknięte — trasa liczy się też bez zasięgu, grupa jedzie
razem, a planer ma bibliotekę tras, import GPX i nagrywanie śladów. Przed
pierwszą trasą w terenie.**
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
submoduł przypięty SHA), wołana przez `dart:ffi` z izolaty roboczej —
**na fizycznym telefonie jeszcze nie jeździła**. Wymaga Androida z arm64
albo **iOS 16.4**: Valhalla stoi na C++20, a Apple daje potrzebne symbole
dopiero od 16.3.

Trasa policzona na telefonie **różni się** od tej z instancji: silnik offline
nie zna krętości dróg, więc zakręty biorą się z bazy korytarzy.
Przewyższenia liczy się z osobnego rastra wysokości w paczce regionu
(oczko ~280 m), więc są przybliżone — a bez pobranego rastra nie ma ich
wcale. Aplikacja mówi to wprost przy każdej takiej trasie, zamiast pozwolić
odkryć to w Bieszczadach.

## Dlaczego jeszcze jeden planer

Istniejące narzędzia rozwiązują połowę problemu. Kurviger świetnie liczy
kręte trasy, ale jest zamknięty. OsmAnd ma doskonały offline, ale planowanie
pod motocykl jest w nim wtórne. Mapy.cz mają najlepszą warstwę wizualną
i najgorsze API. Ten projekt bierze z każdego to, co działa, i zostawia
całość otwartą.

## Czym to ma być

- **Profile tras** — maksimum zakrętów, górskie serpentyny, boczne asfalty,
  szutry, szybki dojazd. Plus tryb ekspercki z surowym JSON-em.
- **Mapa krętości** — wizualizacja sinuosity dróg, zanim cokolwiek zaplanujesz.
- **Pętle** — „daj mi 200 km z powrotem tutaj, jak najbardziej kręte".
- **Nawigacja** — turn-by-turn, offline, po polsku; start bez zasięgu, gdy
  region jest już na telefonie.
- **Jazda w grupie** — pozycje uczestników na żywo, bez zapisu, bez kont.
- **Planowanie językiem naturalnym** — opcjonalne, konfigurowalne, wyłączone
  domyślnie.
- **Trasa linkiem** — cały plan siedzi w linku, bez serwera i bez konta.
- **Biblioteka tras** — ostatnie i ulubione plany zapisane lokalnie na telefonie.
- **Import GPX** — waypointy do przeliczenia albo ślad „jak jest", bez silnika.
- **Ślad i Odkrywca** — nagrywanie przejazdu GPS, eksport GPX, mgła mapy
  i wcześniejsze trasy jako warstwa (opcjonalna, wyłączana w ustawieniach).

## Czym to nie ma być

- Nie jest siecią społecznościową. Nie ma profilu, znajomych ani rankingu.
- Nie zbiera telemetrii. Nie ma analytics.
- Nie wymaga naszego serwera. Postaw własny albo użyj publicznego — twój wybór.

## Start (self-hosting)

```bash
git clone <repo> && cd moto-router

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
| 6 | Przewyższenia offline, geokoder, biblioteka tras, ślad, UI | **gotowe** — kalibracja generatora pętli (`k`) jeszcze przed nami |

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
- tłumaczenia
- testy na iOS (linki, skaner QR, pozycja w tle)

Architektura: [`ARCHITECTURE.md`](ARCHITECTURE.md)
