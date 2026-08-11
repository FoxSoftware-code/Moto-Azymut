import 'dart:convert';

import 'package:moto_core/moto_core.dart';

import 'instance_config.dart';

/// Warstwa ostrzeżeń pobrana z instancji.
///
/// Jeden plik GeoJSON na region — dla Polski to ~600 urządzeń GITD plus
/// punkty z OSM, czyli rząd setek kilobajtów. Pobieramy raz na sesję
/// i trzymamy w pamięci; filtrowanie do trasy robi rdzeń.
class HazardsClient {
  HazardsClient({required this.transport});

  final HttpTransport transport;

  List<Hazard>? _cache;
  String? _attribution;

  /// Atrybucja warstwy („© OpenStreetMap contributors, ODbL; GITD CANARD,
  /// CC0”). Licencje wymagają jej pokazania tam, gdzie widać dane.
  String? get attribution => _attribution;

  /// Zwraca ostrzeżenia albo pustą listę, gdy instancja ich nie ma.
  ///
  /// Brak warstwy nie jest błędem i nie ma prawa zatrzymać planowania —
  /// instancja w kraju, w którym ostrzeganie o fotoradarach jest zabronione,
  /// po prostu nie wystawia tego zasobu.
  Future<List<Hazard>> load(InstanceConfig instance) async {
    final cached = _cache;
    if (cached != null) return cached;
    if (!instance.can('hazards')) return const [];
    final url = instance.endpointUri('hazards');
    if (url == null) return const [];

    try {
      final reply = await transport.get(url);
      if (!reply.ok) return _remember(const []);
      final decoded = jsonDecode(reply.body);
      _attribution = Hazard.attributionOf(decoded);
      return _remember(Hazard.fromGeoJson(decoded));
    } on Object catch (_) {
      // Zerwana sieć w połowie trasy nie może wywalić planera. Zapamiętujemy
      // pustą listę tylko na tę próbę — następne wejście spróbuje znowu.
      return const [];
    }
  }

  List<Hazard> _remember(List<Hazard> hazards) {
    _cache = hazards;
    return hazards;
  }

  void clear() {
    _cache = null;
    _attribution = null;
  }
}
