import 'dart:convert';

import '../../loop/corridor_shaper.dart';
import '../profiles.dart';
import 'offline_profile.dart';

/// Buduje zapytanie `/route` dla Valhalli.
///
/// Czysta funkcja: żadnego stanu, żadnego wejścia-wyjścia, więc testuje się
/// bez silnika. Ten sam JSON zrozumie `tyr::actor_t` w procesie i serwer
/// Valhalli po HTTP — schemat jest jeden.
String buildRouteRequest({
  required List<ShapedLocation> locations,
  required OfflineProfile profile,
  ProfileTuning tuning = ProfileTuning.neutral,
  String language = 'pl-PL',
}) {
  if (locations.length < 2) {
    throw ArgumentError('Trasa potrzebuje co najmniej dwóch punktów.');
  }
  return jsonEncode({
    'locations': [
      for (final l in locations)
        {
          'lat': l.position.lat,
          'lon': l.position.lon,
          // `through` = przejazd bez zatrzymania. Punkt użytkownika jest
          // przystankiem (`break`): silnik ma prawo tam zawrócić i podzielić
          // trasę na etapy. Korytarz dorzucony przez CorridorRouteShaper
          // tylko przewleka trasę przez kręty odcinek — z `break` w środku
          // nawigacja ogłaszałaby przyjazd do miejsca, o które nikt nie prosił.
          'type': l.through ? 'through' : 'break',
        },
    ],
    'costing': profile.costing,
    'costing_options': {
      profile.costing: profile.costingOptions(tuning),
    },
    'directions_options': {
      'units': 'kilometers',
      'language': language,
    },
    // Instrukcje są potrzebne: to z nich powstają manewry nawigacji.
    'directions_type': 'maneuvers',
    // Identyfikator trasy w odpowiedzi — ułatwia diagnostykę, nic nie kosztuje.
    'id': 'moto-router',
  });
}

/// Konfiguracja silnika przekazywana przy jego tworzeniu.
///
/// Generowana w kodzie, a nie czytana z pliku na dysku: jedyne, co się w niej
/// zmienia, to ścieżka do kafli, a plik konfiguracyjny byłby kolejnym
/// artefaktem do zsynchronizowania z aplikacją.
String buildEngineConfig({
  required String tileExtractPath,
  int maxLocations = 24,
  int maxDistanceM = 800000,
}) =>
    jsonEncode({
      'mjolnir': {
        // Jeden plik `.tar` z indeksem, czytany przez mmap — stąd niskie
        // zużycie pamięci mimo grafu wielkości setek megabajtów.
        'tile_extract': tileExtractPath,
        'tile_dir': '',
        // Bez stref czasowych i granic administracyjnych: do policzenia
        // trasy nie są potrzebne, a dokładałyby megabajty do pobrania.
        'timezone': '',
        'admin': '',
      },
      'service_limits': {
        'motorcycle': {
          // Sufit lokalizacji obejmuje punkty użytkownika ORAZ korytarze
          // wstrzyknięte przez shaper (max_via w profilu offline).
          'max_locations': maxLocations,
          'max_distance': maxDistanceM,
          'max_matrix_distance': maxDistanceM,
          'max_matrix_location_pairs': 1,
        },
        'max_exclude_locations': 0,
        'max_exclude_polygons_length': 0,
      },
      // Loki szuka krawędzi w tym promieniu od punktu. Domyślne zero
      // znaczy „dokładnie na drodze", a punkt postawiony palcem na mapie
      // rzadko taki jest.
      'loki': {
        'service_defaults': {
          'radius': 20,
          'minimum_reachability': 50,
          'search_cutoff': 35000,
        },
      },
    });
