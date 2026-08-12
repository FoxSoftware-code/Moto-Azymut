import 'dart:convert';

import '../../models.dart';

/// Błędy Valhalli w kategoriach, którymi mówi reszta aplikacji.
///
/// Komunikaty są **te same**, co w [RemoteGraphHopper]: użytkownik nie ma
/// widzieć, który silnik policzył trasę. „Punkt 2 nie ma w pobliżu drogi
/// przejezdnej tym profilem” znaczy to samo z zasięgiem i bez niego, a
/// dwa różne brzmienia tego samego problemu tylko utrudniałyby zgłoszenie
/// błędu.
///
/// Numery pochodzą z dokumentacji API Valhalli (Loki 1xx — lokalizacje
/// i parametry, Odin 2xx — budowa trasy, Thor 4xx — samo szukanie drogi).
/// Nieznany numer wpada w [RoutingErrorKind.unknown] z oryginalną treścią,
/// zamiast być zgadywany.
abstract final class ValhallaErrorCodes {
  /// Nie ma krawędzi w pobliżu punktu — najczęściej punkt na polu albo
  /// zamienione lat/lon.
  static const noSuitableEdges = 171;

  /// Punkt poza obszarem, który mają kafle.
  static const outsideTiles = 154;

  /// Rozłączne fragmenty grafu: punkty są, drogi między nimi nie ma.
  static const unconnectedRegions = 170;

  /// Thor nie znalazł ścieżki przy tym costingu.
  static const noPathFound = 442;
}

/// Zamienia odpowiedź z `error_code` na wyjątek rdzenia.
///
/// Bez numeru punktu, w odróżnieniu od [RemoteGraphHopper]: GraphHopper
/// podaje `point_index` w `hints`, Valhalla nie podaje go wcale. Zdanie
/// bez numeru jest mniej pomocne, ale zmyślony numer wskazywałby palcem
/// na niewłaściwy punkt.
RoutingException valhallaError(Map<String, Object?> json) {
  final code = (json['error_code'] as num?)?.toInt();
  final message = (json['error'] as String?)?.trim();

  return switch (code) {
    ValhallaErrorCodes.noSuitableEdges => RoutingException(
        RoutingErrorKind.pointNotFound,
        'Któryś z punktów nie ma w pobliżu drogi przejezdnej tym profilem.',
        details: message,
      ),
    ValhallaErrorCodes.outsideTiles => RoutingException(
        RoutingErrorKind.pointOutOfBounds,
        'Trasa wychodzi poza pobrany region — pobierz sąsiedni region '
        'i spróbuj ponownie.',
        details: message,
      ),
    ValhallaErrorCodes.unconnectedRegions ||
    ValhallaErrorCodes.noPathFound =>
      RoutingException(
        RoutingErrorKind.noConnection,
        'Nie ma połączenia między punktami przy tym profilu. '
        'Poluzuj profil albo przesuń punkt.',
        details: message,
      ),
    _ => RoutingException(
        RoutingErrorKind.server,
        message == null || message.isEmpty
            ? 'Silnik na telefonie nie policzył trasy.'
            : 'Silnik na telefonie: $message',
        details: json,
      ),
  };
}

/// Odpowiedź, którą warstwa natywna oddaje zamiast wyniku, kiedy sama
/// się wywali. Trzymamy to tutaj, żeby strona Darta miała **jedną**
/// ścieżkę parsowania: cokolwiek się stanie, przychodzi JSON.
String valhallaErrorJson(int code, String message) => jsonEncode({
      'error_code': code,
      'error': message,
      'status_code': 400,
    });
