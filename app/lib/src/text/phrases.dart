import 'package:moto_core/moto_core.dart' as core;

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
/// Dodanie języka: nowa klasa implementująca oba interfejsy plus wpis
/// w [phrasesFor].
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

/// Komplet zdań dla jednego języka.
class Phrases {
  const Phrases({required this.maneuvers, required this.hazards});

  final ManeuverPhrases maneuvers;
  final HazardPhrases hazards;

  /// Zdanie dla zapowiedzi z [core.NavigationSession].
  ///
  /// Wyczerpujący `switch` po typie: dołożenie zapowiedzi w rdzeniu bez
  /// tłumaczenia tutaj nie przejdzie `dart analyze`.
  String announcement(core.Announcement what) => switch (what) {
        core.OffRoute() => maneuvers.offRoute,
        core.Arrived() => maneuvers.arrived,
        core.ManeuverAhead(:final instruction, :final distanceM) =>
          maneuvers.maneuverAhead(instruction, distanceM),
        core.HazardAhead(:final hazard, :final distanceM) =>
          hazards.hazardAhead(hazard, distanceM),
      };
}
