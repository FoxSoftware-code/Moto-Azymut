import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moto_core/moto_core.dart';

import 'instance_config.dart';
import 'region_store.dart';
import 'regions_client.dart';
import 'sqlite_corridor_source.dart';

/// Skąd biorą się kręte korytarze dla generatora pętli i kształtowania tras.
///
/// **Plik lokalny wygrywa bezwarunkowo** — po to został pobrany. Nie ma tu
/// łańcucha „spytaj bazy, a jak nic nie zwróci, dopytaj instancję”: pusty
/// wynik z bazy to normalna odpowiedź („w tej okolicy nie ma krętych dróg”),
/// więc taki łańcuch znaczyłby, że tryb offline po cichu sięga do sieci —
/// dokładnie wtedy, kiedy użytkownik liczy, że tego nie robi.
///
/// Zwraca `null`, gdy nie ma ani pliku, ani zdolności `corridors`
/// w instancji. Generator pętli działa wtedy dalej, tylko snapuje do
/// surowego okręgu — i mówi o tym wprost po policzeniu.
CorridorSource? pickCorridorSource({
  required InstanceConfig? instance,
  required String? localPath,
  required HttpTransport transport,
}) {
  if (localPath != null && File(localPath).existsSync()) {
    try {
      return SqliteCorridorSource.open(localPath);
    } on Object catch (e) {
      // Uszkodzona baza nie może wyłączyć planowania. Spadamy do instancji,
      // ale nie po cichu — bez tego logu jedyną oznaką byłyby gorsze pętle.
      debugPrint('Baza korytarzy na dysku jest nieczytelna, biorę z instancji: $e');
    }
  }
  if (instance == null || !instance.can('corridors')) return null;
  final endpoint = instance.endpointUri('corridors');
  if (endpoint == null) return null;
  return HttpCorridorSource(endpoint: endpoint, transport: transport);
}

/// Ścieżka do bazy korytarzy pobranej razem z regionem — o ile region jest
/// wybrany, ma ten rodzaj pliku i plik nadal istnieje.
String? localCorridorsPath(RegionStore? regions, String? regionId) {
  if (regions == null || regionId == null) return null;
  final path = regions[regionId]?.paths[RegionKind.corridors];
  if (path == null || !File(path).existsSync()) return null;
  return path;
}

/// Źródło korytarzy, które da się podmienić bez przebudowy planera.
///
/// [PlannerModel] dostaje bazę raz, przy powstaniu, i buduje na niej
/// [LoopPlanner]. Tymczasem źródło zmienia się w trakcie: użytkownik
/// przełącza aktywny region albo dociąga bazę do już pobranej mapy.
/// Przebudowa modelu byłaby prostsza, ale kasowałaby ułożone punkty trasy —
/// za wysoka cena za zmianę, o której planer nie musi nic wiedzieć.
class ActiveCorridorSource implements CorridorSource {
  ActiveCorridorSource([this._inner]);

  CorridorSource? _inner;

  /// Czy jest z czego korzystać. Planer pokazuje na tej podstawie, czy pętla
  /// snapowała do korytarzy, czy do surowego okręgu.
  bool get available => _inner != null;

  /// Czy korytarze idą z pliku na telefonie, a nie z instancji.
  bool get isLocal => _inner is SqliteCorridorSource;

  /// Podmienia źródło i zamyka poprzednie, jeśli trzymało plik.
  void swap(CorridorSource? next) {
    if (identical(_inner, next)) return;
    final previous = _inner;
    _inner = next;
    if (previous is SqliteCorridorSource) previous.close();
  }

  @override
  Future<List<Corridor>> near(
    LatLng center,
    double radiusM, {
    int limit = 20,
    double? maxCurvature,
  }) async {
    final inner = _inner;
    if (inner == null) return const [];
    return inner.near(center, radiusM, limit: limit, maxCurvature: maxCurvature);
  }

  void close() => swap(null);
}
