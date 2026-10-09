import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as fm;
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/l10n/app_localizations.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../data/track_store.dart';
import '../group/group_controller.dart';
import '../map/map_style.dart';
import '../planner/track_sheets.dart';
import '../track/track_recording_controller.dart';
import '../ui/ui.dart';
import 'navigation_controller.dart';
import '../text/phrases.dart';
import 'position_source.dart';

/// Pochylenie kamery w izometrii. 48° to kompromis: niżej robi się gra
/// wyścigowa bez czytelnych nazw ulic, wyżej przestaje być widać, co dalej.
///
/// Znak jest **ujemny** w macierzy. Oś Y Fluttera rośnie w dół, więc dodatni
/// obrót wokół X przybliża górną krawędź do oka i mapa „opada” w stronę
/// kierowcy. Chcemy odwrotnie: dół kadru pod kołami, góra uciekająca ku
/// horyzontowi — czyli droga pnąca się w górę ekranu.
const _pitch = 48 * math.pi / 180;

/// Siła perspektywy, wyrażona jako **powiększenie najbliższej krawędzi**
/// planu względem środka kadru. Wyżej = mocniejszy efekt głębi i mocniej
/// rozjeżdżające się dotknięcia.
///
/// Uwaga na to, czym ta liczba **nie** jest: wpisem `(3,2)` macierzy.
/// Wpis macierzy działa na piksele, więc ta sama wartość daje inny efekt
/// przy innej wysokości mapy — a mapa dostaje wysokość ekranu razy
/// [_overscan]. Przy stałym wpisie dzielnik perspektywy `w` schodzi do zera
/// na krawędzi kadru gdzieś koło 816 pt wysokości ekranu, czyli **poniżej
/// wysokości typowego telefonu**: bliższa połowa mapy ląduje za okiem
/// i izometria przestaje się rysować. Dlatego wpis liczy się z wysokości
/// (patrz [_perspectiveEntry]), a nie stoi tu na sztywno.
const _nearZoom = 2.0;

/// Wpis `(3,2)` macierzy dla mapy o wysokości [mapH].
///
/// Dobrany tak, żeby dzielnik perspektywy na bliższej krawędzi wyszedł
/// dokładnie `1 / [_nearZoom]` — niezależnie od tego, jak wysoki jest ekran.
double _perspectiveEntry(double mapH) =>
    (1 - 1 / _nearZoom) * 2 / (math.sin(_pitch) * mapH);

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
      core.ManeuverSign.sharpLeft => Icons.turn_sharp_left,
      core.ManeuverSign.left => Icons.turn_left,
      core.ManeuverSign.slightLeft => Icons.turn_slight_left,
      core.ManeuverSign.straight => Icons.straight,
      core.ManeuverSign.slightRight => Icons.turn_slight_right,
      core.ManeuverSign.right => Icons.turn_right,
      core.ManeuverSign.sharpRight => Icons.turn_sharp_right,
      core.ManeuverSign.finish => Icons.flag,
      core.ManeuverSign.via => Icons.place,
      // Jezdzimy prawostronnie, wiec rondo objezdza sie w prawo.
      core.ManeuverSign.roundabout => Icons.roundabout_right,
      core.ManeuverSign.keepLeft => Icons.fork_left,
      core.ManeuverSign.keepRight => Icons.fork_right,
      core.ManeuverSign.uturn => Icons.u_turn_left,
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

  String description(AppLocalizations l) => switch (this) {
        NavViewMode.isometric3d => l.navViewIsometric,
        NavViewMode.follow2d => l.navViewFollow,
        NavViewMode.northUp => l.navViewNorthUp,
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
    this.palette = MotoPalette.ziemia,
    this.group,
    this.trackRecording,
    this.trackStore,
  });

  final NavigationController controller;

  /// Ta sama warstwa kafli, co w planerze. Bez niej ekran jazdy pokazywal
  /// samą kreskę trasy na szarym tle — trasa bez drogi wokol niej nie mowi
  /// nic o tym, gdzie sie jest.
  final MapStyle? mapStyle;

  /// Wymog ODbL: atrybucja ma byc widoczna wszedzie, gdzie widac mape,
  /// a nie tylko na ekranie planowania.
  final String? attribution;

  /// Jazda w grupie, gdy jakaś stoi. Ekran jazdy jej nie prowadzi — tylko
  /// pokazuje: znaczniki kolegów na mapie i pasek, gdy komuś coś się stało.
  final GroupController? group;

  /// Nagrywanie śladu w trakcie jazdy — ten sam kontroler co w planerze.
  final TrackRecordingController? trackRecording;
  final TrackStore? trackStore;

  /// Tryb kamery na starcie. Wstrzykiwany, żeby testy nie musiały klikać
  /// przez cykl przycisku.
  final NavViewMode initialViewMode;

  /// Paleta aplikacji. Ekran jazdy buduje z niej **własny** motyw, bo jasność
  /// bierze się tu z pory doby, a nie z ustawienia systemu.
  final MotoPalette palette;

  @override
  State<NavigationPage> createState() => _NavigationPageState();
}

class _NavigationPageState extends State<NavigationPage> {
  final MapController _map = MapController();
  VoidCallback? _recordingListener;

  /// Czy mapa jedzie za kierowca. Kazde przesuniecie palcem to wylacza —
  /// inaczej mapa odskakiwalaby przy nastepnej pozycji i nie dalo by sie
  /// zerknac, co czeka za zakretem.
  bool _following = true;

  /// Osobny notifier, zeby wylaczenie sledzenia nie robilo setState na calym
  /// ekranie — przebudowa FlutterMap anulowalaby wczytywanie kafli.
  final ValueNotifier<bool> _followingVisible = ValueNotifier(true);

  /// Ostatnia pozycja kamery — throttling ruchu, zeby kafle zdazaly sie
  /// wczytac zamiast byc caly czas anulowane przy kazdym fixie GPS.
  fm.LatLng? _lastCameraCenter;
  double? _lastCameraRotation;
  DateTime _lastCameraMove = DateTime.fromMillisecondsSinceEpoch(0);

  /// Wygładzony kurs — surowy heading z GPS skacze co tick i obraca mape
  /// czesciej niz trzeba, co znowu anuluje render kafli.
  double? _smoothedHeadingDeg;

  /// Coalescing ruchu kamery: max ~2 razy na sekunde, ostatnia pozycja w serii.
  Timer? _cameraCoalesce;
  DateTime _lastFollowAttempt = DateTime.fromMillisecondsSinceEpoch(0);
  static const _cameraInterval = Duration(milliseconds: 500);

  /// `MapController.camera` rzuca, dopoki mapa sie nie zbuduje, a pierwsza
  /// pozycja potrafi przyjsc przed pierwsza klatka.
  bool _mapReady = false;

  late NavViewMode _mode = widget.initialViewMode;

  /// Skumulowany dystans wzdłuż trasy — z tego bierze się miejsce podziału
  /// na „przejechane” i „przed nami”. Liczone raz na trasę, nie na klatkę.
  core.Route? _measured;
  List<double> _cumulative = const [];

  NavigationController get controller => widget.controller;

  /// Jasność ekranu jazdy wyliczona z pory doby i pozycji.
  ///
  /// Nie z ustawienia systemu: telefon w uchwycie w pełnym słońcu ma świecić
  /// jasno mimo ciemnego motywu systemu, a po zmierzchu zgasnąć, nawet gdy
  /// system stoi na jasnym. Nikt nie grzebie w ustawieniach o zmierzchu,
  /// w kasku, na poboczu.
  late Brightness _jasnosc = _policzJasnosc();

  /// Kiedy ostatnio to liczyliśmy. Słońce nie zachodzi co sekundę, a pozycja
  /// przychodzi kilka razy na sekundę — przeliczanie przy każdej byłoby
  /// spalaniem baterii na astronomię.
  DateTime _jasnoscZ = DateTime.now();

  Brightness _policzJasnosc() {
    // Bez fixa bierzemy początek trasy: jest bliżej prawdy niż cokolwiek
    // innego, co mamy pod ręką, a strefa czasowa i tak jest urządzenia.
    final gdzie =
        controller.lastPosition?.position ?? controller.route.points.first;
    return core.SolarClock.isDaylight(gdzie, DateTime.now())
        ? Brightness.light
        : Brightness.dark;
  }

  void _odswiezJasnosc() {
    final teraz = DateTime.now();
    if (teraz.difference(_jasnoscZ) < const Duration(minutes: 5)) return;
    _jasnoscZ = teraz;
    final next = _policzJasnosc();
    if (next != _jasnosc) setState(() => _jasnosc = next);
  }

  @override
  void initState() {
    super.initState();
    // Kamera jedzie za pozycją — reszta ekranu słucha kontrolera przez
    // ListenableBuilder. setState przy każdym fixie GPS przebudowywał
    // VectorTileLayer i anulował ładowanie kafli (szare tło w nawigacji).
    // Kamera ma własny rytm — nie wiążemy jej z każdym notifyListeners().
    controller.addListener(_onPositionTick);
    final rec = widget.trackRecording;
    if (rec != null) {
      _recordingListener = () {
        if (mounted) setState(() {});
      };
      rec.addListener(_recordingListener!);
    }
    WakelockPlus.enable();
    unawaitedStart();
  }

  Future<void> _toggleRecording() async {
    final rec = widget.trackRecording;
    final store = widget.trackStore;
    if (rec == null || store == null) return;
    if (rec.isActive) {
      final track = await rec.stop(keepBackground: true);
      if (!mounted) return;
      if (track != null) {
        await showTrackSavedDialog(context, track: track, store: store);
      }
    } else {
      final ok = await rec.start();
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).navNoLocationAccess)),
        );
      }
    }
  }

  void unawaitedStart() {
    controller.start();
  }

  /// Słucha kontrolera tylko po to, by odświeżyć jasność i **zaplanować**
  /// ruch kamery — nie przesuwa mapy przy każdym ticku GPS.
  void _onPositionTick() {
    if (!mounted) return;
    _odswiezJasnosc();
    if (!_following || !_mapReady) return;
    if (controller.state?.snapped == null) return;

    final now = DateTime.now();
    final elapsed = now.difference(_lastFollowAttempt);
    if (elapsed >= _cameraInterval) {
      _lastFollowAttempt = now;
      _cameraCoalesce?.cancel();
      _cameraCoalesce = null;
      _followPosition();
      return;
    }

    _cameraCoalesce ??= Timer(_cameraInterval - elapsed, () {
      _cameraCoalesce = null;
      if (!mounted) return;
      _lastFollowAttempt = DateTime.now();
      _followPosition();
    });
  }

  void _followPosition({bool force = false}) {
    if (!mounted) return;
    if (force) {
      _cameraCoalesce?.cancel();
      _cameraCoalesce = null;
      _lastFollowAttempt = DateTime.now();
    }
    if (!_following || !_mapReady) return;
    final snapped = controller.state?.snapped;
    if (snapped == null) return;
    _follow(snapped, force: force);
  }

  double _rotationForCamera(double? headingDeg, {bool force = false}) {
    if (!_mode.headingUp) return 0.0;
    if (headingDeg == null) return _map.camera.rotation;
    if (force || _smoothedHeadingDeg == null) {
      _smoothedHeadingDeg = headingDeg;
    } else {
      var delta = headingDeg - _smoothedHeadingDeg!;
      while (delta > 180) {
        delta -= 360;
      }
      while (delta < -180) {
        delta += 360;
      }
      if (delta.abs() >= 2) {
        _smoothedHeadingDeg = _smoothedHeadingDeg! + delta * 0.25;
      }
    }
    return -_smoothedHeadingDeg!;
  }

  /// Ustawia kamerę nad kierowcą zgodnie z trybem.
  ///
  /// Mapa heading-up: „w lewo" na ekranie ma byc „w lewo" na drodze. Bez
  /// kursu z odbiornika zostaje ostatni obrot, zamiast szarpania do zera.
  /// W widoku z góry obrót jest zerowany — na tym polega „bez obracania”.
  ///
  /// Bez throttlingu kazdy fix GPS wywolywal moveAndRotate, a warstwa kafli
  /// anulowala poprzednie zadania — stąd szare tlo i pojedyncze „latajace"
  /// kafelki w nawigacji.
  void _follow(core.LatLng snapped, {double? zoom, bool force = false}) {
    final center = fm.LatLng(snapped.lat, snapped.lon);
    final rotation =
        _rotationForCamera(controller.lastPosition?.headingDeg, force: force);
    final targetZoom = zoom ?? _map.camera.zoom;

    if (!force) {
      final now = DateTime.now();
      if (now.difference(_lastCameraMove) < _cameraInterval) {
        return;
      }
      if (_lastCameraCenter != null && _lastCameraRotation != null) {
        final moved = core.haversine(
          core.LatLng(
              _lastCameraCenter!.latitude, _lastCameraCenter!.longitude),
          snapped,
        );
        var rotDelta = (rotation - _lastCameraRotation!).abs() % 360;
        if (rotDelta > 180) rotDelta = 360 - rotDelta;
        if (moved < 8 && rotDelta < 4) return;
      }
    }

    _lastCameraMove = DateTime.now();
    _lastCameraCenter = center;
    _lastCameraRotation = rotation;
    _map.moveAndRotate(center, targetZoom, rotation);
  }

  /// Przełączenie trybu wraca do śledzenia — wybór widoku to gest
  /// „pokaż mi mnie”, a nie „zostaw mapę tam, gdzie ją przesunąłem”.
  void _cycleMode() {
    setState(() => _mode = _mode.next);
    _following = true;
    _followingVisible.value = true;
    final snapped = controller.state?.snapped;
    if (_mapReady && snapped != null) {
      _follow(snapped, zoom: _mode.zoom, force: true);
    }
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

  int? _speedLimitAt(core.Route route, double? traveledM) {
    final details = route.details;
    if (details == null || traveledM == null || _cumulative.isEmpty) {
      return null;
    }
    return details.speedLimitAtDistance(traveledM, _cumulative);
  }

  void _onMapEvent(MapEvent event) {
    if (event.source == MapEventSource.mapController) return;
    // Zmiana rozmiaru okna to nie gest kierowcy.
    if (event is! MapEventWithMove || event is MapEventNonRotatedSizeChange) {
      return;
    }
    if (_following) {
      _following = false;
      _followingVisible.value = false;
    }
  }

  /// Zoom z przycisku, nie tylko szczypaniem: w rękawicy gest dwoma palcami
  /// bywa nie do wykonania, a zerknięcie dalej na trasę bywa potrzebne.
  void _zoom(double delta) {
    if (!_mapReady) return;
    final camera = _map.camera;
    _map.move(camera.center, (camera.zoom + delta).clamp(3.0, 18.0));
  }

  void _recenter() {
    _following = true;
    _followingVisible.value = true;
    _followPosition(force: true);
  }

  @override
  void dispose() {
    controller.removeListener(_onPositionTick);
    final rec = widget.trackRecording;
    if (rec != null && _recordingListener != null) {
      rec.removeListener(_recordingListener!);
    }
    _cameraCoalesce?.cancel();
    _followingVisible.dispose();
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
  Widget _mapViewport(BuildContext context, core.Route route) {
    final map = _map3d(context, route);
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
                  ..setEntry(3, 2, _perspectiveEntry(h * _overscan))
                  ..rotateX(-_pitch),
                child: map,
              ),
            ),
          );
        },
      ),
    );
  }

  /// [context] jest **z wnętrza** motywu jazdy, a nie ze stanu: kolory trasy
  /// mają iść za jasnością wyliczoną z pory doby, a nie za motywem aplikacji.
  Listenable get _mapListenables => widget.group == null
      ? controller
      : Listenable.merge([controller, widget.group!]);

  Widget _map3d(BuildContext context, core.Route route) {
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
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _followPosition(force: true));
        },
      ),
      children: [
        // [context] jest z wnętrza motywu jazdy, więc kafle gasną razem
        // z resztą ekranu o zmierzchu — niezależnie od motywu systemu.
        // Warstwa kafli stoi poza ListenableBuilder — nie przebudowuje się
        // przy każdym fixie GPS.
        if (widget.mapStyle != null)
          widget.mapStyle!.layer(Theme.of(context).brightness),
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final navState = controller.state;
            final (behind, ahead) =
                _split(route, navState?.traveledM ?? 0);
            return PolylineLayer(
              polylines: [
                Polyline(
                  points: behind,
                  strokeWidth: 7,
                  color: context.tokens.routeBehind,
                ),
                Polyline(
                  points: ahead,
                  strokeWidth: 11,
                  color: context.tokens.routeCasing,
                ),
                Polyline(
                  points: ahead,
                  strokeWidth: 7,
                  color: context.tokens.routeLine,
                ),
              ],
            );
          },
        ),
        ListenableBuilder(
          listenable: _mapListenables,
          builder: (context, _) {
            final navState = controller.state;
            return MarkerLayer(markers: [
              for (final onRoute in controller.hazardsAhead)
                Marker(
                  point: fm.LatLng(onRoute.hazard.position.lat,
                      onRoute.hazard.position.lon),
                  width: 28,
                  height: 28,
                  child: HazardMarker(kind: onRoute.hazard.kind, size: 28),
                ),
              Marker(
                point: fm.LatLng(
                    route.points.last.lat, route.points.last.lon),
                width: 36,
                height: 36,
                child: const _FinishPin(),
              ),
              for (final rider
                  in widget.group?.state?.riders ?? const <core.GroupRider>[])
                Marker(
                  point:
                      fm.LatLng(rider.position.lat, rider.position.lon),
                  width: 44,
                  height: 44,
                  child: RiderMarker(
                    riderId: rider.riderId,
                    label: rider.name,
                    headingDeg: rider.headingDeg,
                    stale: rider.stale,
                  ),
                ),
              if (navState != null)
                Marker(
                  point: fm.LatLng(navState.snapped.lat, navState.snapped.lon),
                  width: 64,
                  height: 64,
                  child: _PositionArrow(
                    headingDeg: controller.lastPosition?.headingDeg,
                  ),
                ),
            ]);
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final route = controller.route;
    final layout = MotoLayout.of(context);
    // Język mógł się zmienić od wejścia w nawigację — zapowiedzi mają iść
    // w tym samym, w którym jest ekran.
    controller.phrases = Phrases.of(context);

    return Theme(
      data: motoDrivingTheme(widget.palette, _jasnosc),
      child: Builder(
        builder: (context) => Scaffold(
          body: layout.isLandscape
              ? _landscape(context, route)
              : _portrait(context, route),
        ),
      ),
    );
  }

  /// Pasy z danymi jazdy: błąd, karta manewru, postęp, ostrzeżenie, grupa.
  /// Te same w obu układach — zmienia się tylko to, gdzie stoją.
  List<Widget> _infoStrips(core.Route route, {bool compact = false}) {
    final state = controller.state;
    final error = controller.error;
    final alarm = controller.rerouting || (state?.offRoute ?? false);
    return [
      if (error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(
              MotoSpace.sm, MotoSpace.sm, MotoSpace.sm, 0),
          child: _ErrorBanner(message: error, compact: compact),
        ),
      _KartaManewru(
        state: state,
        route: route,
        rerouting: controller.rerouting,
        suppressAlarm: error != null,
        speedLimitKmh: _speedLimitAt(route, state?.traveledM),
        canSkip: controller.canSkipVia && !controller.rerouting && error == null,
        onSkip: controller.skipNextVia,
        compact: compact,
      ),
      _RouteProgress(state: state, route: route),
      if (error == null && !alarm) _HazardStrip(state: state),
      if (widget.group != null) _GroupStrip(group: widget.group!),
    ];
  }

  /// Przyciski kierowcy: zoom (poza telefonem), wyciszenie, nagrywanie.
  Widget _driverButtons(BuildContext context, {required bool zoom}) {
    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (zoom) ...[
          MapButton(
            icon: Icons.add,
            tooltip: l.mapZoomIn,
            onPressed: () => _zoom(1),
          ),
          const SizedBox(height: MotoSpace.sm),
          MapButton(
            icon: Icons.remove,
            tooltip: l.mapZoomOut,
            onPressed: () => _zoom(-1),
          ),
          const SizedBox(height: MotoSpace.sm),
        ],
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => MapButton(
            icon: controller.muted ? Icons.volume_off : Icons.volume_up,
            tooltip: controller.muted ? l.navUnmute : l.navMute,
            selected: controller.muted,
            onPressed: controller.toggleMute,
          ),
        ),
        if (widget.trackRecording != null) ...[
          const SizedBox(height: MotoSpace.sm),
          MapButton(
            icon: widget.trackRecording!.isActive
                ? Icons.stop_circle_outlined
                : Icons.fiber_manual_record,
            tooltip: widget.trackRecording!.isActive
                ? l.navStopRecording
                : l.navRecord,
            selected: widget.trackRecording!.isActive,
            onPressed: _toggleRecording,
          ),
        ],
      ],
    );
  }

  /// Przycisk powrotu **istnieje tylko wtedy**, gdy mapa uciekła spod
  /// kierowcy — wjeżdża skalą, bo nagłe pojawienie się elementu w kącie oka
  /// czyta się jak zdarzenie na drodze.
  Widget _recenterButton(BuildContext context) =>
      ValueListenableBuilder<bool>(
        valueListenable: _followingVisible,
        builder: (context, following, _) {
          if (following) return const SizedBox.shrink();
          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: MotoMotion.normal,
            curve: Curves.easeOutBack,
            builder: (context, t, child) =>
                Transform.scale(scale: t, child: child),
            child: FloatingActionButton.extended(
              onPressed: _recenter,
              icon: const Icon(Icons.my_location),
              label: Text(AppLocalizations.of(context).navRecenter),
            ),
          );
        },
      );

  Widget _bottomBar({bool panel = false}) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _BottomBar(
          state: controller.state,
          position: controller.lastPosition,
          controller: controller,
          attribution: widget.attribution,
          panel: panel,
          speedLimitKmh: panel
              ? _speedLimitAt(controller.route, controller.state?.traveledM)
              : null,
        ),
      );

  /// Układ pionowy: mapa przez CAŁY ekran, a dane pływają nad nią.
  ///
  /// Wcześniej cztery pasy (manewr, postęp, „potem”, ostrzeżenie) stały
  /// w kolumnie nad mapą i przy komplecie zostawiały jej niecałe pół
  /// wysokości — w izometrii znaczyło to „widzisz drogę na sto metrów
  /// przed sobą”.
  Widget _portrait(BuildContext context, core.Route route) {
    final phone = MediaQuery.sizeOf(context).shortestSide < 600;
    return Stack(
      children: [
        Positioned.fill(child: _mapViewport(context, route)),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ListenableBuilder(
            listenable: _mapListenables,
            builder: (context, _) => SafeArea(
              bottom: false,
              child: Column(
                children: [
                  ..._infoStrips(route),
                  // Przyciski **pod** kartą, w tej samej kolumnie, a nie na
                  // sztywnej wysokości: karta rośnie razem ze zdaniem („na
                  // rondzie 2. zjazd, w Bohaterów Warszawy” to trzy linie
                  // plus „Potem”) i przypięte przyciski nachodziły na nią
                  // na dużych telefonach. Pusta przestrzeń wiersza nie łapie
                  // dotyku, więc mapa między przyciskami dalej się przesuwa.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                        MotoSpace.md, MotoSpace.md, MotoSpace.md, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _driverButtons(context, zoom: !phone),
                        const Spacer(),
                        _ViewModeButton(mode: _mode, onTap: _cycleMode),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: MotoSpace.lg,
          bottom: 112,
          child: _recenterButton(context),
        ),
        Positioned(left: 0, right: 0, bottom: 0, child: _bottomBar()),
      ],
    );
  }

  /// Układ poziomy: panel z danymi po lewej, mapa w reszcie szerokości.
  ///
  /// Na nawigacji 800×480 (320 dp wysokości) karta manewru nad mapą i pasek
  /// pod nią zostawiały mapie pas na kilka centymetrów. Ekran jest szeroki,
  /// więc dane idą w bok: wzrok i tak przeskakuje z drogi na ekran
  /// w poziomie, a mapa zachowuje całą wysokość.
  ///
  /// Panel po lewej, przyciski po prawej stronie mapy — ruchome elementy
  /// bliżej prawej ręki, która nie trzyma sprzęgła. Panel przewija się
  /// w górnej części (przy powiększonej czcionce karta potrafi urosnąć),
  /// ale prędkość, „Koniec” i atrybucja są przypięte do dołu.
  Widget _landscape(BuildContext context, core.Route route) {
    final size = MediaQuery.sizeOf(context);
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          key: const ValueKey('navPanel'),
          width: MotoLayout.panelExtent(context),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface,
              boxShadow: [
                BoxShadow(
                  blurRadius: 16,
                  offset: const Offset(2, 0),
                  color: context.tokens.markerShadow.withValues(alpha: 0.18),
                ),
              ],
            ),
            child: SafeArea(
              right: false,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: ListenableBuilder(
                        listenable: _mapListenables,
                        builder: (context, _) => Column(
                          children: [
                            ..._infoStrips(route, compact: true),
                            const SizedBox(height: MotoSpace.sm),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _bottomBar(panel: true),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          // Mapa za panelem w kolejności rysowania nie ma znaczenia — nie
          // zachodzą na siebie. Clip, bo izometria rysuje z zapasem i bez
          // niego wylewałaby się pod panel.
          child: ClipRect(
            child: Stack(
              children: [
                Positioned.fill(child: _mapViewport(context, route)),
                Positioned(
                  top: 0,
                  right: 0,
                  child: SafeArea(
                    left: false,
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.all(MotoSpace.md),
                      child: Column(
                        children: [
                          _ViewModeButton(mode: _mode, onTap: _cycleMode),
                          const SizedBox(height: MotoSpace.md),
                          // Zoom z przycisku tylko tam, gdzie kolumna
                          // zmieści go w pionie — na 320 dp już nie.
                          _driverButtons(context, zoom: size.height >= 400),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  key: const ValueKey('navRecenterSlot'),
                  left: MotoSpace.lg,
                  bottom: MotoSpace.lg + MediaQuery.paddingOf(context).bottom,
                  child: _recenterButton(context),
                ),
              ],
            ),
          ),
        ),
      ],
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

/// Karta manewru: co robić, za ile i co zaraz potem.
///
/// Jedyna rzecz, na którą wolno zerknąć w ruchu — więc jest jedna, a nie dwa
/// osobne pasy. „Potem” zeszło do drugiej linii tej samej karty: wcześniej
/// był to pełnowymiarowy pas przez cały ekran za jedną liczbę.
///
/// Karta pływa nad mapą i zmienia się przejściem, a nie skokiem: podmiana
/// treści w kącie oka czyta się jak zdarzenie na drodze.
class _KartaManewru extends StatelessWidget {
  const _KartaManewru({
    required this.state,
    required this.route,
    required this.rerouting,
    this.suppressAlarm = false,
    this.speedLimitKmh,
    this.canSkip = false,
    this.onSkip,
    this.compact = false,
  });

  final core.NavigationState? state;
  final core.Route route;
  final bool rerouting;

  /// Karta w panelu bocznym układu poziomego: ten sam układ, mniejsze
  /// stopnie pisma i glif, bo panel ma ~260–380 dp szerokości.
  final bool compact;

  /// Gdy jest juz baner bledu (np. brak regionu), nie duplikujemy alarmu
  /// „Zjechales z trasy" tym samym czerwonym pasem.
  final bool suppressAlarm;
  final int? speedLimitKmh;
  final bool canSkip;
  final VoidCallback? onSkip;

  /// Manewr po tym, który jest na karcie.
  ///
  /// `NavigationState` niesie tylko najbliższy manewr, ale instrukcje mają
  /// `pointIndex`, więc kolejny wyszukuje się w trasie bez ruszania rdzenia.
  core.Instruction? get _potem {
    final current = state?.nextManeuver;
    if (current == null) return null;
    final list = route.instructions;
    for (var i = 0; i < list.length - 1; i++) {
      if (list[i].pointIndex == current.pointIndex) return list[i + 1];
    }
    return null;
  }

  /// Zdanie manewru w karcie kompaktowej: dwie linie i wielokropek.
  /// Trzecia linia w panelu to już „potem” wypchnięte poza ekran.
  Widget _headline(BuildContext context, String headline, Color foreground) =>
      AnimatedSwitcher(
        duration: MotoMotion.normal,
        child: Text(
          headline,
          key: ValueKey(headline),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context)
              .textTheme
              .titleLarge
              ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maneuver = state?.nextManeuver;
    final arrived = state?.arrived ?? false;
    // Zjazd z trasy i przeliczanie to stany awaryjne — mają krzyczeć kolorem,
    // a nie tylko podmienić zdanie w tym samym miejscu.
    final alarm =
        !suppressAlarm && (rerouting || (state?.offRoute ?? false));

    final l = AppLocalizations.of(context);
    final maneuvers = Phrases.of(context).maneuvers;
    final String headline;
    final IconData icon;
    if (rerouting) {
      headline = l.navRerouting;
      icon = Icons.autorenew;
    } else if (arrived) {
      headline = maneuvers.arrived;
      icon = Icons.flag;
    } else if (!suppressAlarm && (state?.offRoute ?? false)) {
      headline = maneuvers.offRoute;
      icon = Icons.error_outline;
    } else if (maneuver != null) {
      headline = maneuvers.maneuver(maneuver);
      icon = _maneuverIcon(maneuver.sign);
    } else {
      headline = l.navWaitingForSignal;
      icon = Icons.gps_not_fixed;
    }

    final background = alarm ? scheme.errorContainer : scheme.primaryContainer;
    final foreground =
        alarm ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    final distance = state?.distanceToManeuverM;
    final next = _potem;
    final toCurrent = state?.distanceToManeuverM;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
          MotoSpace.sm, MotoSpace.sm, MotoSpace.sm, 0),
      child: AnimatedContainer(
        duration: MotoMotion.normal,
        curve: MotoMotion.curve,
        decoration: BoxDecoration(
          color: background,
          borderRadius: MotoRadius.lg,
          boxShadow: [
            BoxShadow(
              blurRadius: 12,
              offset: const Offset(0, 4),
              color: context.tokens.markerShadow.withValues(alpha: 0.3),
            ),
          ],
        ),
        padding: EdgeInsets.symmetric(
            horizontal: compact ? MotoSpace.md : MotoSpace.lg,
            vertical: MotoSpace.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (compact)
              // Panel ma ~260–380 dp: glif, tarcza i zdanie w jednym rzędzie
              // zostawiały zdaniu ~150 dp i „na rondzie 3. zjazd,
              // w Przedborską” szło w cztery linie, spychając „potem” pod
              // dolny pasek. Tu dystans stoi obok glifu, a zdanie pod nimi
              // na całą szerokość, najwyżej w dwóch liniach. Tarcza
              // ograniczenia przeszła do dolnego paska, obok prędkości.
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AnimatedSwitcher(
                        duration: MotoMotion.normal,
                        child: Icon(icon,
                            key: ValueKey(icon), size: 56, color: foreground),
                      ),
                      const SizedBox(width: MotoSpace.md),
                      if (distance != null && !arrived && !alarm)
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              maneuvers.distance(distance),
                              maxLines: 1,
                              style: Theme.of(context)
                                  .textTheme
                                  .displaySmall
                                  ?.copyWith(
                                      color: foreground,
                                      fontWeight: FontWeight.bold),
                            ),
                          ),
                        )
                      else
                        Expanded(child: _headline(context, headline, foreground)),
                    ],
                  ),
                  if (distance != null && !arrived && !alarm) ...[
                    const SizedBox(height: MotoSpace.xs),
                    _headline(context, headline, foreground),
                  ],
                ],
              )
            else
            Row(
              children: [
                AnimatedSwitcher(
                  duration: MotoMotion.normal,
                  child: Icon(icon,
                      key: ValueKey(icon), size: 68, color: foreground),
                ),
                if (speedLimitKmh != null && !alarm) ...[
                  const SizedBox(width: MotoSpace.sm),
                  SpeedLimitSign(kmh: speedLimitKmh!, size: 52),
                ],
                const SizedBox(width: MotoSpace.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (distance != null && !arrived && !alarm)
                        Text(
                          maneuvers.distance(distance),
                          style: Theme.of(context)
                              .textTheme
                              .displaySmall
                              ?.copyWith(color: foreground),
                        ),
                      AnimatedSwitcher(
                        duration: MotoMotion.normal,
                        child: Text(
                          headline,
                          key: ValueKey(headline),
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(color: foreground),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // „Potem” tylko wtedy, gdy jest czym: przy pustej wartości
            // druga linia zabierałaby wysokość za nic.
            if (canSkip && onSkip != null && !arrived && !alarm) ...[
              const SizedBox(height: MotoSpace.sm),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onSkip,
                  icon: const Icon(Icons.skip_next),
                  label: Text(l.navSkipPoint),
                ),
              ),
            ],
            if (next != null && toCurrent != null && !arrived && !alarm) ...[
              const SizedBox(height: MotoSpace.sm),
              Divider(height: 1, color: foreground.withValues(alpha: 0.2)),
              const SizedBox(height: MotoSpace.sm),
              Row(
                children: [
                  Text(
                    'potem',
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(color: foreground),
                  ),
                  const SizedBox(width: MotoSpace.md),
                  Icon(_maneuverIcon(next.sign), size: 28, color: foreground),
                  const SizedBox(width: MotoSpace.sm),
                  Expanded(
                    child: Text(
                      // GraphHopper daje w `distance` odcinek OD tej instrukcji
                      // DO nastepnej, wiec do kolejnego manewru jest tyle, co
                      // do biezacego, plus ten odcinek.
                      l.navThen(maneuvers.distance(
                          toCurrent + state!.nextManeuver!.distanceM)),
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: foreground),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Błąd nie może wsuwać się w kolumnę i przesuwać mapy w dół —
/// skok układu w ruchu jest gorszy niż sam błąd.
class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, this.compact = false});

  final String message;

  /// W panelu bocznym baner nie może zabierać karcie manewru połowy
  /// wysokości: mniejsze marginesy i najwyżej dwie linie.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      elevation: 4,
      child: Padding(
        padding: compact
            ? const EdgeInsets.fromLTRB(12, 4, 4, 4)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.warning_amber, color: scheme.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                maxLines: compact ? 2 : null,
                overflow: compact ? TextOverflow.ellipsis : null,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(AppLocalizations.of(context).navEnd),
            ),
          ],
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
    this.attribution,
    this.panel = false,
    this.speedLimitKmh,
  });

  final core.NavigationState? state;
  final DevicePosition? position;
  final NavigationController controller;

  /// Dół panelu bocznego w układzie poziomym, a nie arkusz na dole ekranu:
  /// bez zaokrąglenia i cienia do góry, a liczby ściskają się do szerokości
  /// panelu zamiast zawijać się w dwie linie.
  final bool panel;

  /// Ograniczenie prędkości — tylko w panelu, gdzie stoi obok prędkości
  /// (w pionie zostaje w karcie manewru). Porównanie dwóch liczb obok
  /// siebie jest szybsze niż szukanie tarczy po drugiej stronie ekranu.
  final int? speedLimitKmh;

  /// Atrybucja OSM jest wymogiem ODbL — musi być widoczna zawsze, gdy widać
  /// mapę, także w trakcie jazdy. Siedzi w pasku, a nie jako plakietka na
  /// mapie: plakietka przy dolnej krawędzi chowała się pod tym paskiem.
  final String? attribution;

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
    final l = AppLocalizations.of(context);
    final end = controller.route.points.last;
    final now = DateTime.now();
    final darkness =
        s == null || !core.SolarClock.arrivesAfterDark(end, now, s.remainingS)
            ? null
            : Phrases.of(context)
                .messages
                .darkness(core.SolarClock.sunsetLocal(end, now));

    // W panelu kolumna ma ~80 dp: „128.4 km” w `headlineSmall` zawinęłoby
    // się w dwie linie i przesunęło prędkość. Ściśnięcie czyta się lepiej.
    Widget stat(String value, String label) {
      final block = StatBlock(value: value, label: label);
      return Expanded(
        child: panel
            // Odstęp z prawej, bo ściśnięte kolumny stykały się cyframi
            // („32.8 km53 min”).
            ? Padding(
                padding: const EdgeInsets.only(right: MotoSpace.md),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: block,
                ),
              )
            : block,
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: panel ? null : MotoRadius.sheet,
        boxShadow: [
          if (!panel)
            BoxShadow(
              blurRadius: 16,
              offset: const Offset(0, -2),
              color: context.tokens.markerShadow.withValues(alpha: 0.18),
            ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            panel ? MotoSpace.md : MotoSpace.lg,
            panel ? MotoSpace.sm : MotoSpace.md,
            MotoSpace.sm,
            MotoSpace.sm + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (darkness != null) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: MotoSpace.sm),
                child: Row(
                  children: [
                    Icon(Icons.nightlight_round,
                        size: 18, color: Theme.of(context).colorScheme.error),
                    const SizedBox(width: MotoSpace.sm),
                    Expanded(
                      child: Text(
                        darkness,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            // Trzy równe kolumny, a nie `spaceBetween` po naturalnych
            // szerokościach: przy „12:45", „128.4 km" i „2 h 15 min" naraz
            // trójka nie mieściła się na 375 pt i pasek się rozjeżdżał.
            // Równy podział trzyma też cyfry w tych samych miejscach,
            // zamiast przesuwać je przy każdej zmianie liczby.
            Row(
              children: [
                stat(s == null ? '—' : _eta(s.remainingS), l.navEta),
                stat(
                  s == null
                      ? '—'
                      : '${(s.remainingM / 1000).toStringAsFixed(1)} km',
                  l.navRemaining,
                ),
                stat(s == null ? '—' : _duration(s.remainingS), l.navTime),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Prędkość większa niż reszta: to jedyna liczba, którą
                // czyta się bez podpisu.
                //
                // `Flexible` + `scaleDown`, bo przy podkręconej czcionce
                // systemowej sama prędkość wypychała przycisk końca trasy
                // poza ekran. Ustępuje więc prędkość — zmniejszona nadal
                // jest największą liczbą w pasku, a przycisk musi zostać
                // w całości, bo się w niego celuje w rękawicy.
                Flexible(
                  child: AnimatedSwitcher(
                    duration: MotoMotion.fast,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        speedKmh == null ? '— km/h' : '$speedKmh km/h',
                        key: ValueKey(speedKmh),
                        maxLines: 1,
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
                if (panel && speedLimitKmh != null) ...[
                  const SizedBox(width: MotoSpace.sm),
                  SpeedLimitSign(kmh: speedLimitKmh!, size: 44),
                  const Spacer(),
                ],
                const _EndButton(),
              ],
            ),
            if (attribution != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  attribution!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                ),
              ),
          ],
        ),
      ),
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
            SnackBar(
              content: Text(AppLocalizations.of(context).navHoldToEnd),
              duration: const Duration(seconds: 2),
            ),
          );
        },
        icon: const Icon(Icons.close),
        label: Text(AppLocalizations.of(context).navFinish),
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
      message: AppLocalizations.of(context).navViewTooltip(mode.description(AppLocalizations.of(context))),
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
        boxShadow: [BoxShadow(blurRadius: 4, color: context.tokens.markerShadow)],
      ),
      child: Icon(Icons.sports_score, size: 18, color: scheme.primary),
    );
  }
}


/// Co się dzieje w grupie, w pasie pod ostrzeżeniami.
///
/// Pas, a nie SnackBar: SnackBar zakrywa dolny pasek z prędkością i dystansem,
/// a zamknięcie go w rękawicy jest niewykonalne. I nie baner na stałe — to
/// jest zdarzenie („Kuba odpadł od grupy"), a nie właściwość trasy, więc po
/// [_widoczneS] samo znika. Trwałe podsumowanie stoi na ekranie Grupy.
class _GroupStrip extends StatelessWidget {
  const _GroupStrip({required this.group});

  final GroupController group;

  static const _widoczneS = 20;

  @override
  Widget build(BuildContext context) {
    final alerts = group.recentAlerts;
    if (alerts.isEmpty) return const SizedBox.shrink();
    final swiezy = alerts.first;
    if (DateTime.now().difference(swiezy.at).inSeconds > _widoczneS) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.secondaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(
            switch (swiezy.alert.kind) {
              core.GroupAlertKind.dropped => Icons.person_off_outlined,
              core.GroupAlertKind.stopped => Icons.pause_circle_outline,
              core.GroupAlertKind.silent => Icons.signal_cellular_off,
            },
            size: 28,
            color: scheme.onSecondaryContainer,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              Phrases.of(context).status.groupAlert(swiezy.alert),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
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
    final phrases = Phrases.of(context);
    final label = phrases.hazards.label(hazard.kind);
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
            phrases.maneuvers.distance(distance),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: scheme.onTertiaryContainer,
                  fontWeight: FontWeight.bold,
                ),
          ),
          if (hazard.maxspeedKmh != null) ...[
            const SizedBox(width: 12),
            SpeedLimitSign(kmh: hazard.maxspeedKmh!),
          ],
        ],
      ),
    );
  }
}


