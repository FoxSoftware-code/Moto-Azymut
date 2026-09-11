import 'dart:convert';

import '../geo.dart';
import '../models.dart';
import '../routing/routing_provider.dart';
import '../routing/routing_reason.dart';
import 'geocoder.dart';

/// Miejsca w promieniu punktu — czyli pytanie „co tu jest?", a nie
/// „gdzie jest to, co wpisałem".
///
/// Osobny kontrakt od [Geocoder], bo to zupełnie inne zapytanie i inna
/// dostępność: wyszukiwarka po nazwie stoi w każdej instancji z Photonem,
/// a przeszukiwanie po promieniu wystawia dopiero lokalny indeks
/// (`scripts/geocode_server.py`). Instancja może mieć jedno bez drugiego
/// i aplikacja musi to przeżyć, zamiast wyłączać wyszukiwanie razem
/// z pętlą przez miejscowości.
abstract class PlaceSource {
  /// Miejscowości w promieniu [radiusM] od [center], od najbliższej.
  ///
  /// [maxRank] odcina drobiznę: 0 to miasto, 2 wieś, 4 przysiółek. Pętla
  /// „przez miejscowości" ma prowadzić przez miejsca, które da się komuś
  /// nazwać, a nie przez każdą samotną zagrodę z tabliczką.
  Future<List<RankedPlace>> near(
    LatLng center,
    double radiusM, {
    int limit,
    int maxRank,
  });
}

/// Miejsce z wagą ważności. [Place] samo w sobie jej nie niesie, bo do
/// podpowiedzi w wyszukiwarce nie jest potrzebna — a przy układaniu pętli
/// decyduje o tym, czy trasa idzie przez miasteczka, czy przez pola.
class RankedPlace {
  const RankedPlace({
    required this.place,
    required this.rank,
    this.population,
  });

  final Place place;

  /// Mniej znaczy ważniejsze: 0 miasto, 1 miasteczko, 2 wieś, 4 przysiółek.
  final int rank;

  final int? population;

  LatLng get position => place.position;
  String get name => place.label;
}

/// Klient `/geocode/near` z lokalnego indeksu instancji.
///
/// Gdy instancja tego endpointu nie ma — bo stoi na gołym Photonie albo na
/// starszej wersji `geocode_server.py` — zwracamy pustą listę zamiast rzucać.
/// Wywołujący ma wtedy potraktować tryb „przez miejscowości" jako
/// niedostępny; to jest ta sama zasada, co przy braku bazy korytarzy.
class HttpPlaceSource implements PlaceSource {
  const HttpPlaceSource({required this.endpoint, required this.transport});

  /// Ten sam adres, co geokoder (`/geocode`) — dokładamy `/near`.
  final Uri endpoint;
  final HttpTransport transport;

  @override
  Future<List<RankedPlace>> near(
    LatLng center,
    double radiusM, {
    int limit = 12,
    int maxRank = 3,
  }) async {
    final url = endpoint.replace(
      path: '${endpoint.path}/near',
      queryParameters: {
        'lat': '${center.lat}',
        'lon': '${center.lon}',
        'radius': '${radiusM.round()}',
        'limit': '$limit',
        'max_rank': '$maxRank',
      },
    );
    final reply = await transport.get(url);
    // 404 to „ta instancja tego nie umie", a nie awaria.
    if (reply.statusCode == 404) return const [];
    if (!reply.ok) {
      throw RoutingException(
        RoutingErrorKind.server,
        PlacesFailed(reply.statusCode),
      );
    }
    return parse(reply.body);
  }

  /// Wystawione osobno, żeby dało się testować bez sieci. Kształt jest ten
  /// sam, co u Photona (GeoJSON), więc parsowanie miejsca idzie przez
  /// [PhotonGeocoder.parse] — różnica jest tylko w `rank` i `population`,
  /// których Photon nie podaje.
  static List<RankedPlace> parse(String body) {
    // Ucięta odpowiedź nie może wywrócić planowania: jedna pętla to
    // kilkanaście zapytań w tle, a [PhotonGeocoder.parse] rzuca
    // `FormatException` na niedomkniętym JSON-ie. Przy wyszukiwarce ten
    // wyjątek jest w porządku (widać go od razu, człowiek powtórzy), tutaj
    // kosztowałby całą pętlę przez jeden zgubiony pakiet.
    final List<Place> places;
    try {
      places = PhotonGeocoder.parse(body);
    } on FormatException {
      return const [];
    }
    final ranks = _ranks(body);
    return [
      for (var i = 0; i < places.length; i++)
        RankedPlace(
          place: places[i],
          rank: i < ranks.length ? ranks[i].$1 : 9,
          population: i < ranks.length ? ranks[i].$2 : null,
        ),
    ];
  }

  /// `rank` i `population` idą w `properties` obok pól Photona, więc
  /// wyciągamy je drugim przejściem — kolejność cech jest ta sama.
  static List<(int, int?)> _ranks(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return const [];
    }
    final features = decoded is Map ? decoded['features'] : null;
    if (features is! List) return const [];
    return [
      for (final raw in features)
        if (raw is Map)
          (
            ((raw['properties'] as Map?)?['rank'] as num?)?.toInt() ?? 9,
            ((raw['properties'] as Map?)?['population'] as num?)?.toInt(),
          ),
    ];
  }
}
