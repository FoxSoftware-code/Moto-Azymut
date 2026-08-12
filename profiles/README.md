# Profile tras

Podzbiór custom modelu GraphHoppera. Aplikacja wysyła zawartość pliku jako
`custom_model` w `POST /route` przy `ch.disable=true`.
Licencja: Apache-2.0 — bierzcie do BRoutera, OsmAnda, czego chcecie.

| Profil | Dla kogo | `distance_influence` |
|---|---|---|
| `direct` | powrót do domu, dojazd w góry | 90 |
| `backroads` | spokojnie, z dala od tirów | 40 |
| `curvy` | maksimum zakrętów | 15 |
| `curvy_hills` | serpentyny górskie | 12 |
| `gravel` | szutry — **nie dla każdego motocykla** | 25 |

## Jak to czytać

`priority` mnoży atrakcyjność krawędzi (0 = zakaz), `speed` wpływa na czas
przejazdu, `distance_influence` mówi, ile kosztuje nadłożenie drogi.

Te dwie rzeczy działają przeciwko sobie i o to chodzi: sama preferencja
krętości bez niskiego `distance_influence` nic nie da, bo silnik i tak
wybierze krótszą prostą. W UI odpowiadają temu dwa suwaki —
*agresywność krętości* i *akceptowane nadłożenie*.

`curvature` to stosunek linii prostej do długości krawędzi: **im niżej,
tym kręciej**. Warunek `curvature >= 0.95` łapie drogi praktycznie proste.

## Zmiana profilu

```bash
python3 ../scripts/validate_profiles.py
```

Sprawdza strukturę i to, czy użyte encoded values są w
`server/graphhopper-config.yml`. Nowej wartości nie wystarczy użyć —
trzeba ją dopisać do importu, inaczej GraphHopper odrzuci całe żądanie.

Zmiany kalibracyjne przyjmujemy z opisem przejechanej trasy —
patrz `CONTRIBUTING.md`.

## Profile offline (`profiles/offline/`)

Odpowiedniki tych profili dla silnika działającego **na telefonie**
(Valhalla). Osobne pliki, a nie dodatkowe klucze tutaj, bo pliki z tego
katalogu jadą do GraphHoppera **dosłownie** jako `custom_model` — mają
zostać czystym custom modelem, możliwym do wzięcia przez inny projekt.

**To jest przybliżenie, nie tłumaczenie.** Valhalla nie ma encoded value
`curvature` ani języka kosztów: costing `motorcycle` daje kilka pokręteł
i tyle. Krętość — czyli to, po co ten projekt istnieje — bierze się gdzie
indziej: z bazy krętych korytarzy, wstrzykiwanej jako punkty pośrednie.
Dlatego blok `corridors` jest w tych plikach równie ważny co
`costing_options`.

Każdy plik musi mieć pole `difference` — jedno zdanie, które użytkownik
zobaczy w aplikacji o tym, czym jego trasa różni się od tej z instancji.
Cicha degradacja jest gorsza od gorszej trasy.

### Suwaki

Valhalla nie ma odpowiednika `distance_influence`, więc suwaki działają
inaczej niż online:

- **agresywność krętości** → `use_highways^γ` i `use_trails^(1/γ)`, gdzie
  `γ = 2^((t−0.5)·2)` (ta sama sztuczka co w `ProfileTuning`), **oraz**
  `spacing_m / γ` i `max_curvature` interpolowane z 0.95 do 0.84. To drugie
  jest właściwym nośnikiem krętości — pokrętła nie mają czym;
- **akceptowane nadłożenie** → `radius_m · 2^((t−0.5)·2)`, a poniżej 0.15
  włącza `shortest` i **wyłącza wstrzykiwanie korytarzy**: nadkładanie drogi
  za zakrętami jest dokładnie tym, czego użytkownik wtedy odmówił.

### Kalibracja

Wartości w tabeli są startowe, do sprawdzenia na prawdziwych trasach — tak
samo jak `k ≈ 0.65` w generatorze pętli. Zmiana jednego pliku nie wymaga
ruszania drugiego: `scripts/validate_offline_profiles.py` pilnuje tylko
tego, żeby każdy profil miał parę w obie strony.

`scripts/sync_profile_assets.sh` kopiuje oba katalogi do assetów aplikacji,
a CI nie przepuści rozjazdu.
