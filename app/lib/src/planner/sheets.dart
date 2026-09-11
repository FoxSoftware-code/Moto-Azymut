import 'dart:async';

import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart' as core;

import 'planner_model.dart';
import '../text/pl_phrases.dart';
import '../text/routing_text.dart';
import '../ui/ui.dart';

/// Arkusze planera: charakter trasy, zakazy, lista punktów, pętla.
///
/// Wszystkie wyglądają tak samo — nagłówek pytaniem, potem lista pozycji
/// wielkości palca w rękawicy. Wcześniej te same ustawienia siedziały
/// jednocześnie w jednym panelu nad mapą i zjadały pół ekranu; teraz mapa
/// zostaje odsłonięta, a ustawienie otwiera się na żądanie.

/// Kształt i uchwyt arkusza idą z motywu ([motoTheme]) — wcześniej każdy
/// arkusz nosił własny promień.
Future<T?> _open<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            MotoSpace.md, 0, MotoSpace.md, MotoSpace.md),
        child: builder(context),
      ),
    ),
  );
}

/// Charakter trasy: profil + dwa suwaki.
///
/// Profile jako lista z opisem zamiast rzędu chipów — „Serpentyny górskie”
/// i „Boczne drogi” różnią się na tyle, że nazwa sama nie wystarcza,
/// a przewijany rząd chipów ukrywał, ile ich w ogóle jest.
Future<void> showProfileSheet(
  BuildContext context,
  PlannerModel model, {
  VoidCallback? onFuelRange,
  VoidCallback? onOpenAi,
}) {
  return _open<void>(context, (context) {
    return AnimatedBuilder(
      animation: model,
      builder: (context, _) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitle('Jak kręta ma być trasa?'),
            for (final p in model.profiles)
              _ChoiceTile(
                selected: p.id == model.profile.id,
                title: p.label,
                subtitle: profileWarning(p) ?? p.comment,
                warn: p.needsWarning,
                onTap: () => model.selectProfile(p.id),
              ),
            const SizedBox(height: 8),
            _TuningSlider(
              label: 'Agresywność krętości',
              hint: 'niżej — prościej, wyżej — więcej zakrętów',
              value: model.tuning.curviness,
              onChanged: (v) => model.setTuning(core.ProfileTuning(
                curviness: v,
                detourTolerance: model.tuning.detourTolerance,
              )),
            ),
            _TuningSlider(
              label: 'Akceptowane nadłożenie',
              hint: 'ile kilometrów wolno dołożyć dla lepszej drogi',
              value: model.tuning.detourTolerance,
              onChanged: (v) => model.setTuning(core.ProfileTuning(
                curviness: model.tuning.curviness,
                detourTolerance: v,
              )),
            ),
            if (onFuelRange != null || onOpenAi != null) ...[
              const Divider(height: MotoSpace.lg),
              if (onFuelRange != null)
                ListTile(
                  leading: const Icon(Icons.local_gas_station_outlined),
                  title: const Text('Zasięg baku'),
                  subtitle: const Text('Ostrzeżenia o stacjach wzdłuż trasy'),
                  onTap: () {
                    Navigator.of(context).pop();
                    onFuelRange();
                  },
                ),
              if (onOpenAi != null)
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('Planowanie zdaniem'),
                  subtitle: const Text('Adres modelu i włącznik warstwy AI'),
                  onTap: () {
                    Navigator.of(context).pop();
                    onOpenAi();
                  },
                ),
            ],
          ],
        ),
      ),
    );
  });
}

/// Zakazy. Checkboxy, bo się nie wykluczają.
Future<void> showAvoidSheet(BuildContext context, PlannerModel model) {
  return _open<void>(context, (context) {
    return AnimatedBuilder(
      animation: model,
      builder: (context, _) {
        final a = model.avoid;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitle('Których dróg unikać?'),
            _AvoidTile(
              icon: Icons.directions_car,
              label: 'Autostrady i ekspresówki',
              value: a.motorways,
              onChanged: (v) => model.setAvoid(a.copyWith(motorways: v)),
            ),
            _AvoidTile(
              icon: Icons.timeline,
              label: 'Drogi główne',
              value: a.mainRoads,
              onChanged: (v) => model.setAvoid(a.copyWith(mainRoads: v)),
            ),
            _AvoidTile(
              icon: Icons.grain,
              label: 'Nawierzchnie nieutwardzone',
              value: a.unpaved,
              onChanged: (v) => model.setAvoid(a.copyWith(unpaved: v)),
            ),
            _AvoidTile(
              icon: Icons.directions_boat,
              label: 'Promy',
              value: a.ferries,
              onChanged: (v) => model.setAvoid(a.copyWith(ferries: v)),
            ),
            const SizedBox(height: 8),
            // Zakazy są twarde: silnik woli objazd niż złamanie reguły.
            // Warto to powiedzieć, zanim ktoś się zdziwi 40 km nadłożenia.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                'Zakaz jest bezwzględny — silnik nadłoży drogi, zamiast '
                'poprowadzić trasę zakazanym odcinkiem.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        );
      },
    );
  });
}

/// Lista punktów z przeciąganiem. Model umiał zmieniać kolejność od
/// początku — brakowało tylko ekranu, z którego dałoby się to zrobić.
/// Bez niego jedyną poprawką błędnie postawionego punktu było skasowanie
/// wszystkiego i klikanie od nowa.
Future<void> showWaypointSheet(BuildContext context, PlannerModel model) {
  return _open<void>(context, (context) {
    return AnimatedBuilder(
      animation: model,
      builder: (context, _) {
        final waypoints = model.waypoints;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitle('Punkty trasy'),
            if (waypoints.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 0, 8, 16),
                child: Text('Dotknij mapy, by dodać pierwszy punkt.'),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.5,
                ),
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  itemCount: waypoints.length,
                  onReorder: model.reorder,
                  itemBuilder: (context, i) {
                    final w = waypoints[i];
                    return _WaypointTile(
                      key: ValueKey('${w.position.lat},${w.position.lon},$i'),
                      index: i,
                      waypoint: w,
                      onRemove: () => model.removeWaypoint(i),
                    );
                  },
                ),
              ),
            if (waypoints.length >= 2)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    model.reverseWaypoints();
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.swap_vert),
                  label: const Text('Odwróć trasę'),
                ),
              ),
            if (waypoints.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    model.clear();
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.clear_all),
                  label: const Text('Wyczyść wszystkie'),
                ),
              ),
          ],
        );
      },
    );
  });
}

class _WaypointTile extends StatelessWidget {
  const _WaypointTile({
    super.key,
    required this.index,
    required this.waypoint,
    required this.onRemove,
  });

  final int index;
  final core.Waypoint waypoint;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (color, icon, role) = switch (waypoint.kind) {
      core.WaypointKind.start => (Colors.green.shade700, Icons.trip_origin, 'Start'),
      core.WaypointKind.finish => (scheme.primary, Icons.flag, 'Meta'),
      core.WaypointKind.via => (scheme.secondary, null, 'Punkt $index'),
    };
    final p = waypoint.position;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color,
        foregroundColor: scheme.onPrimary,
        child: icon != null ? Icon(icon, size: 20) : Text('$index'),
      ),
      title: Text(core.waypointDisplayLabel(waypoint, index)),
      subtitle: Text(
        '${p.lat.toStringAsFixed(4)}, ${p.lon.toStringAsFixed(4)}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: onRemove,
            icon: const Icon(Icons.close),
            tooltip: 'Usuń punkt',
          ),
          ReorderableDragStartListener(
            index: index,
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: Icon(Icons.drag_handle),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pętla: jedna liczba i jeden przycisk.
///
/// Zwraca długość w kilometrach albo `null`, gdy użytkownik się rozmyślił.
/// [startLabel] mówi wprost, skąd ruszamy — pętla „gdzieś stąd” bez tej
/// informacji potrafi wystartować z ostatnio oglądanego kawałka mapy.
/// Wybór użytkownika z arkusza pętli: dystans lub czas i to, czym obsadzić okrąg.
typedef LoopRequest = ({
  int? km,
  int? hours,
  bool byTime,
  core.LoopAnchors anchors,
});

Future<LoopRequest?> showLoopSheet(
  BuildContext context, {
  required String startLabel,
  required String profileLabel,
  int initialKm = 100,
  core.LoopAnchors initialAnchors = core.LoopAnchors.corridors,
  bool corridorsAvailable = true,
  bool placesAvailable = true,
}) {
  return _open<LoopRequest>(context, (context) {
    var km = initialKm.toDouble();
    var hours = 3.0;
    var byTime = false;
    var anchors = initialAnchors;
    return StatefulBuilder(
      builder: (context, setState) => SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetTitle('Pętla — wróć tam, skąd ruszyłeś'),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Dystans')),
              ButtonSegment(value: true, label: Text('Czas jazdy')),
            ],
            selected: {byTime},
            onSelectionChanged: (s) => setState(() => byTime = s.first),
          ),
          const SizedBox(height: MotoSpace.sm),
          if (!byTime) ...[
            Center(
              child: Text(
                '${km.round()} km',
                style: Theme.of(context).textTheme.displaySmall,
              ),
            ),
            Slider(
              value: km,
              min: 30,
              max: 600,
              divisions: 57,
              label: '${km.round()} km',
              onChanged: (v) => setState(() => km = v),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('30 km', style: Theme.of(context).textTheme.labelSmall),
                  Text('600 km', style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
            ),
            const SizedBox(height: MotoSpace.sm),
            Wrap(
              spacing: MotoSpace.sm,
              children: [
                for (final preset in [50, 100, 150, 200])
                  ChoiceChip(
                    label: Text('$preset km'),
                    selected: km.round() == preset,
                    onSelected: (_) => setState(() => km = preset.toDouble()),
                  ),
              ],
            ),
          ] else ...[
            Center(
              child: Text(
                '${hours.toStringAsFixed(1)} h',
                style: Theme.of(context).textTheme.displaySmall,
              ),
            ),
            Slider(
              value: hours,
              min: 0.5,
              max: 10,
              divisions: 19,
              label: '${hours.toStringAsFixed(1)} h',
              onChanged: (v) => setState(() => hours = v),
            ),
            Wrap(
              spacing: MotoSpace.sm,
              children: [
                for (final preset in [2.0, 3.0, 4.0, 6.0])
                  ChoiceChip(
                    label: Text('${preset.toStringAsFixed(0)} h'),
                    selected: (hours - preset).abs() < 0.1,
                    onSelected: (_) => setState(() => hours = preset),
                  ),
              ],
            ),
          ],
          ListTile(
            dense: true,
            leading: const Icon(Icons.my_location),
            title: const Text('Start'),
            trailing: Text(startLabel),
          ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.route),
            title: const Text('Charakter trasy'),
            trailing: Text(profileLabel),
          ),
          const SizedBox(height: 8),
          // Przez co prowadzić pętlę. To nie jest strojenie tego samego
          // wyniku — te same 100 km z tego samego miejsca dają trzy różne
          // wycieczki, a która jest „lepsza”, zależy od dnia.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Prowadź przez',
                  style: Theme.of(context).textTheme.titleSmall),
            ),
          ),
          const SizedBox(height: 4),
          for (final opcja in [
            (
              core.LoopAnchors.corridors,
              'Kręte drogi',
              corridorsAvailable
                  ? 'Punkty lądują na krętych odcinkach z mapy krętości.'
                  : 'Ta instancja nie ma bazy krętości.',
              corridorsAvailable,
            ),
            (
              core.LoopAnchors.places,
              'Miejscowości',
              placesAvailable
                  ? 'Przez miasteczka i wsie — będzie gdzie stanąć i zjeść.'
                  : 'Ta instancja nie wystawia indeksu miejscowości.',
              placesAvailable,
            ),
            (
              core.LoopAnchors.circle,
              'Sam okrąg',
              'Bez dociągania do czegokolwiek. Tylko dystans i powrót '
                  'w to samo miejsce.',
              true,
            ),
          ])
            Opacity(
              opacity: opcja.$4 ? 1 : 0.4,
              child: _ChoiceTile(
                selected: anchors == opcja.$1,
                title: opcja.$2,
                subtitle: opcja.$3,
                onTap: opcja.$4 ? () => setState(() => anchors = opcja.$1) : null,
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop((
              km: byTime ? null : km.round(),
              hours: byTime ? hours : null,
              byTime: byTime,
              anchors: anchors,
            )),
            icon: const Icon(Icons.loop),
            label: const Text('Ułóż pętlę'),
          ),
        ],
      ),
      ),
    );
  });
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.warn = false,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final bool warn;

  /// `null` wyłącza kafelek — tryb, którego ta instancja nie obsługuje,
  /// ma być widoczny i wyszarzony, a nie zniknąć. Inaczej nie widać, że
  /// aplikacja umie więcej, niż ten serwer daje.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      elevation: 0,
      color: selected ? scheme.secondaryContainer : scheme.surfaceContainerHighest,
      child: ListTile(
        onTap: onTap,
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: selected ? scheme.primary : scheme.onSurfaceVariant,
        ),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        subtitle: subtitle.isEmpty
            ? null
            : Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: warn ? scheme.error : null,
                    ),
              ),
      ),
    );
  }
}

class _AvoidTile extends StatelessWidget {
  const _AvoidTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      elevation: 0,
      color: value ? scheme.secondaryContainer : scheme.surfaceContainerHighest,
      child: CheckboxListTile(
        value: value,
        onChanged: (v) => onChanged(v ?? false),
        controlAffinity: ListTileControlAffinity.leading,
        secondary: Icon(icon),
        title: Text(label),
      ),
    );
  }
}

/// Suwak strojenia z odczytem.
///
/// Sama gałka w połowie toru nie mówi nic — ani co znaczy skrajne
/// położenie, ani gdzie się jest teraz. Skala 0–10 zamiast ułamka, bo
/// „0.62” to liczba dla programisty, nie dla kierowcy.
class _TuningSlider extends StatelessWidget {
  const _TuningSlider({
    required this.label,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String hint;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: text.titleSmall)),
              Text('${(value * 10).round()}', style: text.titleMedium),
            ],
          ),
          Text(hint, style: text.bodySmall),
          Slider(
            value: value,
            divisions: 10,
            label: '${(value * 10).round()}',
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}


/// Lista ostrzeżeń wzdłuż policzonej trasy.
Future<void> showRouteHazardsSheet(
  BuildContext context, {
  required List<core.HazardOnRoute> hazards,
  required void Function(core.Hazard hazard) onShowOnMap,
  required void Function(core.Hazard hazard) onHide,
}) {
  final phrases = const PlHazardPhrases();
  return _open<void>(context, (context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('Ostrzeżenia na trasie'),
        for (final hit in hazards) ...[
          ListTile(
            leading: Icon(hazardIcon(hit.hazard.kind),
                color: Theme.of(context).colorScheme.error),
            title: Text(phrases.label(hit.hazard.kind)),
            subtitle: Text(
              '${(hit.atM / 1000).toStringAsFixed(1)} km od startu'
              '${hit.hazard.name == null ? '' : ' · ${hit.hazard.name}'}',
            ),
            trailing: PopupMenuButton<String>(
              onSelected: (v) {
                Navigator.of(context).pop();
                if (v == 'map') {
                  onShowOnMap(hit.hazard);
                } else {
                  onHide(hit.hazard);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'map',
                  child: Text('Pokaż na mapie'),
                ),
                const PopupMenuItem(
                  value: 'hide',
                  child: Text('Ukryj na tej trasie'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  });
}

/// Szczegóły ostrzeżenia po dotknięciu znacznika.
///
/// Sam kształt ikony mówi „coś tu jest”, ale nie mówi co dokładnie ani skąd
/// to wiemy. Atrybucja siedzi tutaj, bo licencje wymagają jej przy danych,
/// a nie tylko przy mapie.
Future<void> showHazardSheet(
  BuildContext context,
  core.Hazard hazard, {
  String? attribution,
  VoidCallback? onAddWaypoint,
}) {
  return _open<void>(context, (context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final label = const PlHazardPhrases().label(hazard.kind);
    final position = hazard.position;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundColor: scheme.tertiaryContainer,
              foregroundColor: scheme.onTertiaryContainer,
              child: Icon(hazardIcon(hazard.kind)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: text.titleLarge),
                  if (hazard.name != null)
                    Text(hazard.name!, style: text.bodyMedium),
                ],
              ),
            ),
            if (hazard.maxspeedKmh != null)
              SpeedLimitSign(kmh: hazard.maxspeedKmh!, size: 46),
          ],
        ),
        const SizedBox(height: 12),
        if (hazard.isSection && hazard.lengthM != null)
          _DetailRow(
            icon: Icons.straighten,
            label: 'Długość odcinka',
            value: '${(hazard.lengthM! / 1000).toStringAsFixed(1)} km',
          ),
        _DetailRow(
          icon: Icons.my_location,
          label: 'Współrzędne',
          value: '${position.lat.toStringAsFixed(5)}, '
              '${position.lon.toStringAsFixed(5)}',
        ),
        _DetailRow(
          icon: Icons.verified_outlined,
          label: 'Źródło',
          value: switch (hazard.source) {
            'gitd' => 'Rejestr GITD (CANARD), CC0',
            'osm' => 'OpenStreetMap, ODbL',
            _ => hazard.source ?? 'nieznane',
          },
        ),
        if (onAddWaypoint != null) ...[
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () {
              Navigator.of(context).pop();
              onAddWaypoint();
            },
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Dodaj jako punkt trasy'),
          ),
        ],
        if (attribution != null) ...[
          const SizedBox(height: 8),
          Text(attribution, style: text.labelSmall),
        ],
      ],
    );
  });
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 12),
            Expanded(child: Text(label)),
            Text(value, style: Theme.of(context).textTheme.titleSmall),
          ],
        ),
      );
}

/// Wyszukiwarka celu.
///
/// Osobny ekran zamiast pola wciśniętego w kartę: klawiatura zjada pół
/// ekranu, a wyniki muszą się mieścić w rękawicy. Zwraca wybrane miejsce
/// albo `null`, gdy użytkownik się rozmyślił.
Future<core.Place?> showSearchSheet(
  BuildContext context, {
  required core.Geocoder geocoder,
  core.LatLng? near,
}) {
  return showModalBottomSheet<core.Place>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _SearchBody(geocoder: geocoder, near: near),
  );
}

class _SearchBody extends StatefulWidget {
  const _SearchBody({required this.geocoder, this.near});

  final core.Geocoder geocoder;
  final core.LatLng? near;

  @override
  State<_SearchBody> createState() => _SearchBodyState();
}

class _SearchBodyState extends State<_SearchBody> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  List<core.Place> _results = const [];
  bool _busy = false;
  String? _error;

  /// Numer zapytania. Odpowiedź na nieaktualne wpisanie jest odrzucana —
  /// bez tego wolniejsze „Kiel” potrafi wrócić po szybszym „Kielce”.
  int _generation = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Nie strzelamy do instancji po każdej literze: 350 ms ciszy wystarcza,
  /// żeby dopisać końcówkę słowa, a oszczędza kilkanaście zapytań.
  void _onChanged(String value) {
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() {
        _results = const [];
        _error = null;
        _busy = false;
      });
      return;
    }
    setState(() => _busy = true);
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(value));
  }

  Future<void> _run(String query) async {
    final generation = ++_generation;
    try {
      final places =
          await widget.geocoder.search(query, near: widget.near, limit: 10);
      if (!mounted || generation != _generation) return;
      setState(() {
        _results = places;
        _busy = false;
        _error = places.isEmpty ? 'Nic nie znaleziono.' : null;
      });
    } on core.RoutingException catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _busy = false;
        _error = routingMessage(e.reason);
      });
    } on Object catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _busy = false;
        _error = 'Nie udało się połączyć z instancją.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 12,
        right: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: _onChanged,
            onSubmitted: (v) {
              _debounce?.cancel();
              _run(v);
            },
            decoration: InputDecoration(
              hintText: 'Miejscowość, ulica, obiekt…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _busy
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      onPressed: () {
                        _controller.clear();
                        _onChanged('');
                      },
                      icon: const Icon(Icons.close),
                      tooltip: 'Wyczyść',
                    ),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!),
            ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _results.length,
              itemBuilder: (context, i) {
                final place = _results[i];
                return ListTile(
                  leading: Icon(_placeIcon(place.kind)),
                  title: Text(place.label),
                  subtitle: place.detail == null ? null : Text(place.detail!),
                  onTap: () => Navigator.of(context).pop(place),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  IconData _placeIcon(String? kind) => switch (kind) {
        'city' || 'town' || 'village' || 'hamlet' => Icons.location_city,
        'fuel' => Icons.local_gas_station,
        'peak' => Icons.terrain,
        'viewpoint' => Icons.photo_camera_outlined,
        'castle' || 'ruins' => Icons.castle,
        'restaurant' || 'cafe' => Icons.restaurant,
        'hotel' || 'guest_house' || 'hostel' => Icons.hotel,
        _ => Icons.place_outlined,
      };
}

/// Co użytkownik postanowił zrobić z punktem trasy.
enum WaypointAction { move, remove }

/// Szczegóły jednego punktu trasy: gdzie leży i co da się z nim zrobić.
///
/// Wcześniej dotknięcie pinezki kasowało punkt od razu. W rękawicy trafienie
/// w pinezkę bywa przypadkowe, a i zamiar bywa inny — częściej „to miało być
/// dwie ulice dalej" niż „precz z tym punktem". Arkusz najpierw mówi, w co
/// się trafiło, i dopiero potem pyta o decyzję.
Future<WaypointAction?> showWaypointDetailSheet(
  BuildContext context,
  PlannerModel model,
  int index,
) {
  return _open<WaypointAction>(context, (context) {
    final waypoints = model.waypoints;
    // Arkusz mógł otworzyć się na punkcie, który w międzyczasie zniknął
    // (link z trasą, „Wyczyść wszystkie"). Pusty widok zamiast wyjątku.
    if (index < 0 || index >= waypoints.length) return const SizedBox.shrink();

    final w = waypoints[index];
    final scheme = Theme.of(context).colorScheme;
    final (color, icon, role) = switch (w.kind) {
      core.WaypointKind.start =>
        (Colors.green.shade700, Icons.trip_origin, 'Start'),
      core.WaypointKind.finish => (scheme.primary, Icons.flag, 'Meta'),
      core.WaypointKind.via => (scheme.secondary, null, 'Punkt ${index + 1}'),
    };
    final p = w.position;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundColor: color,
              foregroundColor: scheme.onPrimary,
              child: icon != null
                  ? Icon(icon, size: 20)
                  : Text('${index + 1}'),
            ),
            const SizedBox(width: MotoSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(w.name ?? role,
                      style: Theme.of(context).textTheme.titleLarge),
                  if (w.name != null)
                    Text(role, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: MotoSpace.sm),
        _WaypointWhere(model: model, position: p),
        InfoRow(
          icon: Icons.my_location,
          text: '${p.lat.toStringAsFixed(5)}, ${p.lon.toStringAsFixed(5)}',
        ),
        const SizedBox(height: MotoSpace.md),
        Row(
          children: [
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () =>
                    Navigator.of(context).pop(WaypointAction.move),
                icon: const Icon(Icons.open_with),
                label: const Text('Przesuń'),
              ),
            ),
            const SizedBox(width: MotoSpace.sm),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () =>
                    Navigator.of(context).pop(WaypointAction.remove),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Usuń'),
                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              ),
            ),
          ],
        ),
      ],
    );
  });
}

/// Nazwa okolicy punktu — „gdzie to właściwie jest".
///
/// Współrzędne mówią wszystko i nic: 50.86, 20.63 nikomu nie powie, że to
/// pod Kielcami. Pytamy o to lokalny indeks miejscowości (`/geocode/near`),
/// bo instancja i tak go ma pod pętlę przez miejscowości. Gdy go nie ma
/// albo milczy, zostają same współrzędne w wierszu obok — brak nazwy nie
/// jest błędem i nie ma o czym krzyczeć.
class _WaypointWhere extends StatefulWidget {
  const _WaypointWhere({required this.model, required this.position});

  final PlannerModel model;
  final core.LatLng position;

  @override
  State<_WaypointWhere> createState() => _WaypointWhereState();
}

class _WaypointWhereState extends State<_WaypointWhere> {
  String? _where;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_lookup());
  }

  Future<void> _lookup() async {
    final places = widget.model.places;
    if (places == null) return;
    setState(() => _busy = true);
    String? found;
    try {
      final near = await places.near(widget.position, 15000,
          limit: 1, maxRank: 4);
      if (near.isNotEmpty) {
        final place = near.first;
        final detail = place.place.detail;
        final distance =
            core.haversine(widget.position, place.position).round();
        found = distance < 500
            ? place.name
            : 'okolice: ${place.name} (${(distance / 1000).toStringAsFixed(1)} km)';
        if (detail != null && detail.isNotEmpty) found = '$found, $detail';
      }
    } catch (_) {
      // Brak nazwy jest gorszy od nazwy, ale lepszy od wywalonego arkusza.
      found = null;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _where = found;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const InfoRow(icon: Icons.place_outlined, text: 'Sprawdzam…');
    }
    final where = _where;
    if (where == null) return const SizedBox.shrink();
    return InfoRow(icon: Icons.place_outlined, text: where, highlight: true);
  }
}
