import 'package:flutter/material.dart';

import 'tokens.dart';

/// Paleta aplikacji jako **dane**, nie jako gotowy motyw.
///
/// Dwie, bo wybór koloru na mapie rozstrzyga się patrząc na ekran, a nie
/// czytając opis: to samo `primary` na kaflach `moto-basic` (ciepłe,
/// jasne) wygląda inaczej niż na próbce w edytorze. Przełącznik siedzi
/// w ustawieniach, a nie w kodzie, żeby dało się je porównać w terenie.
enum MotoPalette {
  /// Dotychczasowa tożsamość aplikacji: brąz spod kół.
  ziemia(
    label: 'Ziemia',
    description: 'Ciepły brąz — dotychczasowy wygląd aplikacji.',
    seed: Color(0xFF7A4A2B),
    routeLight: Color(0xFFB3411A),
    routeDark: Color(0xFFFF8A5B),
  ),

  /// Grafit z bursztynowym akcentem. Powstała po tym, jak brąz okazał się
  /// zlewać z ciepłymi kaflami: chłodne, przygaszone tło oddaje kolor
  /// mapie, a akcent zostaje tam, gdzie ma być czytany (przyciski, trasa).
  azymut(
    label: 'Azymut',
    description: 'Grafit z bursztynem — mocniejszy kontrast na tle mapy.',
    seed: Color(0xFFC97B1E),
    routeLight: Color(0xFF1456B8),
    routeDark: Color(0xFF6FAEFF),
    surfaceLight: Color(0xFFF6F5F3),
    surfaceDark: Color(0xFF14161A),
  );

  const MotoPalette({
    required this.label,
    required this.description,
    required this.seed,
    required Color routeLight,
    required Color routeDark,
    Color? surfaceLight,
    Color? surfaceDark,
  })  : _routeLight = routeLight,
        _routeDark = routeDark,
        _surfaceLight = surfaceLight,
        _surfaceDark = surfaceDark;

  final String label;
  final String description;
  final Color seed;

  final Color _routeLight;
  final Color _routeDark;

  /// Nadpisanie tła. `null` = zostawiamy to, co wyliczy Material z ziarna.
  final Color? _surfaceLight;
  final Color? _surfaceDark;

  ColorScheme scheme(Brightness brightness) {
    final base = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    final surface =
        brightness == Brightness.light ? _surfaceLight : _surfaceDark;
    if (surface == null) return base;
    return base.copyWith(surface: surface);
  }

  /// Tokeny mapowe dla tej palety i tej jasności.
  ///
  /// Znak ograniczenia prędkości jest wszędzie taki sam — to znak drogowy,
  /// a nie element marki.
  MotoTokens tokens(Brightness brightness) {
    final light = brightness == Brightness.light;
    return MotoTokens(
      routeLine: light ? _routeLight : _routeDark,
      routeCasing:
          light ? const Color(0xFFFFFFFF) : const Color(0xFF0E1013),
      routeBehind:
          light ? const Color(0x59000000) : const Color(0x66FFFFFF),
      hereDot: light ? const Color(0xFF1A73E8) : const Color(0xFF7CB6FF),
      hereHalo: light ? const Color(0xFFFFFFFF) : const Color(0xFF0E1013),
      hazard: light ? const Color(0xFFB25000) : const Color(0xFFFFB77C),
      hazardSurface:
          light ? const Color(0xFFFFFFFF) : const Color(0xFF23262B),
      startPin: light ? const Color(0xFF2E7D32) : const Color(0xFF6ADF76),
      markerShadow:
          light ? const Color(0x61000000) : const Color(0x8A000000),
      speedLimitRing: const Color(0xFFD32F2F),
      speedLimitFace: const Color(0xFFFFFFFF),
      speedLimitInk: const Color(0xFF1B1B1B),
      onMapSurface:
          light ? const Color(0xF2FFFFFF) : const Color(0xF21A1C20),
    );
  }

  /// Odczyt z ustawień. Nieznana nazwa wraca do domyślnej zamiast
  /// wywracać start aplikacji.
  static MotoPalette byName(String? name) => MotoPalette.values.firstWhere(
        (p) => p.name == name,
        orElse: () => MotoPalette.ziemia,
      );
}
