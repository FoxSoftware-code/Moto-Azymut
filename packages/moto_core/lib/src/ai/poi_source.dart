import 'dart:convert';

import '../geo.dart';
import '../models.dart';
import '../routing/routing_provider.dart';

/// Punkt zainteresowania z OSM. **Jedyne** źródło współrzędnych dla
/// warstwy AI — model językowy nigdy ich nie podaje.
class Poi {
  const Poi({
    required this.id,
    required this.category,
    required this.position,
    this.name,
    this.distanceM,
    this.elevationM,
    this.tags = const {},
  });

  final int id;

  /// Kategoria z pipeline'u (`zamek`, `widok`, `wodospad`…) — ta sama,
  /// której model używa w `poi_tags`.
  final String category;
  final String? name;
  final LatLng position;

  /// Odległość od punktu zapytania, policzona przez instancję.
  final double? distanceM;
  final double? elevationM;
  final Map<String, String> tags;

  /// Etykieta na mapę i do opisu. POI bez nazwy nie wchodzą do wyniku,
  /// ale format danych ich nie zabrania — stąd zapasowa kategoria.
  String get label => (name?.trim().isNotEmpty ?? false) ? name!.trim() : category;
}

/// Kandydaci na punkty trasy. Osobny kontrakt, bo instancja może nie mieć
/// bazy POI — planowanie językiem naturalnym jest wtedy po prostu
/// niedostępne, zamiast zwracać wymyślone miejsca.
abstract class PoiSource {
  Future<List<Poi>> near(
    LatLng center,
    double radiusM, {
    List<String> categories,
    int limit,
  });
}

/// POI z instancji (`GET /poi`). Serwuje je `scripts/poi_server.py`,
/// zdolność w `instance.json` nazywa się `poi`.
///
/// W przeciwieństwie do korytarzy awaria **nie jest cicha**: pusty wynik
/// znaczy „nic tam nie ma”, a to zupełnie inna informacja niż „instancja
/// nie odpowiada”. Pierwsze jest odpowiedzią, drugie — awarią.
class HttpPoiSource implements PoiSource {
  const HttpPoiSource({required this.endpoint, required this.transport});

  final Uri endpoint;
  final HttpTransport transport;

  @override
  Future<List<Poi>> near(
    LatLng center,
    double radiusM, {
    List<String> categories = const [],
    int limit = 40,
  }) async {
    final url = endpoint.replace(queryParameters: {
      ...endpoint.queryParameters,
      'lat': '${center.lat}',
      'lon': '${center.lon}',
      'r': '${radiusM.round()}',
      'limit': '$limit',
      if (categories.isNotEmpty) 'categories': categories.join(','),
    });

    final HttpReply reply;
    try {
      reply = await transport.get(url);
    } on Object catch (e) {
      throw RoutingException(
        RoutingErrorKind.network,
        'Nie udało się zapytać instancji o miejsca w okolicy.',
        details: e,
      );
    }
    if (!reply.ok) {
      throw RoutingException(
        RoutingErrorKind.server,
        'Baza miejsc odpowiedziała błędem ${reply.statusCode}.',
      );
    }
    return parse(reply.body);
  }

  /// Wystawione osobno, żeby dało się testować bez sieci.
  static List<Poi> parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    final items = decoded['poi'];
    if (items is! List) return const [];

    final out = <Poi>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final lat = (raw['lat'] as num?)?.toDouble();
      final lon = (raw['lon'] as num?)?.toDouble();
      final category = raw['category'] as String?;
      if (lat == null || lon == null || category == null) continue;
      out.add(Poi(
        id: (raw['id'] as num?)?.toInt() ?? out.length,
        category: category,
        name: raw['name'] as String?,
        position: LatLng(lat, lon),
        distanceM: (raw['distance_m'] as num?)?.toDouble(),
        elevationM: (raw['elevation'] as num?)?.toDouble(),
        tags: {
          if (raw['tags'] is Map)
            for (final e in (raw['tags'] as Map).entries)
              if (e.value != null) '${e.key}': '${e.value}',
        },
      ));
    }
    return out;
  }
}

/// Źródło z pamięci — testy i podgląd bez instancji.
class InMemoryPoiSource implements PoiSource {
  const InMemoryPoiSource(this.items);

  final List<Poi> items;

  @override
  Future<List<Poi>> near(
    LatLng center,
    double radiusM, {
    List<String> categories = const [],
    int limit = 40,
  }) async {
    final hits = <(double, Poi)>[
      for (final p in items)
        if (categories.isEmpty || categories.contains(p.category))
          (haversine(center, p.position), p),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [
      for (final h in hits)
        if (h.$1 <= radiusM) Poi(
            id: h.$2.id,
            category: h.$2.category,
            name: h.$2.name,
            position: h.$2.position,
            distanceM: h.$1,
            elevationM: h.$2.elevationM,
            tags: h.$2.tags,
          ),
    ].take(limit).toList();
  }
}
