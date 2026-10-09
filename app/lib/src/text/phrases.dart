import 'package:flutter/widgets.dart';
import 'package:moto_core/moto_core.dart' as core;

import '../data/instance_compatibility.dart';
import '../data/instance_config.dart';
import '../data/region_store.dart';
import '../group/mqtt_group_transport.dart';
import 'en_phrases.dart';
import 'pl_phrases.dart';

/// Zamiana wartości z rdzenia na zdania w języku użytkownika.
///
/// Rdzeń oddaje [core.Announcement], [core.RoutingReason] i [core.HazardKind] —
/// czyli **co się stało**, z parametrami. Zdanie powstaje tutaj, bo dopiero
/// ta warstwa zna język.
///
/// Dlaczego mowa nawigacji **nie** idzie do ARB, w odróżnieniu od reszty
/// interfejsu: polszczyzna wymaga rządu przyimka („w prawo w **Kwiatową**”,
/// biernik), a ICU — na którym stoi format ARB — nie umie odmieniać
/// rzeczowników. Przepisanie szablonów tak, żeby nazwa ulicy została
/// w mianowniku, byłoby regresją w podstawowym języku produktu; ten generator
/// powstał właśnie po to, żeby zapowiedzi nie brzmiały jak tłumaczenie
/// dosłowne. Dwadzieścia zdań mowy na język w Darcie jest tańsze niż utrata
/// tej jakości. Reszta interfejsu idzie normalnie przez ARB.
///
/// Dodanie języka: nowa klasa dla każdego z interfejsów poniżej, komplet
/// w stałej `*Phrases`, wpis w [phrasesFor] — plus plik ARB.
abstract class ManeuverPhrases {
  const ManeuverPhrases();

  /// Sam manewr, bez odległości: „w prawo w Kwiatową”.
  String maneuver(core.Instruction instruction);

  /// Odległość zaokrąglona tak, jak mówi człowiek, z odmianą przez liczbę.
  String distance(double meters);

  /// Pełna zapowiedź manewru: „za 300 metrów w prawo w Kwiatową”.
  String maneuverAhead(core.Instruction instruction, double distanceM);

  /// „Zjechałeś z trasy”.
  String get offRoute;

  /// „Jesteś na miejscu”.
  String get arrived;
}

/// Nazwy i zapowiedzi ostrzeżeń.
abstract class HazardPhrases {
  const HazardPhrases();

  /// Nazwa do etykiety na mapie i na liście.
  String label(core.HazardKind kind);

  /// „Za 400 metrów fotoradar, ograniczenie 70”.
  String hazardAhead(core.Hazard hazard, double distanceM);
}

/// Zdania o stanie grupy, pokryciu regionami i zgodności instancji.
///
/// Teksty **na ekran**, nie do wypowiedzenia (poza alertem grupy) — ale
/// zostają w Darcie, bo „odpadł” niesie rodzaj gramatyczny, którego ICU
/// nie odmieni, a reszta wyrasta z typów rdzenia.
abstract class StatusPhrases {
  const StatusPhrases();

  /// „Ktoś odpadł od grupy — 1,2 km za tobą”.
  String groupAlert(core.GroupAlert alert);

  /// Ostrzeżenie o trasie wychodzącej poza pobrane regiony. `null`, gdy
  /// wszystko się mieści.
  String? coverage(core.CoverageResult result);

  /// Copy pod tytułem ekranu grupy.
  String groupPrivacySubtitle(PrivacyModel model);

  String privacyModelLabel(PrivacyModel model);

  String apiVersionLine(int? serverVersion, int clientVersion);

  /// Stan połączenia z brokerem grupy.
  String groupLink(GroupLinkProblem problem);

  String groupPositionUnavailable(Object error);

  String get groupPositionDenied;

  /// Dlaczego instancja nie dogada się z aplikacją. `null`, gdy się dogada.
  String? compatibility(ApiCompatibility status);
}

/// Zdania z typów rdzenia, które UI pokazuje jako komunikat: powody błędów
/// routingu i AI, uwagi do trasy, nazwy profili.
///
/// `switch` po typie w każdej implementacji jest **wyczerpujący**, więc
/// dołożenie powodu w rdzeniu bez tłumaczenia nie przejdzie `dart analyze`
/// — w żadnym z języków. Kompletność pilnuje kompilator, nie czyjaś pamięć.
abstract class MessagePhrases {
  const MessagePhrases();

  String routing(core.RoutingReason reason);

  /// Trasę policzył inny silnik, niż wybrał użytkownik. Cicha zamiana
  /// silnika jest zakazana — patrz [core.RouteNote].
  String routeNote(core.RouteNote note);

  /// Nazwa profilu. Nieznane `id` zostaje `id`: instancja może wystawić
  /// profil, którego ta wersja aplikacji nie zna, i lepiej pokazać `enduro`
  /// niż „Bez nazwy”.
  String profileLabel(String id);

  /// Jednozdaniowy opis profilu pod nazwą. `null` dla profilu, którego ta
  /// wersja nie zna — UI pokazuje wtedy `_comment` z pliku instancji.
  String? profileDescription(String id);

  /// Ostrzeżenie przed użyciem profilu. `null`, gdy profil go nie wymaga.
  String? profileWarning(core.RouteProfile profile);

  String ai(core.AiReason reason);

  /// Uwaga do planu z warstwy AI. Cicha podmiana jest zakazana: użytkownik
  /// ma wiedzieć, co dostał zamiast tego, o co prosił.
  String tripNote(core.TripNote note);

  /// Pętla wraca po własnych śladach na [share] dystansu (0..1).
  String loopRepeats(double share);

  /// Pętla bez bazy korytarzy — kotwice nie trafiły w kręte drogi.
  String get loopWithoutCorridors;

  /// Tryb miejscowości bez indeksu miejsc na instancji.
  String get loopWithoutPlaces;

  /// Własny generator nic nie ułożył, wynik pochodzi z `round_trip` silnika.
  String get loopFromEngine;

  /// Domyślna nazwa trasy w bibliotece.
  String routeName({
    String? start,
    String? finish,
    int? km,
    required int points,
  });

  /// Instancja zapamiętana, ale nie odpowiada, a kopii opisu nie ma.
  String restoreFailed(Object error);

  /// Zaproszenie do grupy po terminie.
  String get inviteExpired;

  /// Platforma nie daje pozycji (brak kanału, wyjątek z warstwy natywnej).
  String positionUnavailable(Object error);

  /// Użytkownik nie dał zgody na lokalizację.
  String get positionDenied;

  /// Strumień pozycji zerwał się w trakcie jazdy.
  String get positionLost;

  /// Rola punktu: start, meta albo punkt pośredni z numerem.
  String waypointRole(core.WaypointKind kind, int oneBasedIndex);

  /// Etykieta punktu trasy do listy i chipów. Bez nazwy — rola, nie
  /// współrzędne.
  String waypointLabel(core.Waypoint waypoint, int oneBasedIndex) {
    final name = waypoint.name;
    if (name != null && name.trim().isNotEmpty) return name;
    return waypointRole(waypoint.kind, oneBasedIndex);
  }

  /// Nazwa punktu leżącego w pobliżu miejscowości, ale nie w niej.
  String nearPlace(String name);

  /// Przyjazd po zmroku. [sunset] — czas zachodu, gdy da się go policzyć.
  String darkness(DateTime? sunset);

  /// Obiekt zamknięty teraz; [hours] — surowe `opening_hours` z OSM.
  String closedNow(String hours);

  /// Błędy pobierania regionu.
  String regionError(RegionError error);
}

/// Komplet zdań dla jednego języka.
class Phrases {
  const Phrases({
    required this.speechLocale,
    required this.modelLanguage,
    required this.maneuvers,
    required this.hazards,
    required this.status,
    required this.messages,
  });

  /// Język syntezatora mowy (BCP-47), np. `pl-PL`.
  final String speechLocale;

  /// Nazwa języka dla modelu w warstwie AI (`polski`, `English`) — w nim
  /// przychodzi opis trasy.
  final String modelLanguage;

  final ManeuverPhrases maneuvers;
  final HazardPhrases hazards;
  final StatusPhrases status;
  final MessagePhrases messages;

  /// Zdania dla języka bieżącego widgetu.
  static Phrases of(BuildContext context) =>
      phrasesFor(Localizations.localeOf(context));

  /// Zdanie dla zapowiedzi z [core.NavigationSession].
  ///
  /// Wyczerpujący `switch` po typie: dołożenie zapowiedzi w rdzeniu bez
  /// tłumaczenia tutaj nie przejdzie `dart analyze`.
  String announcement(core.Announcement what) => switch (what) {
    core.OffRoute() => maneuvers.offRoute,
    core.Arrived() => maneuvers.arrived,
    core.ManeuverAhead(:final instruction, :final distanceM) =>
      maneuvers.maneuverAhead(instruction, distanceM),
    core.HazardAhead(:final hazard, :final distanceM) => hazards.hazardAhead(
      hazard,
      distanceM,
    ),
  };
}

/// Języki z kompletem zdań. Kolejność jest kolejnością na liście wyboru.
const supportedLocales = [Locale('pl'), Locale('en')];

/// Zdania dla [locale]. Język bez kompletu dostaje angielski: obcokrajowiec
/// w Bieszczadach lepiej zrozumie angielski niż polski.
Phrases phrasesFor(Locale locale) => switch (locale.languageCode) {
      'pl' => plPhrases,
      _ => enPhrases,
    };

/// Wybór języka aplikacji z listy języków systemu: pierwszy obsługiwany,
/// a w jego braku angielski.
Locale resolveLocale(List<Locale>? system) {
  for (final l in system ?? const <Locale>[]) {
    for (final s in supportedLocales) {
      if (s.languageCode == l.languageCode) return s;
    }
  }
  return const Locale('en');
}
