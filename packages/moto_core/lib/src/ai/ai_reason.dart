/// Powód niepowodzenia warstwy AI — **bez zdania dla użytkownika**.
///
/// Ta sama zasada, co przy `RoutingReason`: rdzeń oddaje powód z parametrami,
/// a zdanie składa warstwa, która zna język użytkownika. `sealed`, więc
/// kompilator pilnuje kompletności tłumaczenia.
sealed class AiReason {
  const AiReason();
}

/// Użytkownik nie napisał nic.
final class EmptyPrompt extends AiReason {
  const EmptyPrompt();
}

/// Model nie oddał opisu trasy.
final class NoDescription extends AiReason {
  const NoDescription();
}

/// Model odpowiedział czymś, czego nie da się odczytać: nie-JSON, brak
/// `choices`, brak treści, zły kształt obiektu.
///
/// **Świadomie jeden powód na wszystkie te przypadki.** Rozróżnienie ma
/// wartość wyłącznie diagnostyczną (i zostaje w `details`), a użytkownik
/// i tak nie zrobi z nim nic innego: warstwa AI nie odpowiedziała sensownie.
final class MalformedAiResponse extends AiReason {
  const MalformedAiResponse();
}

/// Nie udało się w ogóle połączyć.
final class AiUnreachable extends AiReason {
  const AiUnreachable();
}

/// 401/403 — klucz odrzucony.
final class AiKeyRejected extends AiReason {
  const AiKeyRejected();
}

/// 404 — pod tym adresem nie ma endpointu zgodnego z OpenAI.
final class AiEndpointNotFound extends AiReason {
  const AiEndpointNotFound();
}

/// 429 — za dużo zapytań.
final class AiRateLimited extends AiReason {
  const AiRateLimited();
}

/// Inny kod HTTP.
final class AiHttpError extends AiReason {
  const AiHttpError(this.statusCode);

  final int statusCode;
}

/// Dostawca podał własny powód. Treść jest **surowa i nieprzetłumaczona** —
/// bywa jedyną informacją o tym, co jest nie tak (zły model, brak klucza,
/// wyczerpany limit), więc szkoda ją tracić.
final class AiProviderMessage extends AiReason {
  const AiProviderMessage(this.text);

  final String text;
}

/// Baza POI instancji nie zna nic w okolicy — nie ma z czego ułożyć trasy.
final class NoPlacesNearby extends AiReason {
  const NoPlacesNearby();
}

/// Uwaga do planu z warstwy AI — **bez zdania**.
///
/// Notatki mówią, w czym plan odbiega od zamówienia: że kategorii POI tu nie
/// ma, że trasa wyszła dłuższa, że startu nie udało się rozpoznać. Cicha
/// podmiana jest zakazana — użytkownik ma wiedzieć, co dostał zamiast tego,
/// o co prosił. Zdania składa aplikacja.
sealed class TripNote {
  const TripNote();
}

/// W okolicy nie ma nic z zamówionych kategorii — szukamy bez filtra.
final class NoPoiOfKind extends TripNote {
  const NoPoiOfKind(this.tags);

  final List<String> tags;
}

/// Trasa policzona, ale opisu z modelu nie udało się pobrać.
final class DescriptionUnavailable extends TripNote {
  const DescriptionUnavailable();
}

/// Trasa wyszła istotnie dłuższa, niż zamówiono.
final class LongerThanAsked extends TripNote {
  const LongerThanAsked({required this.askedKm, required this.actualKm});

  final int askedKm;
  final int actualKm;
}

/// Instancja nie wystawia geokodera, więc start wzięty z pozycji.
final class NoGeocoderForStart extends TripNote {
  const NoGeocoderForStart(this.query);

  final String query;
}

/// Geokoder nie zna tego miejsca.
final class StartNotFound extends TripNote {
  const StartNotFound(this.query);

  final String query;
}

/// Geokoder nie odpowiedział.
final class GeocoderUnavailable extends TripNote {
  const GeocoderUnavailable(this.query);

  final String query;
}
