# Polityka prywatności — Moto Azymut

*Obowiązuje od: [DATA PUBLIKACJI]* · [English version](PRIVACY.en.md)

Moto Azymut to otwarta aplikacja do planowania i nawigacji tras
motocyklowych. Nie ma kont, nie zbiera telemetrii, nie ma reklam ani
analityki. Ten dokument opisuje, jakie dane aplikacja przetwarza, gdzie
one trafiają i jak długo tam zostają.

## Kto odpowiada za dane

Aplikację wydaje [IMIĘ I NAZWISKO / NAZWA FIRMY], kontakt:
[ADRES E-MAIL KONTAKTOWY].

Aplikacja łączy się z **instancją** — serwerem, którego adres wybierasz
w ustawieniach. Może to być serwer postawiony przez Ciebie, przez znajomego
albo publiczna instancja. Za dane, które trafiają na instancję, odpowiada
jej **operator**. Jeśli korzystasz z instancji prowadzonej przez wydawcę
aplikacji ([ADRES PUBLICZNEJ INSTANCJI]), operatorem jest wydawca.

## Co zostaje na telefonie

Te dane nigdy nie opuszczają urządzenia, chyba że sam je udostępnisz:

- ustawienia (adres instancji, profil trasy, wygląd, język),
- biblioteka tras — ostatnie i ulubione plany,
- nagrane ślady przejazdów i warstwa Odkrywcy,
- pobrane regiony map i routingu offline.

Usunięcie aplikacji usuwa wszystkie te dane. Ślady i trasy można też kasować
pojedynczo w aplikacji.

## Co trafia na instancję

| Kiedy | Co jest wysyłane |
|---|---|
| Liczenie trasy online | punkty trasy, wybrany profil i ustawienia strojenia |
| Wyszukiwanie miejsc | wpisany tekst i przybliżony obszar wyszukiwania |
| Pobieranie map i regionów | zwykłe żądania plików (adres IP, czas) |
| Planowanie zdaniem (AI) | treść wpisanego zdania i punkt startu |
| Jazda w grupie | Twoja pozycja, prędkość i kierunek oraz wybrany pseudonim |

Trasa liczona offline, na pobranym regionie, nie wysyła niczego.

**Planowanie zdaniem (AI)** jest domyślnie wyłączone. Po włączeniu instancja
przekazuje zdanie do dostawcy modelu językowego, którego skonfigurował jej
operator — wtedy obowiązuje także jego polityka prywatności.

**Jazda w grupie**: pozycja jest wysyłana tylko po dołączeniu do grupy,
także przy zgaszonym ekranie (Android pokazuje wtedy stałe powiadomienie),
i tylko do brokera wybranej instancji. W konfiguracji referencyjnej broker
trzyma pozycje wyłącznie w pamięci, nie zapisuje ich na dysku, a zaproszenie
wygasa po 8 godzinach. Pozycję widzą wszyscy, którzy mają link do tej
samej grupy. Opuszczenie grupy natychmiast zatrzymuje wysyłanie.

Instancja referencyjna z repozytorium projektu nie prowadzi dzienników
zapytań HTTP. Operator innej instancji może je włączyć — aplikacja pokazuje
deklarację prywatności, którą instancja publikuje w `instance.json`.

## Uprawnienia

- **Lokalizacja** — nawigacja, pokazanie pozycji na mapie, nagrywanie śladu
  i jazda w grupie.
- **Lokalizacja w tle** — tylko podczas nagrywania śladu i jazdy w grupie,
  żeby nie przerywać ich po zgaszeniu ekranu. Nawigacja zamiast tego nie
  pozwala ekranowi zgasnąć.
- **Aparat** — wyłącznie odczyt kodu QR z zaproszeniem do grupy. Obraz nie
  jest zapisywany ani wysyłany.
- **Powiadomienia** — informacja, że aplikacja używa pozycji w tle.

## Czego aplikacja nie robi

- nie ma kont ani logowania,
- nie zawiera bibliotek reklamowych, analitycznych ani do raportowania
  awarii,
- nie sprzedaje ani nie przekazuje danych dalej,
- nie buduje historii Twoich przejazdów poza Twoim telefonem.

## Twoje prawa

Wydawca aplikacji nie przechowuje danych pozwalających Cię zidentyfikować,
więc zwykle nie ma czego udostępnić ani usunąć. W sprawie danych na
konkretnej instancji (np. dzienników serwera) zwróć się do jej operatora.
Przysługuje Ci prawo skargi do Prezesa Urzędu Ochrony Danych Osobowych.

## Dzieci

Aplikacja nie jest skierowana do dzieci poniżej 16 lat.

## Zmiany

Zmiany tej polityki są publikowane w tym pliku, a historia zmian jest
widoczna w repozytorium:
<https://github.com/FoxSoftware-code/Moto-Azymut/commits/main/docs/PRIVACY.md>
