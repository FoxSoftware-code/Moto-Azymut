import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart';

/// Ustawienia routingu bez zasięgu.
///
/// Ekran ma jedno zadanie poza przełącznikiem: **powiedzieć wprost, czym
/// trasa z telefonu różni się od tej z instancji**. Silnik na telefonie nie
/// zna krętości dróg — to jest różnica dotykająca rdzenia tego, po co ta
/// aplikacja istnieje, i odkrycie jej po fakcie byłoby gorsze niż kilka
/// zdań tutaj. Ten sam ton, co ekran warstwy AI, który wymienia dosłownie,
/// co wychodzi z telefonu.
class OfflineRoutingPage extends StatelessWidget {
  const OfflineRoutingPage({
    super.key,
    required this.mode,
    required this.onModeChanged,
    required this.hasEngine,
    required this.regionsWithGraph,
    required this.hasCorridors,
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

  bool get _ready => hasEngine && regionsWithGraph.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Routing bez zasięgu')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          _Stan(ready: _ready, hasEngine: hasEngine, regions: regionsWithGraph),
          const Divider(height: 24),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('Czym liczyć trasy', style: theme.textTheme.titleSmall),
          ),
          RadioGroup<RoutingMode>(
            groupValue: mode,
            onChanged: (v) => v == null ? null : onModeChanged(v),
            child: const Column(children: [
          RadioListTile<RoutingMode>(
            value: RoutingMode.auto,
            title: Text('Instancja, a bez zasięgu telefon'),
            subtitle: Text(
              'Zalecane. Instancja zna krętość dróg, więc daje lepsze trasy; '
              'telefon wchodzi dopiero, gdy nie ma połączenia.',
            ),
          ),
          RadioListTile<RoutingMode>(
            value: RoutingMode.preferOffline,
            title: Text('Zawsze telefon, gdy ma dane'),
            subtitle: Text(
              'Dla jadących z wyłączonym transferem. Trasy będą inne niż '
              'te z instancji — patrz niżej.',
            ),
          ),
          RadioListTile<RoutingMode>(
            value: RoutingMode.onlineOnly,
            title: Text('Tylko instancja'),
            subtitle: Text(
              'Pełna jakość profili także w kiepskim zasięgu. Bez połączenia '
              'trasa się nie policzy i aplikacja powie to wprost.',
            ),
          ),
            ]),
          ),
          const Divider(height: 24),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Czym różni się trasa z telefonu',
              style: theme.textTheme.titleSmall,
            ),
          ),
          const _Fakt(
            icon: Icons.turn_sharp_right,
            text: 'Silnik na telefonie nie zna krętości dróg — nie ma czym '
                'premiować zakrętów. Zakręty biorą się z bazy krętych '
                'korytarzy, przez którą przewlekamy trasę.',
          ),
          _Fakt(
            icon: hasCorridors ? Icons.check_circle_outline : Icons.warning_amber,
            highlight: !hasCorridors,
            text: hasCorridors
                ? 'Baza korytarzy jest na telefonie — trasy offline będą kręte.'
                : 'Bazy korytarzy nie ma na telefonie. Bez niej trasy offline '
                    'są wyraźnie prostsze. Dobierz ją na ekranie regionów.',
          ),
          const _Fakt(
            icon: Icons.terrain,
            text: 'Profil „Zakręty w górach” bez zasięgu schodzi do „Maksimum '
                'zakrętów”: silnik nie zna nachyleń, a korytarze nie mają '
                'wysokości.',
          ),
          const _Fakt(
            icon: Icons.alt_route,
            text: '„Boczne drogi” działa zgrubniej: telefon ma jedno pokrętło '
                'na drogi główne i nie odróżnia wojewódzkiej od powiatowej.',
          ),
          const _Fakt(
            icon: Icons.trending_up,
            text: 'Przewyższeń trasa z telefonu nie podaje w ogóle — lepsze to '
                'niż zero udające płaską trasę.',
          ),
          const _Fakt(
            icon: Icons.loop,
            text: 'Pętle nadal układa generator w aplikacji, ze zwykłych tras. '
                'Wbudowany generator instancji bez zasięgu nie działa.',
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _Stan extends StatelessWidget {
  const _Stan({
    required this.ready,
    required this.hasEngine,
    required this.regions,
  });

  final bool ready;
  final bool hasEngine;
  final List<String> regions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // Dwie różne przyczyny „nie policzy”, dwa różne zdania: brak silnika to
    // sprawa wersji aplikacji, brak grafu to jedno pobranie.
    final (IconData icon, Color color, String text) = switch ((hasEngine, regions.isEmpty)) {
      (false, _) => (
          Icons.error_outline,
          scheme.error,
          'Ta wersja aplikacji nie ma silnika routingu na telefonie. '
              'Trasy liczy wyłącznie instancja.',
        ),
      (true, true) => (
          Icons.info_outline,
          scheme.secondary,
          'Żaden pobrany region nie ma pliku routingu. Pobierz go na ekranie '
              'regionów — sama mapa daje tło, nie trasy.',
        ),
      (true, false) => (
          Icons.check_circle_outline,
          scheme.primary,
          'Trasy policzą się bez zasięgu w regionach: ${regions.join(', ')}.',
        ),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _Fakt extends StatelessWidget {
  const _Fakt({required this.icon, required this.text, this.highlight = false});

  final IconData icon;
  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = highlight ? theme.colorScheme.error : theme.colorScheme.outline;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: highlight ? theme.colorScheme.error : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
