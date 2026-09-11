import 'dart:convert';

import '../geo.dart';
import '../models.dart';
import '../routing/routing_provider.dart';
import '../routing/routing_reason.dart';

/// Miejsce znalezione przez wyszukiwarkę.
class Place {
  const Place({
    required this.position,
    required this.label,
    this.detail,
    this.kind,
  });

  final LatLng position;

  /// Pierwsza linia: nazwa albo ulica z numerem.
  final String label;

  /// Druga linia: miejscowość, region, kraj — to, co odróżnia dwie Wólki.
  final String? detail;

  /// `osm_value` z Photona (`city`, `fuel`, `peak`…). Do ikony, nie do logiki.
  final String? kind;
}

/// Zamiana tekstu na współrzędne. Osobny kontrakt, bo instancja może nie
/// mieć geokodera (profil bez Photona) i aplikacja musi to przeżyć.
abstract class Geocoder {
  /// [near] przesuwa wyniki bliżej kierowcy — „Nowa Wieś” bez kontekstu
  /// jest w Polsce bezużyteczne.
  Future<List<Place>> search(String query, {LatLng? near, int limit});
}

/// Klient Photona (`/geocode`), czyli tego, co instancja stawia w profilu
/// `full`. Photon jest open source i chodzi na danych OSM — żadnego konta
/// ani klucza API, zgodnie z resztą projektu.
class PhotonGeocoder implements Geocoder {
  const PhotonGeocoder({
    required this.endpoint,
    required this.transport,
    this.lang = 'pl',
  });

  final Uri endpoint;
  final HttpTransport transport;
  final String lang;

  @override
  Future<List<Place>> search(String query, {LatLng? near, int limit = 8}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final url = endpoint.replace(queryParameters: {
      ...endpoint.queryParameters,
      'q': trimmed,
      'lang': lang,
      'limit': '$limit',
      if (near != null) 'lat': '${near.lat}',
      if (near != null) 'lon': '${near.lon}',
    });

    final reply = await transport.get(url);
    if (!reply.ok) {
      throw RoutingException(
        RoutingErrorKind.server,
        SearchFailed(reply.statusCode),
      );
    }
    return parse(reply.body);
  }

  /// Wystawione osobno, żeby dało się testować bez sieci.
  static List<Place> parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    final features = decoded['features'];
    if (features is! List) return const [];

    final out = <Place>[];
    for (final raw in features) {
      if (raw is! Map) continue;
      final geometry = raw['geometry'];
      if (geometry is! Map) continue;
      final coords = geometry['coordinates'];
      if (coords is! List || coords.length < 2) continue;
      final lon = (coords[0] as num?)?.toDouble();
      final lat = (coords[1] as num?)?.toDouble();
      if (lat == null || lon == null) continue;

      final props = raw['properties'] is Map
          ? (raw['properties'] as Map).cast<String, Object?>()
          : const <String, Object?>{};
      out.add(Place(
        position: LatLng(lat, lon),
        label: _label(props),
        detail: _detail(props),
        kind: props['osm_value'] as String?,
      ));
    }
    return out;
  }

  /// Nazwa, a gdy jej nie ma — adres. Photon zwraca `name` tylko dla
  /// obiektów nazwanych; dla zwykłego domu są `street` i `housenumber`.
  static String _label(Map<String, Object?> props) {
    final name = (props['name'] as String?)?.trim();
    if (name != null && name.isNotEmpty) return name;
    final street = (props['street'] as String?)?.trim();
    final number = (props['housenumber'] as String?)?.trim();
    if (street != null && street.isNotEmpty) {
      return number == null || number.isEmpty ? street : '$street $number';
    }
    return (props['city'] as String?) ??
        (props['state'] as String?) ??
        (props['country'] as String?) ??
        'Bez nazwy';
  }

  static String? _detail(Map<String, Object?> props) {
    final parts = <String>[
      for (final key in ['city', 'county', 'state', 'country'])
        if ((props[key] as String?)?.trim().isNotEmpty ?? false)
          (props[key] as String).trim(),
    ];
    // „Kielce, Kielce, świętokrzyskie” czyta się gorzej niż „Kielce,
    // świętokrzyskie” — powtórzenia lecą precz.
    final unique = <String>[];
    for (final part in parts) {
      if (!unique.contains(part) && part != _label(props)) unique.add(part);
    }
    return unique.isEmpty ? null : unique.join(', ');
  }
}
