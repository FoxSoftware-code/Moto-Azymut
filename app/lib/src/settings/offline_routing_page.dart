import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart';

import '../ui/ui.dart';

/// Ustawienia routingu bez zasięgu.
///
/// Ekran ma jedno zadanie poza przełącznikiem: **powiedzieć wprost, czym
/// trasa z telefonu różni się od tej z instancji**. Silnik na telefonie nie
/// zna krętości dróg — to jest różnica dotykająca rdzenia tego, po co ta
/// aplikacja istnieje, i odkrycie jej po fakcie byłoby gorsze niż kilka
/// zdań tutaj. Ten sam ton, co ekran warstwy AI, który wymienia dosłownie,
/// co wychodzi z telefonu.
class OfflineRoutingPage extends StatefulWidget {
  const OfflineRoutingPage({
    super.key,
    required this.mode,
    required this.onModeChanged,
    required this.hasEngine,
    required this.regionsWithGraph,
    required this.hasCorridors,
    required this.hasElevation,
  });

  final RoutingMode mode;
  final ValueChanged<RoutingMode> onModeChanged;

  /// Czy biblioteka silnika w ogóle wstała na tym urządzeniu.
  final bool hasEngine;

  /// Nazwy regionów, które mają pobrany plik routingu.
  final List<String> regionsWithGraph;

  /// Czy baza krętych korytarzy jest na telefonie. Bez niej trasy offline
  /// są wyraźnie prostsze — to nie jest drobiazg, tylko główny nośnik
  /// krętości bez zasięgu.
  final bool hasCorridors;

  /// Czy raster wysokości jest na telefonie. Bez niego trasa offline nie
  /// podaje przewyższeń w ogóle — z nim podaje przybliżone.
  final bool hasElevation;

  @override
  State<OfflineRoutingPage> createState() => _OfflineRoutingPageState();
}

class _OfflineRoutingPageState extends State<OfflineRoutingPage> {
  bool get _ready => widget.hasEngine && widget.regionsWithGraph.isNotEmpty;

  ({StatusTone tone, String message}) get _stan {
    // Dwie różne przyczyny „nie policzy”, dwa różne zdania: brak silnika to
    // sprawa wersji aplikacji, brak grafu to jedno pobranie.
    return switch ((widget.hasEngine, widget.regionsWithGraph.isEmpty)) {
      (false, _) => (
          tone: StatusTone.error,
          message: 'Ta wersja aplikacji nie ma silnika routingu na telefonie. '
              'Trasy liczy wyłącznie instancja.',
        ),
      (true, true) => (
          tone: StatusTone.info,
          message: 'Żaden pobrany region nie ma pliku routingu. Pobierz go na '
              'ekranie regionów — sama mapa daje tło, nie trasy.',
        ),
      (true, false) => (
          tone: StatusTone.success,
          message: 'Trasy policzą się bez zasięgu w regionach: '
              '${widget.regionsWithGraph.join(', ')}.',
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final stan = _stan;
    return SettingsScaffold(
      title: 'Routing bez zasięgu',
      children: [
        StatusBanner(tone: stan.tone, message: stan.message),
        SectionCard(
          title: 'Czym liczyć trasy',
          child: RadioGroup<RoutingMode>(
            groupValue: widget.mode,
            onChanged: (v) => v == null ? null : widget.onModeChanged(v),
            child: Column(
              children: [
                _Tryb(
                  value: RoutingMode.auto,
                  selected: widget.mode,
                  title: 'Instancja, a bez zasięgu telefon',
                  subtitle: 'Zalecane. Instancja zna krętość dróg, więc daje '
                      'lepsze trasy; telefon wchodzi dopiero, gdy nie ma '
                      'połączenia.',
                ),
                _Tryb(
                  value: RoutingMode.preferOffline,
                  selected: widget.mode,
                  title: 'Zawsze telefon, gdy ma dane',
                  subtitle: 'Dla jadących z wyłączonym transferem. Trasy będą '
                      'inne niż te z instancji — patrz niżej.',
                  disabled: !_ready,
                ),
                _Tryb(
                  value: RoutingMode.onlineOnly,
                  selected: widget.mode,
                  title: 'Tylko instancja',
                  subtitle: 'Pełna jakość profili także w kiepskim zasięgu. Bez '
                      'połączenia trasa się nie policzy i aplikacja powie to '
                      'wprost.',
                ),
              ],
            ),
          ),
        ),
        SectionCard(
          title: 'Czym różni się trasa z telefonu',
          // Rozwijana ta sekcja nie jest i nie będzie: to jest **powód
          // istnienia tego ekranu**. Schowanie jej za dotknięciem znaczyłoby,
          // że różnice odkrywa się dopiero na trasie.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const InfoRow(
                icon: Icons.turn_sharp_right,
                text: 'Silnik na telefonie nie zna krętości dróg — nie ma '
                    'czym premiować zakrętów. Zakręty biorą się z bazy '
                    'krętych korytarzy, przez którą przewlekamy trasę.',
              ),
              InfoRow(
                icon: widget.hasCorridors
                    ? Icons.check_circle_outline
                    : Icons.warning_amber,
                highlight: !widget.hasCorridors,
                text: widget.hasCorridors
                    ? 'Baza korytarzy jest na telefonie — trasy offline '
                        'będą kręte.'
                    : 'Bazy korytarzy nie ma na telefonie. Bez niej trasy '
                        'offline są wyraźnie prostsze. Dobierz ją na '
                        'ekranie regionów.',
              ),
              const InfoRow(
                icon: Icons.terrain,
                text: 'Profil „Zakręty w górach” bez zasięgu schodzi do '
                    '„Maksimum zakrętów”: silnik nie umie premiować '
                    'podjazdów, a baza korytarzy nie zna wysokości. '
                    'Przewyższenia gotowej trasy to osobna sprawa — te '
                    'potrafimy policzyć.',
              ),
              const InfoRow(
                icon: Icons.alt_route,
                text: '„Boczne drogi” działa zgrubniej: telefon ma jedno '
                    'pokrętło na drogi główne i nie odróżnia wojewódzkiej '
                    'od powiatowej.',
              ),
              InfoRow(
                icon: Icons.trending_up,
                text: widget.hasElevation
                    ? 'Przewyższenia liczymy z rastra wysokości o oczku '
                        'około 280 m — zgrubniej niż instancja, która ma '
                        'pełne dane. Liczba jest przybliżona, ale nie '
                        'zmyślona.'
                    : 'Przewyższeń trasa z telefonu nie podaje w ogóle: '
                        'rastra wysokości nie ma na telefonie. Dobierz go '
                        'na ekranie regionów.',
              ),
              const InfoRow(
                icon: Icons.loop,
                text: 'Pętle nadal układa generator w aplikacji, ze '
                    'zwykłych tras. Wbudowany generator instancji bez '
                    'zasięgu nie działa.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tryb jako karta wyboru, a nie surowe radio.
///
/// Wybór jest tu decyzją o jakości tras na całą wyprawę, więc zajmuje tyle
/// miejsca, ile trzeba, żeby dało się go podjąć raz i świadomie.
class _Tryb extends StatelessWidget {
  const _Tryb({
    required this.value,
    required this.selected,
    required this.title,
    required this.subtitle,
    this.disabled = false,
  });

  final RoutingMode value;
  final RoutingMode selected;
  final String title;
  final String subtitle;

  /// Tryb, którego ten telefon i tak nie wykona (brak silnika albo grafu).
  /// Zostaje widoczny, bo tłumaczy, po co pobierać dane.
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = value == selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: MotoSpace.sm),
      child: AnimatedContainer(
        duration: MotoMotion.fast,
        curve: MotoMotion.curve,
        decoration: BoxDecoration(
          borderRadius: MotoRadius.md,
          color: active ? scheme.secondaryContainer : null,
          border: Border.all(
            color: active ? scheme.primary : scheme.outlineVariant,
            width: active ? 2 : 1,
          ),
        ),
        child: RadioListTile<RoutingMode>(
          value: value,
          enabled: !disabled,
          title: Text(title),
          subtitle: Text(subtitle),
          shape: const RoundedRectangleBorder(borderRadius: MotoRadius.md),
        ),
      ),
    );
  }
}
