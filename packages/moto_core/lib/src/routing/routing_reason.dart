/// Powód niepowodzenia routingu — **bez zdania dla użytkownika**.
///
/// Rdzeń nie układa zdań. Ten pakiet nie wie o Flutterze, MQTT, GPS-ie ani
/// FFI i tak samo nie ma wiedzieć o polszczyźnie: tekst powstaje w warstwie,
/// która zna język użytkownika. Tutaj zostaje sam powód i jego parametry.
///
/// Dlaczego `sealed`, a nie enum z mapą parametrów: aplikacja tłumaczy przez
/// `switch` po typie, więc **kompilator wyłapuje brakujące tłumaczenie**.
/// Dołożenie wariantu bez tekstu nie przejdzie `dart analyze`. Przy dwóch
/// językach i dwudziestu kilku powodach to jedyna obrona, która nie polega
/// na czyjejś pamięci.
///
/// Ta sama zasada, co w [ValhallaErrorCodes]: powody są **wspólne dla obu
/// silników** wszędzie tam, gdzie rada dla użytkownika jest ta sama.
/// „Punkt nie ma w pobliżu drogi” znaczy to samo z zasięgiem i bez niego,
/// a dwa brzmienia jednego problemu tylko utrudniałyby zgłoszenie błędu.
/// Osobny wariant istnieje tylko tam, gdzie różni się **co z tym zrobić**.
sealed class RoutingReason {
  const RoutingReason();
}

// --- Punkty i geometria ------------------------------------------------

/// Mniej niż dwa punkty.
final class TooFewPoints extends RoutingReason {
  const TooFewPoints();
}

/// Punkt poza pobranym regionem — rada: dociągnąć sąsiedni.
///
/// [pointIndex] liczony od zera albo `null`, gdy silnik nie powiedział
/// którego punktu dotyczy. Valhalla nie podaje go nigdy, GraphHopper podaje
/// w `hints` — zmyślony numer wskazywałby palcem na niewłaściwy punkt.
final class PointOutOfRegion extends RoutingReason {
  const PointOutOfRegion([this.pointIndex]);

  final int? pointIndex;
}

/// Punktu nie da się przypiąć do drogi przejezdnej tym profilem.
final class PointOffRoad extends RoutingReason {
  const PointOffRoad([this.pointIndex]);

  final int? pointIndex;
}

/// Punkty są, drogi między nimi przy tym profilu nie ma.
final class NoConnectionForProfile extends RoutingReason {
  const NoConnectionForProfile();
}

/// Silnik odpowiedział, ale bez żadnej trasy.
final class NoRouteReturned extends RoutingReason {
  const NoRouteReturned();
}

/// Odpowiedź bez geometrii — trasa bez punktów nie jest trasą.
final class ResponseWithoutGeometry extends RoutingReason {
  const ResponseWithoutGeometry();
}

/// Polilinia nie daje się odczytać.
final class GeometryUnreadable extends RoutingReason {
  const GeometryUnreadable();
}

/// Polilinia z instancji nie daje się odczytać, a najczęstszą przyczyną
/// jest rozjazd danych wysokościowych: polilinia 2D odczytana jako 3D daje
/// współrzędne wciąż wiarygodne, więc żaden warunek sensowności tego nie
/// łapie. Osobny wariant, bo rada jest inna niż przy [GeometryUnreadable] —
/// tu sprawdza się ustawienie instancji.
final class ElevationMismatch extends RoutingReason {
  const ElevationMismatch();
}

/// Odpowiedź nie jest tym, czym miała być (nie parsuje się jako trasa).
final class MalformedResponse extends RoutingReason {
  const MalformedResponse();
}

/// Instancja odpowiedziała kodem HTTP, ale treść nie jest odpowiedzią
/// routingu — najczęściej proxy albo strona logowania po drodze.
final class NotRoutingResponse extends RoutingReason {
  const NotRoutingResponse(this.statusCode);

  final int statusCode;
}

// --- Dostępność silników -----------------------------------------------

/// Instancja nieosiągalna. [url] idzie do komunikatu, bo najczęstszą
/// przyczyną jest literówka w adresie i użytkownik ma ją zobaczyć.
final class InstanceUnreachable extends RoutingReason {
  const InstanceUnreachable(this.url);

  final Uri url;
}

/// Silnik odmówił i podał własny powód. [engineMessage] jest **surowe
/// i nieprzetłumaczone** — pochodzi z serwera albo z biblioteki natywnej.
/// Pokazujemy je mimo to: nieznany numer błędu z oryginalną treścią jest
/// użyteczniejszy niż zgadnięta kategoria.
final class EngineRejected extends RoutingReason {
  const EngineRejected([this.engineMessage]);

  final String? engineMessage;
}

/// Biblioteka na telefonie nie wstała — najczęściej brak pobranego pliku
/// routingu dla regionu.
final class PhoneEngineNotStarted extends RoutingReason {
  const PhoneEngineNotStarted();
}

/// Aktor przestał odpowiadać w trakcie liczenia.
final class PhoneEngineStopped extends RoutingReason {
  const PhoneEngineStopped();
}

/// Ani instancji, ani pobranego regionu z plikiem routingu.
final class NoEngineAvailable extends RoutingReason {
  const NoEngineAvailable();
}

/// Tryb „tylko instancja”, a instancji nie ma.
final class OnlineOnlyButOffline extends RoutingReason {
  const OnlineOnlyButOffline();
}

// --- Pętle --------------------------------------------------------------

/// Wbudowany `round_trip` istnieje tylko po stronie instancji.
final class RoundTripNeedsInstance extends RoutingReason {
  const RoundTripNeedsInstance();
}

/// Valhalla nie ma odpowiednika `algorithm=round_trip`. To wejście jest
/// tylko fallbackiem — pętle składa `LoopPlanner` ze zwykłych tras.
final class RoundTripNotSupportedByPhone extends RoutingReason {
  const RoundTripNotSupportedByPhone();
}

/// Wbudowany generator instancji nie ułożył pętli.
final class RoundTripFailed extends RoutingReason {
  const RoundTripFailed();
}

/// Żaden z kandydatów `LoopPlanner` nie doszedł do skutku.
final class NoLoopFound extends RoutingReason {
  const NoLoopFound();
}

/// Profilu nie ma wśród profili offline. Walidator w CI tego pilnuje, więc
/// w praktyce znaczy to rozjazd assetów z `profiles/`.
final class UnknownOfflineProfile extends RoutingReason {
  const UnknownOfflineProfile(this.profileId);

  final String profileId;
}

// --- Usługi pomocnicze --------------------------------------------------

/// Wyszukiwarka miejsc odpowiedziała błędem.
final class SearchFailed extends RoutingReason {
  const SearchFailed(this.statusCode);

  final int statusCode;
}

/// Indeks miejscowości (dla kotwic pętli) odpowiedział błędem.
final class PlacesFailed extends RoutingReason {
  const PlacesFailed(this.statusCode);

  final int statusCode;
}

/// Nie udało się zapytać instancji o POI w okolicy.
final class PoiUnreachable extends RoutingReason {
  const PoiUnreachable();
}

/// Baza POI odpowiedziała błędem.
final class PoiFailed extends RoutingReason {
  const PoiFailed(this.statusCode);

  final int statusCode;
}
