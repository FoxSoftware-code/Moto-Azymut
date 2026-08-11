import 'dart:async';

import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart' as core;

import 'planner_model.dart';
import 'planner_page.dart' show hazardIcon;

/// Arkusze planera: charakter trasy, zakazy, lista punktów, pętla.
///
/// Wszystkie wyglądają tak samo — nagłówek pytaniem, potem lista pozycji
/// wielkości palca w rękawicy. Wcześniej te same ustawienia siedziały
/// jednocześnie w jednym panelu nad mapą i zjadały pół ekranu; teraz mapa
/// zostaje odsłonięta, a ustawienie otwiera się na żądanie.

const _sheetRadius = BorderRadius.vertical(top: Radius.circular(20));

Future<T?> _open<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: _sheetRadius),
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: builder(context),
      ),
    ),
  );
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );
}

/// Charakter trasy: profil + dwa suwaki.
///
/// Profile jako lista z opisem zamiast rzędu chipów — „Serpentyny górskie”
/// i „Boczne drogi” różnią się na tyle, że nazwa sama nie wystarcza,
/// a przewijany rząd chipów ukrywał, ile ich w ogóle jest.
Future<void> showProfileSheet(BuildContext context, PlannerModel model) {
  return _open<void>(context, (context) {
    return AnimatedBuilder(
      animation: model,
      builder: (context, _) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetTitle('Jak kręta ma być trasa?'),
            for (final p in model.profiles)
              _ChoiceTile(
                selected: p.id == model.profile.id,
                title: p.label,
                subtitle: p.warning ?? p.comment,
                warn: p.warning != null,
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
            const _SheetTitle('Których dróg unikać?'),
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
            const _SheetTitle('Punkty trasy'),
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
      title: Text(waypoint.name ?? role),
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
Future<int?> showLoopSheet(
  BuildContext context, {
  required String startLabel,
  required String profileLabel,
  int initialKm = 100,
}) {
  return _open<int>(context, (context) {
    var km = initialKm.toDouble();
    return StatefulBuilder(
      builder: (context, setState) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SheetTitle('Pętla — wróć tam, skąd ruszyłeś'),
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
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(km.round()),
            icon: const Icon(Icons.loop),
            label: const Text('Ułóż pętlę'),
          ),
        ],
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
  final VoidCallback onTap;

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
    final label = const core.HazardText().label(hazard.kind);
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
              _SpeedLimit(kmh: hazard.maxspeedKmh!),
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

class _SpeedLimit extends StatelessWidget {
  const _SpeedLimit({required this.kmh});

  final int kmh;

  @override
  Widget build(BuildContext context) => Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFD32F2F), width: 4),
        ),
        child: Text(
          '$kmh',
          style: const TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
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
    shape: const RoundedRectangleBorder(borderRadius: _sheetRadius),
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
        _error = e.message;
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
