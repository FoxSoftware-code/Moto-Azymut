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
