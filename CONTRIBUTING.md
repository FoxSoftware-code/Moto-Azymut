# Współpraca

Projekt jest we wczesnej fazie. Najbardziej brakuje nie kodu, tylko
**kalibracji na realnych trasach** — profil, który świetnie działa
w Bieszczadach, w Kaszubach potrafi wozić po polnych drogach.

## Czego najbardziej potrzeba (faza 0–1)

| Rzecz | Co konkretnie zrobić |
|---|---|
| Kalibracja profili | Przejechać trasę z profilu, opisać co poszło nie tak (patrz niżej) |
| Tłumaczenia | Na razie tylko PL. Po fazie 1 dochodzą pliki ARB |
| Testy na iOS | Kod jest, buduje się w CI, ale **nikt nie przejechał na tym trasy**. Potrzebne: otwarcie linku `motorouter://` z Wiadomości, skaner QR w słońcu, pozycja przy zgaszonym ekranie |
| Testy jazdy w grupie | Dwa telefony naraz: kolejność kolumny, alert „odpadł" po oddaleniu, powrót po tunelu, zużycie baterii na 200 km |
| Regiony poza PL | Sprawdzić, czy `build-data.sh REGION=europe/czech-republic` przechodzi |

## Zgłaszanie problemu z trasą

Sam zrzut ekranu nie wystarczy — trasa jest funkcją profilu, wersji danych
i punktów. Do zgłoszenia dołącz:

1. nazwę profilu (`curvy`, `gravel`, ...) i pozycje obu suwaków z UI,
2. punkty startu/mety (`lat,lon`, 5 miejsc po przecinku),
3. `data_built` z `/instance.json` swojej instancji,
4. czego się spodziewałeś i co dostałeś („poprowadziło DK7 zamiast bocznej
   przez las" jest użyteczne, „trasa bez sensu" nie).

## Zmiana profilu

Profile to pliki JSON w [`profiles/`](profiles/) — podzbiór custom modelu
GraphHoppera. Przed wysłaniem PR-a:

```bash
python3 scripts/validate_profiles.py
```

Walidator sprawdza strukturę **oraz** czy każdy użyty encoded value jest
importowany przez serwer. To ostatnie łapie najczęstszy błąd: profil działa
u autora, bo jego instancja importuje więcej wartości niż domyślna.

Zasady, które ułatwiają review:

- `priority` działa per krawędź, więc sama preferencja krętości nic nie da
  bez `distance_influence` — zmieniaj oba i pisz w PR-ze, dlaczego;
- `multiply_by: 0` to zakaz twardy. Używaj świadomie — potrafi wyciąć
  jedyny most na rzece i zrobić z trasy 200 km objazdu;
- każdy profil ma `_comment` po polsku, jednym zdaniem, dla kogo jest.

## Pipeline danych

```bash
pip install -r scripts/requirements.txt
cd scripts && REGION=europe/andorra ./build-data.sh   # 3 MB, kilkanaście sekund
```

Andora jest dobrym poligonem: górzysta, mała, ma wszystkie klasy dróg.
Nie testuj zmian na Polsce, chyba że zmiana dotyczy skali.

## Czego potrzebujesz

- Python 3.9+ i `pyosmium` (pipeline)
- **Flutter 3.27 lub nowszy** (aplikacja). Starszy SDK nie zbuduje
  `android/`: wtyczka Gradle'a z Fluttera < 3.24 nie kompiluje się pod
  Gradle 8.10 i wypada z komunikatem o `groovy.xml.QName`, który o niczym
  nie mówi. `flutter --version` na starcie oszczędza godziny.

## Testy

```bash
python3 -m unittest discover -s tests   # pipeline
ruff check scripts/ tests/

cd packages/moto_core && dart test       # rdzeń, bez emulatora
cd app && flutter test                   # aplikacja
```

CI odpala to samo plus prawdziwy przebieg pipeline'u na Andorze i walidację
`docker compose config`.

## Kod

- Python w `scripts/` — bez zależności poza `pyosmium`. Skrypt ma się
  odpalić na świeżym serwerze bez virtualenva.
- Dart (od fazy 1) — nigdy nie wołaj silnika routingu bezpośrednio.
  Wszystko przez `RoutingProvider` / `AiProvider` / `TileProvider`.
  To warunek dołożenia iOS bez przepisywania połowy aplikacji.
- Żadnych zamkniętych zależności (F-Droid). Bez Google Play Services,
  bez Mapbox SDK, bez Firebase — patrz `ARCHITECTURE.md`.

## Licencje

Wysyłając PR zgadzasz się na licencję katalogu, którego dotyka:

| Katalog | Licencja |
|---|---|
| `app/` | GPL-3.0 |
| `profiles/`, `scripts/`, `schemas/` | Apache-2.0 |
| dane wynikowe | ODbL (© OpenStreetMap contributors) |

Podział jest celowy: aplikacja ma wracać do społeczności, ale profile
i schematy mają móc trafić do BRoutera czy OsmAnda bez tarć licencyjnych.
