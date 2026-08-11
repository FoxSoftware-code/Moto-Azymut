import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as fm;
import 'package:moto_core/moto_core.dart' as core;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../map/map_style.dart';
import '../planner/planner_page.dart' show hazardIcon;
import 'navigation_controller.dart';
import 'position_source.dart';

const _text = core.ManeuverText();

/// Pochylenie kamery w izometrii. 48° to kompromis: niżej robi się gra
/// wyścigowa bez czytelnych nazw ulic, wyżej przestaje być widać, co dalej.
///
/// Znak jest **ujemny** w macierzy. Oś Y Fluttera rośnie w dół, więc dodatni
/// obrót wokół X przybliża górną krawędź do oka i mapa „opada” w stronę
/// kierowcy. Chcemy odwrotnie: dół kadru pod kołami, góra uciekająca ku
/// horyzontowi — czyli droga pnąca się w górę ekranu.
const _pitch = 48 * math.pi / 180;

/// Siła perspektywy (punkt zbiegu). Wyżej = mocniejszy efekt głębi
/// i mocniej rozjeżdżające się dotknięcia.
const _perspective = 0.0011;

/// Ile trzeba dorysować ponad ekran, żeby pochylona mapa nie kończyła się
/// pustym pasem u góry ani jasnymi trójkątami w dolnych rogach: perspektywa
/// zwęża plan daleki, a obrót wokół X podnosi krawędź bliską.
const _overscan = 3.0;

/// To samo w poziomie. Rogi po pochyleniu uciekają do środka, więc sama
/// wysokość nie wystarcza.
const _overscanX = 1.8;

/// O ile w dół zjeżdża kierowca w izometrii, w ułamku wysokości mapy.
///
/// Więcej niż tyle odsłania tło nad planem dalekim, a zapasu rysowania nie
/// da się dowolnie zwiększać: przy ~4× `flutter_map` dostaje kadr tak duży,
/// że nie renderuje już nic.
const _driverOffset = 0.06;

/// Glif manewru. Przez przylbice ksztalt czyta sie ulamek sekundy, zdanie
/// nie. Tekst zostaje pod spodem, bo sam ksztalt nie odroznia „trzymaj sie
/// prawej" od „lekko w prawo".
IconData _maneuverIcon(int sign) => switch (sign) {
      core.ManeuverText.signSharpLeft => Icons.turn_sharp_left,
      core.ManeuverText.signLeft => Icons.turn_left,
      core.ManeuverText.signSlightLeft => Icons.turn_slight_left,
      core.ManeuverText.signContinue => Icons.straight,
      core.ManeuverText.signSlightRight => Icons.turn_slight_right,
      core.ManeuverText.signRight => Icons.turn_right,
      core.ManeuverText.signSharpRight => Icons.turn_sharp_right,
      core.ManeuverText.signFinish => Icons.flag,
      core.ManeuverText.signVia => Icons.place,
      // Jezdzimy prawostronnie, wiec rondo objezdza sie w prawo.
      core.ManeuverText.signRoundabout => Icons.roundabout_right,
      core.ManeuverText.signKeepLeft => Icons.fork_left,
      core.ManeuverText.signKeepRight => Icons.fork_right,
      core.ManeuverText.signUturn => Icons.u_turn_left,
      _ => Icons.navigation,
    };

/// Tryb kamery nad kierowcą.
///
/// Trzy, bo trzy różne pytania: „co za zakrętem” (izometria), „gdzie
/// dokładnie skręcić” (blisko, płasko, obrócone w kierunku jazdy) i „gdzie
/// jestem w ogóle” (z góry, północ na górze — mapa czytana jak papierowa).
enum NavViewMode {
  /// Izometria: mapa pochylona, kierowca w dolnej części ekranu, obrót
  /// zgodny z kursem. Widać kawałek drogi przed sobą, nie za sobą.
  isometric3d,

  /// Blisko i płasko, obracane kursem — do plątaniny w mieście.
  follow2d,

  /// Z góry, bez obracania. Północ zostaje na górze.
  northUp,
}

extension on NavViewMode {
  /// Podpis na przycisku. Trzy znaki, bo w ruchu czyta się kształt, nie zdanie.
  String get badge => switch (this) {
        NavViewMode.isometric3d => '3D',
        NavViewMode.follow2d => '2D',
        NavViewMode.northUp => 'N',
      };

  String get description => switch (this) {
        NavViewMode.isometric3d => 'Widok izometryczny',
        NavViewMode.follow2d => 'Widok śledzący z bliska',
        NavViewMode.northUp => 'Widok z góry, północ na górze',
      };

  /// Przybliżenie dobrane do zadania: izometria pokazuje dalej niż płaski
  /// widok miejski, a mapa z góry ma dać kontekst, nie szczegół.
  double get zoom => switch (this) {
        NavViewMode.isometric3d => 16.5,
        NavViewMode.follow2d => 17.0,
        NavViewMode.northUp => 14.0,
      };

  /// Czy mapa obraca się kursem jazdy.
  bool get headingUp => this != NavViewMode.northUp;

  NavViewMode get next => switch (this) {
        NavViewMode.isometric3d => NavViewMode.follow2d,
        NavViewMode.follow2d => NavViewMode.northUp,
        NavViewMode.northUp => NavViewMode.isometric3d,
      };
}

/// Ekran jazdy. Duze cyfry, wysoki kontrast, minimum tresci —
/// czyta sie to przez przylbice, w rekawicach, przy 90 km/h.
class NavigationPage extends StatefulWidget {
  const NavigationPage({
    super.key,
    required this.controller,
    this.mapStyle,
    this.attribution,
    this.initialViewMode = NavViewMode.isometric3d,
  });

  final NavigationController controller;

  /// Ta sama warstwa kafli, co w planerze. Bez niej ekran jazdy pokazywal
  /// samą kreskę trasy na szarym tle — trasa bez drogi wokol niej nie mowi
  /// nic o tym, gdzie sie jest.
  final MapStyle? mapStyle;

  /// Wymog ODbL: atrybucja ma byc widoczna wszedzie, gdzie widac mape,
  /// a nie tylko na ekranie planowania.
  final String? attribution;

  /// Tryb kamery na starcie. Wstrzykiwany, żeby testy nie musiały klikać
  /// przez cykl przycisku.
  final NavViewMode initialViewMode;

  @override
  State<NavigationPage> createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  final MapController _map = MapController();

  /// Czy mapa jedzie za kierowca. Kazde przesuniecie palcem to wylacza —
  /// inaczej mapa odskakiwalaby przy nastepnej pozycji i nie dalo by sie
  /// zerknac, co czeka za zakretem.
  bool _following = true;

  /// `MapController.camera` rzuca, dopoki mapa sie nie zbuduje, a pierwsza
  /// pozycja potrafi przyjsc przed pierwsza klatka.
  bool _mapReady = false;

  late NavViewMode _mode = widget.initialViewMode;

  /// Skumulowany dystans wzdłuż trasy — z tego bierze się miejsce podziału
  /// na „przejechane” i „przed nami”. Liczone raz na trasę, nie na klatkę.
  core.Route? _measured;
  List<double> _cumulative = const [];

  NavigationController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.addListener(_onChanged);
    WakelockPlus.enable();
    unawaitedStart();
  }

  void unawaitedStart() {
    controller.start();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
    if (!_following || !_mapReady) return;
    final snapped = controller.state?.snapped;
    if (snapped == null) return;
    _follow(snapped);
  }

  /// Ustawia kamerę nad kierowcą zgodnie z trybem.
  ///
  /// Mapa heading-up: „w lewo" na ekranie ma byc „w lewo" na drodze. Bez
  /// kursu z odbiornika zostaje ostatni obrot, zamiast szarpania do zera.
  /// W widoku z góry obrót jest zerowany — na tym polega „bez obracania”.
  void _follow(core.LatLng snapped, {double? zoom}) {
    final heading = controller.lastPosition?.headingDeg;
    final rotation = !_mode.headingUp
        ? 0.0
        : (heading == null ? _map.camera.rotation : -heading);
    _map.moveAndRotate(
      fm.LatLng(snapped.lat, snapped.lon),
      zoom ?? _map.camera.zoom,
      rotation,
    );
  }

  /// Przełączenie trybu wraca do śledzenia — wybór widoku to gest
  /// „pokaż mi mnie”, a nie „zostaw mapę tam, gdzie ją przesunąłem”.
  void _cycleMode() {
    setState(() {
      _mode = _mode.next;
      _following = true;
    });
    final snapped = controller.state?.snapped;
    if (_mapReady && snapped != null) _follow(snapped, zoom: _mode.zoom);
  }

  /// Trasa podzielona na przejechaną i tę przed nami. Kierowca ma widzieć
  /// od razu, którą stroną skrzyżowania już był — sama jednolita kreska
  /// tego nie mówi, zwłaszcza na pętli.
  (List<fm.LatLng>, List<fm.LatLng>) _split(core.Route route, double traveledM) {
    if (_measured != route) {
      final cumulative = <double>[0];
      for (var i = 1; i < route.points.length; i++) {
        cumulative.add(
            cumulative[i - 1] + core.haversine(route.points[i - 1], route.points[i]));
      }
      _measured = route;
      _cumulative = cumulative;
    }
    var cut = 0;
    while (cut < _cumulative.length - 1 && _cumulative[cut] < traveledM) {
      cut++;
    }
    final all = [for (final p in route.points) fm.LatLng(p.lat, p.lon)];
    return (all.sublist(0, cut + 1), all.sublist(cut));
  }

  void _onMapEvent(MapEvent event) {
    if (event.source == MapEventSource.mapController) return;
    // Zmiana rozmiaru okna to nie gest kierowcy.
    if (event is! MapEventWithMove || event is MapEventNonRotatedSizeChange) {
      return;
    }
    if (_following) setState(() => _following = false);
  }

  /// Zoom z przycisku, nie tylko szczypaniem: w rękawicy gest dwoma palcami
  /// bywa nie do wykonania, a zerknięcie dalej na trasę bywa potrzebne.
  void _zoom(double delta) {
    if (!_mapReady) return;
    final camera = _map.camera;
    _map.move(camera.center, (camera.zoom + delta).clamp(3.0, 18.0));
  }

  void _recenter() {
    setState(() => _following = true);
    _onChanged();
  }

  @override
  void dispose() {
    controller.removeListener(_onChanged);
    WakelockPlus.disable();
    super.dispose();
  }

  /// Mapa wraz z kamerą trybu.
  ///
  /// `flutter_map` nie ma pochylenia kamery, więc izometrię robimy
  /// perspektywą na gotowej mapie: `Matrix4` z punktem zbiegu plus obrót
  /// wokół osi X. Konsekwencje są uczciwe do wypisania — dotknięcia
  /// przeliczają się przez odwrotność macierzy (Flutter robi to sam, ale
  /// przy perspektywie tylko przybliżenie), a mapa musi być rysowana
  /// z zapasem, żeby pochylona nie odsłaniała pustego tła u góry.
  /// Prawdziwe pochylenie kamery wymagałoby MapLibre (patrz ARCHITECTURE.md).
  Widget _mapViewport(core.NavigationState? state, core.Route route) {
    final map = _map3d(state, route);
    if (_mode != NavViewMode.isometric3d) return map;
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final h = constraints.maxHeight;
          return OverflowBox(
            minWidth: constraints.maxWidth * _overscanX,
            maxWidth: constraints.maxWidth * _overscanX,
            minHeight: h * _overscan,
            maxHeight: h * _overscan,
            alignment: Alignment.center,
            // Kierowca ma siedzieć w dolnej części ekranu, bo interesuje
            // go droga przed sobą, nie ta przejechana. Przesunięcie jest
            // ekranowe (na zewnątrz perspektywy), więc nie zmienia kąta.
            child: Transform.translate(
              offset: Offset(0, h * _driverOffset),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, _perspective)
                  ..rotateX(-_pitch),
                child: map,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _map3d(core.NavigationState? state, core.Route route) {
    final scheme = Theme.of(context).colorScheme;
    final (behind, ahead) = _split(route, state?.traveledM ?? 0);
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCenter:
            fm.LatLng(route.points.first.lat, route.points.first.lon),
        initialZoom: widget.initialViewMode.zoom,
        onMapEvent: _onMapEvent,
        // onMapReady leci w trakcie budowy - setState tutaj bylby bledem,
        // wiec dogonienie pozycji po klatce.
        onMapReady: () {
          _mapReady = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => _onChanged());
        },
      ),
      children: [
        if (widget.mapStyle != null) widget.mapStyle!.layer(),
        PolylineLayer(
          polylines: [
            // Przejechane: przygaszone, ale nadal widoczne — po zawróceniu
            // trzeba wiedzieć, którędy się tu przyjechało.
            Polyline(
              points: behind,
              strokeWidth: 7,
              color: scheme.onSurface.withValues(alpha: 0.25),
            ),
            // Obwódka pod trasą: na jasnych kaflach sama kreska gubi się
            // przy każdym skrzyżowaniu.
            Polyline(
              points: ahead,
              strokeWidth: 11,
              color: scheme.onSurface.withValues(alpha: 0.35),
            ),
            Polyline(points: ahead, strokeWidth: 7, color: scheme.primary),
          ],
        ),
        MarkerLayer(markers: [
          for (final onRoute in controller.hazardsAhead)
            Marker(
              point: fm.LatLng(
                  onRoute.hazard.position.lat, onRoute.hazard.position.lon),
              width: 28,
              height: 28,
              child: _HazardDot(kind: onRoute.hazard.kind),
            ),
          Marker(
            point: fm.LatLng(route.points.last.lat, route.points.last.lon),
            width: 36,
            height: 36,
            child: const _FinishPin(),
          ),
          if (state != null)
            Marker(
              point: fm.LatLng(state.snapped.lat, state.snapped.lon),
              width: 64,
              height: 64,
              child: _PositionArrow(
                headingDeg: controller.lastPosition?.headingDeg,
              ),
            ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final route = controller.route;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _ManeuverBanner(state: state, rerouting: controller.rerouting),
            _RouteProgress(state: state, route: route),
            _NextManeuverStrip(state: state, route: route),
            _HazardStrip(state: state),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: _mapViewport(state, route)),
                  Positioned(
                    left: 12,
                    top: 12,
                    child: Column(
                      children: [
                        _MapButton(
                          icon: Icons.add,
                          tooltip: 'Przybliż',
                          onPressed: () => _zoom(1),
                        ),
                        const SizedBox(height: 10),
                        _MapButton(
                          icon: Icons.remove,
                          tooltip: 'Oddal',
                          onPressed: () => _zoom(-1),
                        ),
                        const SizedBox(height: 10),
                        // Wyciszenie przy zoomie, a nie w dolnym pasku:
                        // to jest rzecz, po którą sięga się w ruchu.
                        _MapButton(
                          icon: controller.muted
                              ? Icons.volume_off
                              : Icons.volume_up,
                          tooltip: controller.muted ? 'Włącz głos' : 'Wycisz',
                          onPressed: controller.toggleMute,
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 12,
                    top: 12,
                    child: _ViewModeButton(mode: _mode, onTap: _cycleMode),
                  ),
                  if (widget.attribution != null)
                    Positioned(
                      left: 0,
                      bottom: 0,
                      child: _AttributionBadge(text: widget.attribution!),
                    ),
                  if (controller.error != null)
                    _ErrorOverlay(message: controller.error!),
                  if (!_following)
                    Positioned(
                      right: 16,
                      bottom: 16,
                      child: FloatingActionButton.extended(
                        onPressed: _recenter,
                        icon: const Icon(Icons.my_location),
                        label: const Text('Wróć do mnie'),
                      ),
                    ),
                ],
              ),
            ),
            _BottomBar(
              state: state,
              position: controller.lastPosition,
              controller: controller,
            ),
          ],
        ),
      ),
    );
  }
}

/// Strzalka pozycji obracana kursem jazdy.
///
/// Marker nie kontr-obraca sie wzgledem mapy (`rotate` zostaje domyslne),
/// wiec „gora" dziecka to polnoc mapy. Obrot o sam kurs daje wiec wlasciwy
/// kat na ekranie niezaleznie od tego, czy mapa jest heading-up czy
/// zatrzymana po przesunieciu palcem.
class _PositionArrow extends StatelessWidget {
  const _PositionArrow({required this.headingDeg});

  final double? headingDeg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Aureola pod strzałką: na jasnych kaflach sam trójkąt zlewał się
          // z siatką ulic, a w izometrii dodatkowo malał wraz z perspektywą.
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primary.withValues(alpha: 0.18),
            ),
          ),
          Transform.rotate(
            angle: (headingDeg ?? 0) * math.pi / 180,
            child: Icon(
              Icons.navigation,
              size: 40,
              color: scheme.primary,
              shadows: const [Shadow(blurRadius: 4, color: Colors.black54)],
            ),
          ),
        ],
      ),
    );
  }
}

/// Górny pas: co robić i za ile. Jedyna rzecz, na którą wolno zerknąć
/// w ruchu.
class _ManeuverBanner extends StatelessWidget {
  const _ManeuverBanner({required this.state, required this.rerouting});

  final core.NavigationState? state;
  final bool rerouting;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maneuver = state?.nextManeuver;
    final arrived = state?.arrived ?? false;
    // Zjazd z trasy i przeliczanie to stany awaryjne - maja krzyczec
    // kolorem, a nie tylko podmienic zdanie w tym samym pasie.
    final alarm = rerouting || (state?.offRoute ?? false);

    final String headline;
    final IconData icon;
    if (rerouting) {
      headline = 'Przeliczam trasę…';
      icon = Icons.autorenew;
    } else if (arrived) {
      headline = 'Jesteś na miejscu';
      icon = Icons.flag;
    } else if (state?.offRoute ?? false) {
      headline = 'Zjechałeś z trasy';
      icon = Icons.error_outline;
    } else if (maneuver != null) {
      headline = _text.maneuver(maneuver);
      icon = _maneuverIcon(maneuver.sign);
    } else {
      headline = 'Czekam na sygnał…';
      icon = Icons.gps_not_fixed;
    }

    final background = alarm ? scheme.errorContainer : scheme.primaryContainer;
    final foreground =
        alarm ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    final distance = state?.distanceToManeuverM;

    return Container(
      width: double.infinity,
      color: background,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, size: 64, color: foreground),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (distance != null && !arrived && !alarm)
                  Text(
                    _text.distance(distance),
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                          color: foreground,
                          fontWeight: FontWeight.bold,
                          height: 1.1,
                        ),
                  ),
                Text(
                  headline,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: foreground,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Wąski pas „potem". Wie się, czy po skręcie od razu następny, czy
/// jest dziesięć kilometrów spokoju — bez zerkania na mapę.
class _NextManeuverStrip extends StatelessWidget {
  const _NextManeuverStrip({required this.state, required this.route});

  final core.NavigationState? state;
  final core.Route route;

  /// Manewr po tym, który jest w pasie górnym.
  ///
  /// `NavigationState` niesie tylko najbliższy manewr, ale instrukcje mają
  /// `pointIndex`, więc kolejny wyszukuje się w trasie bez ruszania rdzenia.
  core.Instruction? get _following {
    final current = state?.nextManeuver;
    if (current == null) return null;
    final list = route.instructions;
    for (var i = 0; i < list.length - 1; i++) {
      if (list[i].pointIndex == current.pointIndex) return list[i + 1];
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final next = _following;
    final toCurrent = state?.distanceToManeuverM;
    final current = state?.nextManeuver;
    if (next == null ||
        toCurrent == null ||
        current == null ||
        (state?.arrived ?? false)) {
      return const SizedBox.shrink();
    }
    // GraphHopper daje w `distance` odcinek OD tej instrukcji DO nastepnej,
    // wiec do kolejnego manewru jest tyle, co do biezacego, plus ten odcinek.
    final toNext = toCurrent + current.distanceM;
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      color: scheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Text('potem', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(width: 12),
          Icon(_maneuverIcon(next.sign), size: 28),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'za ${_text.distance(toNext)}',
              style: Theme.of(context).textTheme.titleMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Błąd nie może wsuwać się w kolumnę i przesuwać mapy w dół —
/// skok układu w ruchu jest gorszy niż sam błąd.
class _ErrorOverlay extends StatelessWidget {
  const _ErrorOverlay({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Positioned(
      left: 12,
      right: 12,
      top: 12,
      child: Material(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
        elevation: 4,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.warning_amber, color: scheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Zakończ'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.state,
    required this.position,
    required this.controller,
  });

  final core.NavigationState? state;
  final DevicePosition? position;
  final NavigationController controller;

  /// Godzina przyjazdu. „12:47" nie wymaga liczenia, „62 min" wymaga.
  String _eta(int remainingS) {
    final at = DateTime.now().add(Duration(seconds: remainingS));
    return '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
  }

  String _duration(int seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final speedKmh = position?.speedMps == null
        ? null
        : (position!.speedMps! * 3.6).round();

    return Material(
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _Stat(
                  value: s == null ? '—' : _eta(s.remainingS),
                  label: 'przyjazd',
                ),
                _Stat(
                  value: s == null
                      ? '—'
                      : '${(s.remainingM / 1000).toStringAsFixed(1)} km',
                  label: 'zostało',
                ),
                _Stat(
                  value: s == null ? '—' : _duration(s.remainingS),
                  label: 'czas',
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  speedKmh == null ? '— km/h' : '$speedKmh km/h',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const _EndButton(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: Theme.of(context).textTheme.headlineSmall),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

/// Zakonczenie nawigacji na przytrzymanie.
///
/// Poprzednio byl to zwykly `TextButton` tuz obok wyciszenia — w rekawicy
/// zbyt latwo bylo ubic nawigacje w polowie trasy. Krotkie tkniecie
/// tlumaczy, co zrobic, zamiast milczec.
class _EndButton extends StatelessWidget {
  const _EndButton();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPress: () => Navigator.of(context).maybePop(),
      child: TextButton.icon(
        onPressed: () {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Przytrzymaj, żeby zakończyć nawigację'),
              duration: Duration(seconds: 2),
            ),
          );
        },
        icon: const Icon(Icons.close),
        label: const Text('Koniec'),
      ),
    );
  }
}

/// Atrybucja OSM jest wymogiem ODbL — musi byc widoczna na mapie zawsze,
/// takze w trakcie jazdy.
class _AttributionBadge extends StatelessWidget {
  const _AttributionBadge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(text, style: Theme.of(context).textTheme.labelSmall),
          ),
        ),
      );
}

/// Okrągły przycisk mapy. Cel większy niż domyślny, bo celuje w niego
/// palec w rękawicy, przy 90 km/h.
class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 3,
      shape: const CircleBorder(),
      color: scheme.surface.withValues(alpha: 0.9),
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon),
        tooltip: tooltip,
        iconSize: 26,
        constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
      ),
    );
  }
}

/// Ile trasy za sobą. Jedna kreska zamiast liczby do porównania z inną
/// liczbą — „zostało 41 km” nic nie mówi, dopóki nie pamięta się, ile było.
class _RouteProgress extends StatelessWidget {
  const _RouteProgress({required this.state, required this.route});

  final core.NavigationState? state;
  final core.Route route;

  @override
  Widget build(BuildContext context) {
    final s = state;
    if (s == null || route.distanceM <= 0) return const SizedBox.shrink();
    final done = (1 - s.remainingM / route.distanceM).clamp(0.0, 1.0);
    return LinearProgressIndicator(
      value: done,
      minHeight: 4,
    );
  }
}


/// Przełącznik widoku. Jeden przycisk, trzy stany — jak w aplikacjach,
/// z których się tu wzorujemy. Napis mówi, co jest **teraz**, a nie co się
/// stanie po dotknięciu; w ruchu liczy się odczyt stanu, nie zapowiedź.
class _ViewModeButton extends StatelessWidget {
  const _ViewModeButton({required this.mode, required this.onTap});

  final NavViewMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: '${mode.description} — dotknij, by zmienić',
      child: Material(
        elevation: 3,
        shape: const CircleBorder(),
        color: scheme.surface.withValues(alpha: 0.9),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 56,
            height: 56,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  mode == NavViewMode.northUp
                      ? Icons.explore_outlined
                      : Icons.navigation_outlined,
                  size: 20,
                  color: scheme.primary,
                ),
                Text(
                  mode.badge,
                  style: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Meta na mapie. Bez niej ostatni punkt trasy niczym się nie wyróżniał,
/// a w izometrii koniec kreski ucieka za horyzont.
class _FinishPin extends StatelessWidget {
  const _FinishPin();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        shape: BoxShape.circle,
        border: Border.all(color: scheme.primary, width: 3),
        boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black38)],
      ),
      child: Icon(Icons.sports_score, size: 18, color: scheme.primary),
    );
  }
}


/// Ostrzeżenie w pasie pod manewrami.
///
/// Osobny pas, a nie kolejna ikona na mapie: fotoradar 300 m przed maską
/// wymaga decyzji teraz, a nie po odnalezieniu punktu na kafelku. Kolor
/// jest inny niż alarmowy — to informacja, nie awaria.
class _HazardStrip extends StatelessWidget {
  const _HazardStrip({required this.state});

  final core.NavigationState? state;

  /// Od kiedy pokazujemy. Dalej niż zapowiedź głosowa, bo oko może
  /// zerknąć wcześniej, niż warto się odezwać.
  static const _visibleFromM = 800.0;

  @override
  Widget build(BuildContext context) {
    final hazard = state?.nextHazard;
    final distance = state?.distanceToHazardM;
    if (hazard == null ||
        distance == null ||
        distance > _visibleFromM ||
        (state?.arrived ?? false)) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final label = const core.HazardText().label(hazard.kind);
    return Container(
      width: double.infinity,
      color: scheme.tertiaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(hazardIcon(hazard.kind),
              size: 28, color: scheme.onTertiaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: scheme.onTertiaryContainer,
                  ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            _text.distance(distance),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: scheme.onTertiaryContainer,
                  fontWeight: FontWeight.bold,
                ),
          ),
          if (hazard.maxspeedKmh != null) ...[
            const SizedBox(width: 12),
            _SpeedLimitBadge(kmh: hazard.maxspeedKmh!),
          ],
        ],
      ),
    );
  }
}

/// Tarcza ograniczenia. Rysowana, a nie pisana — czerwone kółko czyta się
/// bez czytania.
class _SpeedLimitBadge extends StatelessWidget {
  const _SpeedLimitBadge({required this.kmh});

  final int kmh;

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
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
            fontSize: 16,
          ),
        ),
      );
}

class _HazardDot extends StatelessWidget {
  const _HazardDot({required this.kind});

  final core.HazardKind kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        shape: BoxShape.circle,
        border: Border.all(color: scheme.tertiary, width: 2),
        boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26)],
      ),
      child: Icon(hazardIcon(kind), size: 15, color: scheme.tertiary),
    );
  }
}
