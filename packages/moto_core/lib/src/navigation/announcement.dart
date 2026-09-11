import '../hazards/hazards.dart';
import '../models.dart';

/// Co nawigacja ma w tej chwili powiedzieć — **bez zdania**.
///
/// `NavigationSession` decyduje KIEDY się odezwać (progi, histereza,
/// „każdy próg tylko raz”), a nie CO powiedzieć. Zdanie składa aplikacja,
/// w języku użytkownika: rdzeń nie wie o Flutterze ani o polszczyźnie.
///
/// `sealed`, więc aplikacja robi wyczerpujący `switch` i kompilator wyłapie
/// zapowiedź bez tłumaczenia.
sealed class Announcement {
  const Announcement();
}

/// Kierowca zjechał z trasy (po potwierdzeniach, nie z jednego odczytu).
final class OffRoute extends Announcement {
  const OffRoute();
}

/// Dojazd do celu.
final class Arrived extends Announcement {
  const Arrived();
}

/// Manewr przed nami. [distanceM] jest **surowa** — zaokrąglenie „jak mówi
/// człowiek” należy do warstwy językowej, bo w każdym języku wygląda inaczej.
final class ManeuverAhead extends Announcement {
  const ManeuverAhead(this.instruction, this.distanceM);

  final Instruction instruction;
  final double distanceM;
}

/// Ostrzeżenie przed nami (fotoradar, ostry zakręt, przejazd kolejowy).
final class HazardAhead extends Announcement {
  const HazardAhead(this.hazard, this.distanceM);

  final Hazard hazard;
  final double distanceM;
}
