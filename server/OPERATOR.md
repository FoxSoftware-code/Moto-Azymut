# Nota dla operatora instancji

Krótki opis tego, co przechodzi przez Twoją instancję Moto Azymut i jak
długo tam zostaje. Przydatne przy publicznym serwerze w Polsce — użytkownicy
aplikacji widzą deklarację z `instance.json`, a Ty odpowiadasz za to, co
naprawdę robisz z ruchem.

## Co przechodzi przez instancję

Wszystko idzie przez **jeden port** (domyślnie 8080) — reverse proxy Caddy
rozdziela ścieżki:

| Ścieżka | Co leci | Kto to widzi |
|---------|---------|--------------|
| `/route` | Punkty trasy, profil, parametry strojenia | Operator (logi proxy, jeśli włączone) |
| `/geocode`, `/poi` | Zapytania tekstowe, promień wyszukiwania | j.w. |
| `/ai` | Pełne zdania użytkownika do planowania trasą | j.w. + dostawca modelu za proxy |
| `/tiles/*`, `/offline/*` | Pobrania plików map i regionów | j.w. (metadane żądań) |
| `/mqtt` (WebSocket) | Pozycje uczestników jazdy w grupie | Broker w pamięci; operator widzi ruch sieciowy |

### Jazda w grupie (MQTT)

- Temat: `grupa/{uuid-zaproszenia}/{identyfikator-uczestnika}`
- Payload: ~40 bajtów co ok. **12 s** w ruchu, **60 s** na postoju (heartbeat)
- Format zgodny z OwnTracks — inne aplikacje mogą dołączyć tym samym linkiem
- Zaproszenie wygasa po **8 godzinach** (jeden dzień wyjazdu)

## Jak długo to żyje

### Broker Mosquitto (referencyjna konfiguracja)

Plik [`mosquitto.conf`](mosquitto.conf):

- `persistence false` — **pozycje nie lądują na dysku**
- `retain_available false`, QoS 0 — wiadomości nie są buforowane na potem
- `persistent_client_expiration 6h` — sesja klienta w brokerze
- Logi: tylko `error` i `warning`, **bez** `notice` (świadome ograniczenie
  logowania adresów uczestników)

### HTTP / Caddy

Referencyjny stos **nie włącza** access logów Caddy. Jeśli je dodasz albo
postawisz reverse proxy z logowaniem — treść zapytań (w tym zdania do `/ai`)
może trafić na dysk. Wtedy zmień deklarację prywatności (patrz niżej).

### Aplikacja na telefonie

Aplikacja nie zbiera telemetrii i nie wymaga kont. Biblioteka tras i nagrane
ślady zostają na telefonie — na instancję nie trafiają. Pozycje w grupie idą
tylko na broker wybranej instancji. Pełna polityka prywatności:
[`docs/PRIVACY.md`](../docs/PRIVACY.md).

## Pole `privacy.model` w `instance.json`

Aplikacja czyta `privacy.model` i pokazuje inny tekst na ekranie jazdy w grupie:

| Wartość | Kiedy ustawić | Copy w aplikacji |
|---------|---------------|------------------|
| `reference_ephemeral` | Niemodyfikowany stos z tego repozytorium (dev, własna sieć LAN) | Stanowcze: nic nie jest zapisywane |
| `operator_ephemeral` | **Publiczny serwer**, instancja kolegi, cokolwiek dostępne przez URL | Deklaratywne: instancja deklaruje brak przechowywania; operator widzi ruch w trakcie jazdy |

**Publiczna instancja w Polsce → ustaw `operator_ephemeral`**, nawet jeśli nie
dodajesz własnego logowania. Użytkownik ma wiedzieć, że operator widzi
zapytania i pozycję **w trakcie** obsługi, nawet gdy nic nie trafia na dysk.

Jeśli włączysz persistence MQTT, access logi z treścią albo własne zapisy
lokalizacji — **nie** podawaj `reference_ephemeral`. Zaktualizuj notę dla
użytkowników i rozważ wyłączenie deklaracji „nie przechowuje danych”.

Przykład dla publicznego serwera:

```json
{
  "privacy": {
    "model": "operator_ephemeral"
  }
}
```

## Wersja API (`api_version`)

Pole `api_version` w `instance.json` to handshake aplikacji z instancją.
Obecna wartość referencyjna: **1**.

- Aplikacja porównuje swoją wersję z tym polem przy każdym `GET /instance.json`.
- Brak pola albo niższa wersja → baner: planowanie zdaniem nie zadziała.
- Wyższa wersja niż aplikacja → baner: zaktualizuj aplikację.

Podnoszenie `api_version` wymaga, żeby użytkownicy mieli aktualną aplikację.
Zmiany łamiące kontrakt (nowe pola w `/poi`, inny schemat intencji AI itd.)
powinny iść z podbiciem numeru i krótką notą w changelogu repozytorium.

## Co możesz zmienić (i co to oznacza)

| Zmiana | Skutek dla użytkownika |
|--------|------------------------|
| `persistence true` w Mosquitto | Pozycje mogą lądować na dysku — zmień `privacy.model` |
| Access logi Caddy / nginx | Operator może mieć historię zapytań HTTP |
| Własne logowanie `/ai` | Pełne zdania użytkownika poza aplikacją |
| Stara wersja serwera bez `api_version` | Aplikacja ostrzega o braku planowania zdaniem |

## Więcej

Architektura jazdy w grupie: [`ARCHITECTURE.md`](../ARCHITECTURE.md) (sekcja
„Jazda w grupie”). Uruchomienie stosu: [`README.md`](../README.md).
