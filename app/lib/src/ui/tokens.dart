import 'package:flutter/material.dart';

/// Odstępy. Jedna skala na całą aplikację, żeby „trochę więcej miejsca”
/// nie znaczyło 6 dp w jednym ekranie i 7 dp w drugim.
///
/// Wartości są wielokrotnościami czwórki, bo Material tak liczy siatkę,
/// a mieszanie skal widać na styku dwóch kart lepiej niż w kodzie.
abstract final class MotoSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

/// Promienie zaokrągleń. Im większy element, tym większy promień —
/// arkusz z promieniem guzika wygląda na przyklejony do dołu ekranu.
abstract final class MotoRadius {
  static const BorderRadius sm = BorderRadius.all(Radius.circular(8));
  static const BorderRadius md = BorderRadius.all(Radius.circular(12));
  static const BorderRadius lg = BorderRadius.all(Radius.circular(16));
  static const BorderRadius pill = BorderRadius.all(Radius.circular(20));
  static const BorderRadius sheet =
      BorderRadius.vertical(top: Radius.circular(28));
}

/// Cele dotykowe. Aplikacja jest obsługiwana w rękawicy, na stojącym
/// motocyklu, więc domyślne 40 dp Materiala to za mało — 52 dp bierze się
/// z prób na emulatorze i z tego, co robią nawigacje motocyklowe.
abstract final class MotoTouch {
  static const double target = 52;
  static const double action = 48;
}

/// Czasy i krzywe animacji.
///
/// Trzy czasy wystarczają: [fast] na reakcję dotknięcia, [normal] na zmianę
/// treści, [slow] na wjazd całych paneli. Krzywa jest jedna, bo różne
/// krzywe w sąsiadujących animacjach czyta się jak zacinanie się aplikacji.
abstract final class MotoMotion {
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 380);
  static const Curve curve = Curves.easeOutCubic;

  /// Rysowanie policzonej trasy. Dłuższe od reszty świadomie: to jedyna
  /// animacja, która niesie treść — pokazuje, którędy trasa biegnie.
  static const Duration draw = Duration(milliseconds: 650);
}

/// Kolory, których nie ma w [ColorScheme], a które muszą różnić się
/// w jasnym i ciemnym motywie.
///
/// Wcześniej siedziały wprost w widgetach (`Colors.white`, `black38`,
/// `green.shade700`, `Color(0xFFD32F2F)`), więc ciemny motyw dostawał
/// białe obwódki na czarnej mapie i nikt tego nie widział aż do jazdy
/// nocą. Tu są raz, z wariantem na jasność, i wchodzą do motywu jako
/// [ThemeExtension] — czyta je każdy widget przez `Theme.of(context)`.
@immutable
class MotoTokens extends ThemeExtension<MotoTokens> {
  const MotoTokens({
    required this.routeLine,
    required this.routeCasing,
    required this.routeBehind,
    required this.hereDot,
    required this.hereHalo,
    required this.hazard,
    required this.hazardSurface,
    required this.startPin,
    required this.markerShadow,
    required this.speedLimitRing,
    required this.speedLimitFace,
    required this.speedLimitInk,
    required this.onMapSurface,
  });

  /// Linia policzonej trasy. Nie jest to `colorScheme.primary`: kafle
  /// `moto-basic` są ciepłe i jasne, a marka aplikacji jest brązowa —
  /// trasa w kolorze marki gubiła się na drogach głównych.
  final Color routeLine;

  /// Obwódka pod linią trasy. Na jasnej mapie jasna, na ciemnej ciemna:
  /// jej zadaniem jest odciąć trasę od tła, a nie dołożyć trzeci kolor.
  final Color routeCasing;

  /// Odcinek już przejechany (ekran jazdy). Przygaszony, ale widoczny —
  /// po zawróceniu trzeba wiedzieć, którędy się tu przyjechało.
  final Color routeBehind;

  final Color hereDot;
  final Color hereHalo;

  /// Ostrzeżenia: fotoradary, przejazdy, ostre zakręty.
  final Color hazard;

  /// Tło pinezki ostrzeżenia — na mapie musi być nieprzezroczyste.
  final Color hazardSurface;

  /// Punkt startu. Zielony jest umowny i celowo nie idzie z palety:
  /// „start” czyta się kolorem, zanim przeczyta się ikonę.
  final Color startPin;

  final Color markerShadow;

  /// Znak ograniczenia prędkości. Kolory są **normatywne** (znak drogowy
  /// B-33), więc nie zmieniają się razem z paletą ani z motywem —
  /// zmienia się tylko to, co jest wokół nich.
  final Color speedLimitRing;
  final Color speedLimitFace;
  final Color speedLimitInk;

  /// Tło nakładek leżących bezpośrednio na mapie (legenda, atrybucja).
  /// Lekko prześwitujące, żeby nie kroić mapy na kawałki.
  final Color onMapSurface;

  /// Awaryjne tokeny dla widgetów budowanych poza motywem aplikacji —
  /// pojedynczy widget w teście widgetowym nie ma po co stawiać całego
  /// motywu, a wyjątek w `build` byłby karą za napisanie testu.
  static const MotoTokens fallback = MotoTokens(
    routeLine: Color(0xFFB3411A),
    routeCasing: Color(0xFFFFFFFF),
    routeBehind: Color(0x66000000),
    hereDot: Color(0xFF1A73E8),
    hereHalo: Color(0xFFFFFFFF),
    hazard: Color(0xFFB25000),
    hazardSurface: Color(0xFFFFFFFF),
    startPin: Color(0xFF2E7D32),
    markerShadow: Color(0x61000000),
    speedLimitRing: Color(0xFFD32F2F),
    speedLimitFace: Color(0xFFFFFFFF),
    speedLimitInk: Color(0xFF1B1B1B),
    onMapSurface: Color(0xF2FFFFFF),
  );

  @override
  MotoTokens copyWith({
    Color? routeLine,
    Color? routeCasing,
    Color? routeBehind,
    Color? hereDot,
    Color? hereHalo,
    Color? hazard,
    Color? hazardSurface,
    Color? startPin,
    Color? markerShadow,
    Color? speedLimitRing,
    Color? speedLimitFace,
    Color? speedLimitInk,
    Color? onMapSurface,
  }) =>
      MotoTokens(
        routeLine: routeLine ?? this.routeLine,
        routeCasing: routeCasing ?? this.routeCasing,
        routeBehind: routeBehind ?? this.routeBehind,
        hereDot: hereDot ?? this.hereDot,
        hereHalo: hereHalo ?? this.hereHalo,
        hazard: hazard ?? this.hazard,
        hazardSurface: hazardSurface ?? this.hazardSurface,
        startPin: startPin ?? this.startPin,
        markerShadow: markerShadow ?? this.markerShadow,
        speedLimitRing: speedLimitRing ?? this.speedLimitRing,
        speedLimitFace: speedLimitFace ?? this.speedLimitFace,
        speedLimitInk: speedLimitInk ?? this.speedLimitInk,
        onMapSurface: onMapSurface ?? this.onMapSurface,
      );

  @override
  MotoTokens lerp(ThemeExtension<MotoTokens>? other, double t) {
    if (other is! MotoTokens) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return MotoTokens(
      routeLine: mix(routeLine, other.routeLine),
      routeCasing: mix(routeCasing, other.routeCasing),
      routeBehind: mix(routeBehind, other.routeBehind),
      hereDot: mix(hereDot, other.hereDot),
      hereHalo: mix(hereHalo, other.hereHalo),
      hazard: mix(hazard, other.hazard),
      hazardSurface: mix(hazardSurface, other.hazardSurface),
      startPin: mix(startPin, other.startPin),
      markerShadow: mix(markerShadow, other.markerShadow),
      speedLimitRing: mix(speedLimitRing, other.speedLimitRing),
      speedLimitFace: mix(speedLimitFace, other.speedLimitFace),
      speedLimitInk: mix(speedLimitInk, other.speedLimitInk),
      onMapSurface: mix(onMapSurface, other.onMapSurface),
    );
  }
}

/// Skrót do tokenów. Bez niego każdy widget powtarzałby
/// `Theme.of(context).extension<MotoTokens>()!` z wykrzyknikiem, który
/// kiedyś by wybuchł.
extension MotoTokensOf on BuildContext {
  MotoTokens get tokens =>
      Theme.of(this).extension<MotoTokens>() ?? MotoTokens.fallback;
}
