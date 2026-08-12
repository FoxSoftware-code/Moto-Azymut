/// Silnik routingu działający **w tym samym procesie**, co aplikacja.
///
/// Odpowiednik [HttpTransport] dla warstwy natywnej i z tego samego powodu:
/// rdzeń nie zna `dart:ffi`, nie zna Androida i nie zna izolatów, a mimo to
/// ma się testować bez żadnego z nich.
///
/// Kontrakt jest wąski, bo Valhalla taki jest: `tyr::actor_t` bierze JSON
/// i oddaje JSON — dokładnie ten sam schemat, co jej API HTTP. Dzięki temu
/// jeden builder zapytań i jeden parser obsługują i silnik na telefonie,
/// i ewentualny serwer.
abstract class ValhallaActor {
  /// Liczy trasę. [requestJson] i wynik są w formacie `/route` Valhalli.
  ///
  /// Błąd silnika ma wrócić jako **odpowiedź** z polem `error_code`, a nie
  /// jako wyjątek — wtedy po stronie Darta jest jedna ścieżka parsowania.
  /// Wyjątkiem sygnalizujemy tylko to, że silnika nie ma ([ValhallaUnavailable]).
  Future<String> route(String requestJson);

  /// Czy silnik wstał i ma kafle. `false` znaczy, że nie ma sensu pytać.
  bool get ready;
}

/// Silnik nie wstał: nie ma biblioteki natywnej albo nie ma kafli regionu.
///
/// To nie jest błąd trasy, tylko brak narzędzia — i UI mówi o tym inaczej
/// („pobierz plik routingu”), niż o punkcie bez drogi w pobliżu.
class ValhallaUnavailable implements Exception {
  const ValhallaUnavailable(this.message);

  final String message;

  @override
  String toString() => 'Silnik offline niedostępny: $message';
}
