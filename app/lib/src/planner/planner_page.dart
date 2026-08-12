import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as fm;
import 'package:moto_core/moto_core.dart' as core;

import '../data/instance_config.dart';
import '../map/map_style.dart';
import '../navigation/navigation_controller.dart';
import '../navigation/navigation_page.dart';
import '../navigation/position_source.dart';
import '../navigation/tts_speaker.dart';
import 'planner_model.dart';
import 'route_export.dart';
import 'sheets.dart';

/// Ekran planowania: mapa, punkty, profil, wynik.
///
/// Układ jest nakładkowy, nie kanapkowy: mapa zajmuje cały ekran, a nad nią
/// pływają karta podsumowania (góra), przyciski mapy (prawa krawędź) i pasek
/// akcji (dół). Ustawienia siedzą w arkuszach otwieranych z pigułek —
/// wcześniej wszystkie naraz zabierały mapie prawie połowę wysokości.
class PlannerPage extends StatefulWidget {
  const PlannerPage({
    super.key,
    required this.model,
    required this.instance,
    this.onOpenSettings,
    this.onOpenAi,
    this.mapStyle,
    this.curvyStyle,
    this.curvyMap = false,
    this.onCurvyMap,
    this.offlineRegions = const [],
    this.onOpenRegions,
    this.onOpenOfflineRouting,
    this.hazards = const [],
    this.hazardAttribution,
    this.geocoder,
    this.enforcementWarnings = true,
    this.onEnforcementWarnings,
    this.positions = const LocationManagerPositionSource(),
    this.export = const RouteExport(),
    this.incomingLinks,
  });

  final PlannerModel model;
  final InstanceConfig instance;
  final VoidCallback? onOpenSettings;

  /// Wejście do ustawień warstwy AI. `null`, gdy nie ma czego ustawiać
  /// (instancja bez proxy i bez wpisanego adresu).
  final VoidCallback? onOpenAi;

  /// Warstwa kafli. `null`, dopóki instancja ich nie udostępni albo
  /// zanim się wczytają — mapa działa wtedy bez tła, zamiast nie działać wcale.
  final MapStyle? mapStyle;

  /// Nakładka „mapa krętości” — kręte odcinki pokolorowane wg krętości.
  /// `null`, gdy instancja nie wystawia zdolności `curvy_map`; przełącznik
  /// pojawia się tylko wtedy, gdy jest co włączyć.
  final MapStyle? curvyStyle;

  /// Czy nakładka jest włączona. Stan trzyma [SettingsStore], bo ma
  /// przeżyć zamknięcie aplikacji.
  final bool curvyMap;
  final ValueChanged<bool>? onCurvyMap;

  /// Regiony pobrane na telefon. Po policzeniu trasy sprawdzamy, czy się
  /// w nich mieści — komunikat ma paść **przed** wyjazdem, a nie w chwili
  /// utraty zasięgu (ARCHITECTURE.md → „Dane": komunikat, nie cichy błąd).
  final List<core.OfflineRegion> offlineRegions;

  /// Wejście do ekranu regionów. `null`, gdy katalog danych jest
  /// niedostępny — wtedy trybu offline po prostu nie ma.
  final VoidCallback? onOpenRegions;

  /// Ekran routingu bez zasiegu: tryb i lista roznic wobec instancji.
  final VoidCallback? onOpenOfflineRouting;

  /// Warstwa ostrzeżeń z instancji: fotoradary i miejsca podwyższonego
  /// ryzyka. Pusta, gdy instancja ich nie wystawia.
  final List<core.Hazard> hazards;

  /// Atrybucja warstwy — inna niż mapy, bo inne źródła (OSM + GITD).
  final String? hazardAttribution;

  /// Wyszukiwarka celu. `null`, gdy instancja nie ma geokodera — pasek
  /// wyszukiwania mówi wtedy wprost, że go nie ma, zamiast udawać martwe pole.
  final core.Geocoder? geocoder;

  /// Czy pokazywać ostrzeżenia o kontroli prędkości. Reszta ostrzeżeń
  /// (przejazdy kolejowe, ostre zakręty) nie podlega temu przełącznikowi.
  final bool enforcementWarnings;
  final ValueChanged<bool>? onEnforcementWarnings;

  /// Wstrzykiwane, żeby testy nie sięgały po GPS.
  final PositionSource positions;

  /// Zapis i podanie trasy dalej. Wstrzykiwane z tego samego powodu —
  /// arkusz „Udostępnij” ma się dać przetestować bez systemowego okna.
  final RouteExport export;

  /// Trasy przychodzące linkiem z systemu. `null`, gdy aplikacja nie ma
  /// skąd ich brać — wtedy zostaje wklejanie ręczne spod zębatki.
  final Stream<String>? incomingLinks;

  @override
  State<PlannerPage> createState() => _PlannerPageState();
}

class _PlannerPageState extends State<PlannerPage> {
  final MapController _map = MapController();

  RouteExport get _export => widget.export;

  /// Kafle wczytuja sie asynchronicznie, wiec przy pierwszej klatce zasiegu
  /// jeszcze nie ma. Kadr trzeba dopasowac dopiero, gdy dojedzie — i tylko raz,
  /// zeby nie odbierac uzytkownikowi mapy przy kazdym przebudowaniu.
  bool _fittedToCoverage = false;

  /// `MapController.camera` rzuca, zanim mapa sie zbuduje.
  bool _mapReady = false;

  /// Ostatnia znana pozycja z odbiornika. Rysujemy ją na mapie i bierzemy
  /// jako start pętli — „gdzieś ze środka ekranu” to nie jest miejsce,
  /// z którego ktokolwiek wyjeżdża.
  core.LatLng? _here;
  bool _locating = false;

  PlannerModel get model => widget.model;

  /// Nakładka jest widoczna tylko wtedy, gdy jest co pokazać. Włączony
  /// przełącznik z instancją bez kafli krętości nie rysuje pustki.
  bool get _curvyOn => widget.curvyMap && widget.curvyStyle != null;

  StreamSubscription<String>? _linkSub;

  /// Karta z opisem od warstwy AI bywa zamknięta ręcznie — bo zasłania
  /// mapę, a przeczytać wystarczy raz. Kolejne planowanie ją przywraca.
  bool _aiCardClosed = false;

  bool get _aiCard =>
      !_aiCardClosed &&
      (model.route?.description != null || model.aiNotes.isNotEmpty);

  @override
  void initState() {
    super.initState();
    model.addListener(_onModelChanged);
    _linkSub = widget.incomingLinks?.listen(openSharedLink);
  }

  @override
  void didUpdateWidget(PlannerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Warstwa dojeżdża po starcie, a przełącznik ostrzeżeń zmienia to,
    // co wolno pokazać - jedno i drugie wymaga przeliczenia.
    if (!identical(oldWidget.hazards, widget.hazards) ||
        oldWidget.enforcementWarnings != widget.enforcementWarnings) {
      _hazardsComputedFor = null;
      _recomputeHazards();
    }
    if (widget.mapStyle != null && oldWidget.mapStyle == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitCoverage());
    }
  }

  @override
  void dispose() {
    model.removeListener(_onModelChanged);
    _linkSub?.cancel();
    super.dispose();
  }

  /// Ustawia kadr na obszar, dla ktorego instancja ma dane.
  void _fitCoverage() {
    final coverage = widget.mapStyle?.coverage;
    if (coverage == null || _fittedToCoverage || !mounted) return;
    if (model.waypoints.isNotEmpty) return; // uzytkownik juz cos robi
    _fittedToCoverage = true;
    _map.fitCamera(
      CameraFit.bounds(bounds: coverage, padding: const EdgeInsets.all(24)),
    );
  }

  /// Kasowanie punktu tapnieciem — z cofnieciem, bo tapniecie w rekawicy
  /// zdarza sie przypadkiem, a odtworzenie punktu z pamieci juz nie.
  void _removeWaypoint(int index) {
    final removed = model.waypoints[index].position;
    model.removeWaypoint(index);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Usunięto punkt ${index + 1}'),
        action: SnackBarAction(
          label: 'Cofnij',
          onPressed: () => model.insertWaypoint(index, removed),
        ),
      ));
  }

  void _onModelChanged() {
    if (!mounted) return;
    _recomputeHazards();
    setState(() {});
  }

  /// Ostrzeżenia, które wolno pokazać. Wyłączenie dotyczy wyłącznie
  /// kontroli prędkości — przejazd kolejowy jest zagrożeniem niezależnie
  /// od tego, co mówi prawo o ostrzeganiu przed fotoradarami.
  List<core.Hazard> get _allowedHazards => widget.enforcementWarnings
      ? widget.hazards
      : [for (final h in widget.hazards) if (!h.kind.isEnforcement) h];

  /// Ostrzeżenia leżące na policzonej trasie. Bez trasy nie rysujemy nic:
  /// warstwa regionu to setki punktów i mapa zamieniłaby się w choinkę.
  ///
  /// Wynik jest **pamiętany**, bo przypięcie tysiąca punktów do trasy
  /// o kilku tysiącach wierzchołków to robota na miliony działań. Liczona
  /// w każdej klatce potrafiła zawiesić aplikację (ANR na emulatorze).
  List<core.Hazard> _routeHazards = const [];
  core.Route? _hazardsComputedFor;
  bool _hazardsComputedWithEnforcement = true;

  void _recomputeHazards() {
    final route = model.route;
    if (route == null) {
      _hazardsComputedFor = null;
      _routeHazards = const [];
      return;
    }
    if (identical(route, _hazardsComputedFor) &&
        _hazardsComputedWithEnforcement == widget.enforcementWarnings) {
      return;
    }
    _hazardsComputedFor = route;
    _hazardsComputedWithEnforcement = widget.enforcementWarnings;
    _routeHazards = [
      for (final h in core.hazardsAlongRoute(route, _allowedHazards)) h.hazard,
    ];
  }

  fm.LatLng _toMap(core.LatLng p) => fm.LatLng(p.lat, p.lon);
  core.LatLng _toCore(fm.LatLng p) => core.LatLng(p.latitude, p.longitude);

  void _fitRoute(core.Route route) {
    if (route.points.isEmpty) return;
    _map.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(route.points.map(_toMap).toList()),
      // Karta u góry i pasek u dołu zasłaniają mapę, więc symetryczny
      // margines wypychałby trasę pod nakładki.
      padding: const EdgeInsets.fromLTRB(32, 180, 32, 160),
    ));
  }

  Future<void> _calculate() async {
    final ok = await model.calculate();
    if (!mounted) return;
    final route = model.route;
    if (ok && route != null) {
      _fitRoute(route);
      _warnAboutCoverage(route);
    }
    // Bledu nie pokazujemy SnackBarem: siedzi w pasku akcji, przy przycisku,
    // ktorego dotyczy, i nie znika po trzech sekundach.
  }

  /// Pozycja z odbiornika, bez zawieszania UI w nieskończoność.
  /// Brak zgody albo brak fixa to normalny stan, nie awaria.
  Future<core.LatLng?> _fix({Duration timeout = const Duration(seconds: 8)}) async {
    if (!await widget.positions.ensurePermission()) return null;
    try {
      final p = await widget.positions.positions().first.timeout(timeout);
      return p.position;
    } on Object catch (_) {
      return null;
    }
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final fix = await _fix();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _here = fix;
    });
    if (fix == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('Brak pozycji — sprawdź zgodę na lokalizację i GPS.'),
        ));
      return;
    }
    if (_mapReady) _map.move(_toMap(fix), 13);
  }

  /// Wyszukanie celu. Wybrane miejsce ląduje jako kolejny punkt trasy —
  /// tak samo, jakby użytkownik dotknął mapy, tylko celniej.
  Future<void> _search() async {
    final geocoder = widget.geocoder;
    if (geocoder == null) return;
    final place = await showSearchSheet(
      context,
      geocoder: geocoder,
      near: _here ?? (_mapReady ? _toCore(_map.camera.center) : null),
    );
    if (place == null || !mounted) return;
    model.addWaypoint(place.position, name: place.label);
    if (_mapReady) _map.move(_toMap(place.position), 13);
  }

  void _zoom(double delta) {
    if (!_mapReady) return;
    final camera = _map.camera;
    _map.move(camera.center, (camera.zoom + delta).clamp(3.0, 18.0));
  }

  /// Pętla w stylu „wyjeżdżam sprzed domu i wracam pod dom”. Start bierzemy
  /// z GPS-u, a gdy go nie ma — z pierwszego postawionego punktu. Środek
  /// ekranu jest ostatecznością i wtedy trzeba to napisać wprost.
  Future<void> _planLoop() async {
    final waypoints = model.waypoints;
    final fallback = waypoints.isNotEmpty
        ? (waypoints.first.position, 'pierwszy punkt')
        : (_mapReady ? (_toCore(_map.camera.center), 'środek mapy') : null);
    final source = _here != null ? (_here!, 'Twoja lokalizacja') : fallback;
    if (source == null) return;

    final km = await showLoopSheet(
      context,
      startLabel: source.$2,
      profileLabel: model.profile.label,
    );
    if (km == null || !mounted) return;
    final ok = await model.planLoop(start: source.$1, distanceM: km * 1000);
    if (!mounted) return;
    final route = model.route;
    if (ok && route != null) {
      _fitRoute(route);
      _warnAboutCoverage(route);
    }
    final warning = model.loopWarning;
    if (ok && warning != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(warning),
          duration: const Duration(seconds: 6),
        ));
    }
  }

  /// Przełączenie wariantu pętli. Warianty są policzone, więc zmiana jest
  /// natychmiastowa — kadr dopasowujemy, bo druga pętla bywa w innym
  /// miejscu niż pierwsza.
  void _selectLoopVariant(int index) {
    model.selectLoopVariant(index);
    final route = model.route;
    if (route != null) _fitRoute(route);
  }

  /// Trasa wychodząca poza pobrane regiony. Bez zasięgu skończy się na
  /// białej mapie, więc lepiej powiedzieć to teraz, przy komputerze albo
  /// przy kawie, niż na drodze.
  void _warnAboutCoverage(core.Route route) {
    if (widget.offlineRegions.isEmpty) return;
    final result =
        const core.RegionCoverage().check(route.points, widget.offlineRegions);
    final message = result.message;
    if (message == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 8),
        action: widget.onOpenRegions == null
            ? null
            : SnackBarAction(
                label: 'Regiony',
                onPressed: widget.onOpenRegions!,
              ),
      ));
  }

  /// Przeliczenie w trakcie jazdy: od bieżącej pozycji do mety, przez
  /// te punkty pośrednie, których jeszcze nie minęliśmy.
  Future<core.Route?> _reroute(core.LatLng from) async {
    final remaining = model.waypoints.length <= 2
        ? [model.waypoints.last]
        : model.waypoints.sublist(1);
    return model.routing.route(
      [core.Waypoint(from, kind: core.WaypointKind.start), ...remaining],
      model.effectiveProfile,
      tuning: model.tuning,
    );
  }

  Future<void> _startNavigation() async {
    final route = model.route;
    if (route == null) return;
    final controller = NavigationController(
      route: route,
      positions: widget.positions,
      speaker: TtsSpeaker(),
      onReroute: _reroute,
      hazards: _allowedHazards,
    );
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => NavigationPage(
        controller: controller,
        mapStyle: widget.mapStyle,
        attribution: widget.instance.attribution,
      ),
    ));
    controller.dispose();
  }

  /// Planowanie zdaniem.
  ///
  /// Punktem odniesienia jest pozycja z odbiornika, a gdy jej nie ma —
  /// środek mapy. „Z Kielc” i tak rozstrzyga geokoder; pozycja odpowiada
  /// na „gdzieś tu w okolicy”.
  Future<void> _planWithAi() async {
    final controller = TextEditingController();
    final prompt = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Zaplanuj zdaniem'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 3,
              minLines: 2,
              decoration: const InputDecoration(
                hintText: 'Kręta pętla 200 km z Kielc, zamki po drodze, '
                    'bez ekspresówek',
              ),
              onSubmitted: (v) => Navigator.of(context).pop(v),
            ),
            const SizedBox(height: 12),
            Text(
              'Współrzędne biorą się z bazy instancji, trasę liczy silnik. '
              'Model układa tylko zamówienie i opis.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Planuj'),
          ),
        ],
      ),
    );
    if (prompt == null || prompt.trim().isEmpty || !mounted) return;

    final near = _here ?? (_mapReady ? _toCore(_map.camera.center) : null);
    if (near == null) return;
    setState(() => _aiCardClosed = false);
    final ok = await model.planFromPrompt(prompt.trim(), near: near);
    if (!mounted) return;
    final route = model.route;
    if (ok && route != null) {
      _fitRoute(route);
      _warnAboutCoverage(route);
    }
  }

  /// Arkusz „Udostępnij”: plik albo link.
  ///
  /// Dwie drogi, bo służą do czego innego. GPX jedzie do nawigacji, którą
  /// kolega ma na kierownicy (i zamraża geometrię). Link przenosi **plan**,
  /// więc odbiorca policzy go na swojej instancji i swoim profilu — i waży
  /// tyle, co wiadomość tekstowa.
  Future<void> _share() async {
    final route = model.route;
    if (route == null) return;
    final choice = await showModalBottomSheet<_ShareKind>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('Link do trasy'),
              subtitle: const Text(
                  'Punkty i ustawienia. Odbiorca liczy trasę u siebie.'),
              onTap: () => Navigator.of(context).pop(_ShareKind.link),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Plik GPX'),
              subtitle: const Text(
                  'Gotowa geometria dla innej nawigacji i komputera pokładowego.'),
              onTap: () => Navigator.of(context).pop(_ShareKind.gpx),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    if (choice == _ShareKind.gpx) {
      await _export.share(route, waypoints: model.waypoints);
      return;
    }
    final plan = model.toSharedPlan();
    if (plan == null) return;
    await _export.shareLink(plan);
  }

  /// Otwarcie linku wklejonego z czatu.
  ///
  /// Osobne wejście, bo link nie zawsze przychodzi jako link: bywa
  /// przepisany ze zrzutu ekranu albo wklejony z wiadomości razem
  /// z „jedziemy w sobotę”. Parser przyjmuje jedno i drugie.
  Future<void> _openLinkDialog() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Otwórz link z trasą'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(
            hintText: 'Wklej link albo całą wiadomość',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Otwórz'),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    openSharedLink(text);
  }

  /// Wczytuje plan z linku i pokazuje go na mapie. Trasy **nie liczy** —
  /// link potrafi przyjść w tunelu, a punkty na mapie są warte więcej niż
  /// komunikat o zerwanej sieci.
  void openSharedLink(String text) {
    final plan = core.SharedPlan.tryParse(text);
    if (plan == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('To nie jest link z trasą.'),
      ));
      return;
    }
    model.applySharedPlan(plan);
    if (_mapReady && plan.waypoints.isNotEmpty) {
      _map.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(plan.waypoints.map(_toMap).toList()),
        padding: const EdgeInsets.fromLTRB(32, 180, 32, 160),
      ));
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        plan.name == null
            ? 'Trasa z linku: ${plan.waypoints.length} pkt. Naciśnij „Przelicz”.'
            : '${plan.name}: ${plan.waypoints.length} pkt. Naciśnij „Przelicz”.',
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final route = model.route;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: _mapArea(route)),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: _TopPanel(
                model: model,
                instanceName: widget.instance.name,
                onOpenSettings: widget.onOpenSettings,
                onOpenRegions: widget.onOpenRegions,
                onOpenOfflineRouting: widget.onOpenOfflineRouting,
                onOpenLink: _openLinkDialog,
                onOpenAi: widget.onOpenAi,
                onPlanWithAi: model.canPlanWithAi ? _planWithAi : null,
                enforcementWarnings: widget.enforcementWarnings,
                onEnforcementWarnings:
                    widget.hazards.isEmpty ? null : widget.onEnforcementWarnings,
                hazardCount: _routeHazards.length,
                onOpenWaypoints: () => showWaypointSheet(context, model),
                onSearch: widget.geocoder == null ? null : _search,
                onOpenProfile: () => showProfileSheet(context, model),
                onOpenAvoid: () => showAvoidSheet(context, model),
                // Pętla nie wymaga już zdolności `round_trip` po stronie
                // silnika: LoopPlanner składa ją ze zwykłych zapytań
                // o trasę, a wbudowany algorytm jest tylko fallbackiem.
                onLoop: _planLoop,
              ),
            ),
          ),
          // Przyciski mapy przy prawej krawędzi, w zasięgu kciuka —
          // tak samo jak w aplikacjach, z których się tu wzorujemy.
          Positioned(
            right: 12,
            bottom: 0,
            top: 0,
            child: SafeArea(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MapButton(
                      icon: _locating ? Icons.hourglass_top : Icons.my_location,
                      tooltip: 'Pokaż moją pozycję',
                      onPressed: _locating ? null : _locate,
                    ),
                    const SizedBox(height: 10),
                    if (widget.curvyStyle != null) ...[
                      _MapButton(
                        icon: Icons.multiline_chart,
                        tooltip: _curvyOn
                            ? 'Ukryj mapę krętości'
                            : 'Pokaż mapę krętości',
                        selected: _curvyOn,
                        onPressed: () => widget.onCurvyMap?.call(!_curvyOn),
                      ),
                      const SizedBox(height: 10),
                    ],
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
                  ],
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (model.loopVariants.length > 1)
                  _LoopVariants(
                    variants: model.loopVariants,
                    selected: model.loopVariant,
                    onSelect: _selectLoopVariant,
                  ),
                if (_aiCard) _AiCard(
                  description: model.route?.description,
                  notes: model.aiNotes,
                  stops: model.aiStops,
                  onClose: () => setState(() => _aiCardClosed = true),
                ),
                if (_curvyOn) const _CurvyLegend(),
                _ActionBar(
                  model: model,
                  attribution: widget.instance.attribution,
                  onCalculate: _calculate,
                  onExport: route == null ? null : _share,
                  onNavigate: route == null ? null : _startNavigation,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapArea(core.Route? route) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            // Kadr z zasiegu danych instancji. Krakow zostaje tylko
            // jako awaryjny srodek, gdy instancja nie daje kafli.
            initialCameraFit: widget.mapStyle?.coverage == null
                ? null
                : CameraFit.bounds(
                    bounds: widget.mapStyle!.coverage!,
                    padding: const EdgeInsets.all(24),
                  ),
            initialCenter: const fm.LatLng(50.05, 19.94),
            initialZoom: 9,
            onTap: (_, point) => model.addWaypoint(_toCore(point)),
            // Gdy zasieg byl znany juz przy budowie, initialCameraFit
            // zrobil swoje. Gdy kafle dopiero leca - dopasowanie
            // przyjdzie z didUpdateWidget, wiec nie wolno go tu zablokowac.
            onMapReady: () {
              _mapReady = true;
              if (widget.mapStyle?.coverage != null) {
                _fittedToCoverage = true;
              }
            },
          ),
          children: [
            // Brak kafli nie blokuje planowania: trasa i punkty
            // rysują się tak samo, po prostu bez tła.
            if (widget.mapStyle != null) widget.mapStyle!.layer(),
            // Krętość idzie NAD mapą, ale POD trasą: warstwa ma pomagać
            // wybrać drogę, a nie zasłaniać tej już wybranej.
            if (_curvyOn) widget.curvyStyle!.layer(),
            if (route != null)
              PolylineLayer(
                polylines: [
                  // Obwódka pod linią trasy: na mapie z żółtymi drogami
                  // sama kreska w kolorze motywu gubi się przy każdym
                  // skrzyżowaniu.
                  Polyline(
                    points: route.points.map(_toMap).toList(),
                    strokeWidth: 9,
                    color: scheme.onSurface.withValues(alpha: 0.35),
                  ),
                  Polyline(
                    points: route.points.map(_toMap).toList(),
                    strokeWidth: 5,
                    color: scheme.primary,
                  ),
                ],
              ),
            MarkerLayer(markers: _markers(context)),
          ],
        ),
        if (model.busy)
          Positioned(
            top: 160,
            left: 0,
            right: 0,
            child: Center(child: _BusyChip(progress: model.loopProgress)),
          ),
      ],
    );
  }

  List<Marker> _markers(BuildContext context) {
    return [
      for (final hazard in _routeHazards)
        Marker(
          point: _toMap(hazard.position),
          width: 34,
          height: 34,
          child: _HazardPin(
            hazard: hazard,
            onTap: () => showHazardSheet(
              context,
              hazard,
              attribution: widget.hazardAttribution,
              onAddWaypoint: () => model.addWaypoint(
                hazard.position,
                name: const core.HazardText().label(hazard.kind),
              ),
            ),
          ),
        ),
      if (_here != null)
        Marker(
          point: _toMap(_here!),
          width: 24,
          height: 24,
          child: const _HereDot(),
        ),
      for (var i = 0; i < model.waypoints.length; i++)
        Marker(
          point: _toMap(model.waypoints[i].position),
          width: 44,
          height: 44,
          child: _WaypointPin(
            waypoint: model.waypoints[i],
            // Numer liczony od 1, tak jak w komunikatach rdzenia
            // („Punkt 2 lezy poza pobranym regionem").
            number: i + 1,
            onTap: () => _removeWaypoint(i),
          ),
        ),
    ];
  }
}

/// Górna karta: kto liczy, ile tego jest i czym się to steruje.
///
/// Trzy rzędy zamiast paska tytułu: nazwa instancji, podsumowanie trasy
/// (dotknięcie otwiera listę punktów) i pigułki ustawień. Pasek tytułu
/// zabierał tyle samo miejsca, a nie mówił nic poza nazwą.
class _TopPanel extends StatelessWidget {
  const _TopPanel({
    required this.model,
    required this.instanceName,
    required this.onOpenWaypoints,
    required this.onOpenProfile,
    required this.onOpenAvoid,
    this.onSearch,
    this.onOpenSettings,
    this.onOpenRegions,
    this.onOpenOfflineRouting,
    this.onOpenLink,
    this.onOpenAi,
    this.onPlanWithAi,
    this.onLoop,
    this.enforcementWarnings = true,
    this.onEnforcementWarnings,
    this.hazardCount = 0,
  });

  final PlannerModel model;
  final String instanceName;
  final VoidCallback onOpenWaypoints;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenAvoid;

  /// `null`, gdy instancja nie ma geokodera.
  final VoidCallback? onSearch;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenRegions;
  final VoidCallback? onOpenOfflineRouting;
  final VoidCallback? onOpenLink;
  final VoidCallback? onOpenAi;

  /// `null`, gdy warstwa AI jest wyłączona — wejścia po prostu nie ma,
  /// zamiast martwego przycisku.
  final VoidCallback? onPlanWithAi;
  final VoidCallback? onLoop;
  final bool enforcementWarnings;
  final ValueChanged<bool>? onEnforcementWarnings;

  /// Ile ostrzeżeń leży na policzonej trasie. Liczba jedzie do karty,
  /// bo „są fotoradary” to informacja do podjęcia przed wyjazdem.
  final int hazardCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final route = model.route;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            elevation: 4,
            color: scheme.surface,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.dns_outlined, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          instanceName,
                          style: Theme.of(context).textTheme.titleMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      _SettingsMenu(
                        enforcementWarnings: enforcementWarnings,
                        onEnforcementWarnings: onEnforcementWarnings,
                        onOpenInstance: onOpenSettings,
                        onOpenRegions: onOpenRegions,
                        onOpenOfflineRouting: onOpenOfflineRouting,
                        onOpenLink: onOpenLink,
                        onOpenAi: onOpenAi,
                      ),
                    ],
                  ),
                  _SearchBar(onTap: onSearch),
                  InkWell(
                    onTap: onOpenWaypoints,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.place_outlined, size: 20),
                          const SizedBox(width: 6),
                          Text(
                            '${model.waypoints.length}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: route == null
                                ? Text(
                                    'Trasa niepoliczona',
                                    style:
                                        Theme.of(context).textTheme.bodyMedium,
                                  )
                                : _RouteSummaryRow(
                                    route: route, loop: model.isLoop),
                          ),
                          if (hazardCount > 0) ...[
                            Icon(Icons.warning_amber,
                                size: 18, color: scheme.tertiary),
                            const SizedBox(width: 2),
                            Text('$hazardCount',
                                style: Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(width: 6),
                          ],
                          const Icon(Icons.expand_more, size: 20),
                        ],
                      ),
                    ),
                  ),
                  if (route?.source case final source?) _ZrodloTrasy(source: source),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _Pill(
                  icon: Icons.moving,
                  label: model.profile.label,
                  onTap: onOpenProfile,
                ),
                const SizedBox(width: 8),
                _Pill(
                  icon: Icons.block,
                  label: model.avoid.isEmpty
                      ? 'Unikaj'
                      : 'Unikaj (${model.avoid.count})',
                  active: model.avoid.isNotEmpty,
                  onTap: onOpenAvoid,
                ),
                if (onLoop != null) ...[
                  const SizedBox(width: 8),
                  _Pill(icon: Icons.loop, label: 'Pętla', onTap: onLoop!),
                ],
                if (onPlanWithAi != null) ...[
                  const SizedBox(width: 8),
                  _Pill(
                    icon: Icons.auto_awesome,
                    label: 'Zdaniem',
                    onTap: onPlanWithAi!,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pigułka ustawienia: nazwa tego, co jest ustawione teraz, a nie nazwa
/// kategorii. Widać stan bez otwierania panelu.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = active ? scheme.primary : scheme.surface;
    final foreground = active ? scheme.onPrimary : scheme.onSurface;
    return Material(
      elevation: 3,
      color: background,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 8),
              Text(label, style: TextStyle(color: foreground)),
              const SizedBox(width: 4),
              Icon(Icons.arrow_drop_down, size: 20, color: foreground),
            ],
          ),
        ),
      ),
    );
  }
}

/// Legenda nakładki „mapa krętości”.
///
/// Bez niej kolorowe kreski są ozdobą: nikt nie zgadnie, czy różowy
/// znaczy „kręte”, czy „zamknięte”. Progi biorą się z tej samej miary,
/// co encoded value `curvature` w GraphHopperze (beeline/długość),
/// więc warstwa i profile mówią o tym samym.
class _CurvyLegend extends StatelessWidget {
  const _CurvyLegend();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(12),
        color: scheme.surface.withValues(alpha: 0.92),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          // Wrap, a nie Row: trzy podpisy nie mieszczą się w jednym rzędzie
          // na wąskim telefonie, a przy powiększonej czcionce systemowej
          // tym bardziej. Drugi rząd kosztuje kilkanaście pikseli mapy —
          // ścieśniony do nieczytelności podpis kosztuje całą legendę.
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              for (final band in MapStyle.curvyLegend)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 18,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Color(band.color),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      band.label,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Przycisk-przełącznik (mapa krętości) musi pokazywać stan warstwy.
  /// Sama ikona tego nie niesie, a w słońcu i w rękawicy nikt nie będzie
  /// zgadywał po kolorze kresek na mapie.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 3,
      shape: const CircleBorder(),
      color: selected ? scheme.primary : scheme.surface,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon, color: selected ? scheme.onPrimary : null),
        tooltip: tooltip,
        // Rękawica potrzebuje celu większego niż domyślne 40 dp.
        iconSize: 26,
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
      ),
    );
  }
}

/// Kropka „jesteś tu”. Bez niej pętla startująca „z Twojej lokalizacji”
/// startowała z miejsca, którego nie było widać na mapie.
class _HereDot extends StatelessWidget {
  const _HereDot();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primary,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black38)],
      ),
    );
  }
}

/// Punkt trasy: ksztalt mowi o roli, numer o kolejnosci.
///
/// Poprzednio kazdy punkt posredni byl takim samym kolkiem, wiec przy trzech
/// nie dalo sie odczytac kolejnosci przejazdu. Kasowanie bylo dlugim
/// przytrzymaniem bez zadnej wskazowki, ze w ogole jest mozliwe.
class _WaypointPin extends StatelessWidget {
  const _WaypointPin({
    required this.waypoint,
    required this.number,
    required this.onTap,
  });

  final core.Waypoint waypoint;
  final int number;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (color, icon) = switch (waypoint.kind) {
      core.WaypointKind.start => (Colors.green.shade700, Icons.trip_origin),
      core.WaypointKind.finish => (scheme.primary, Icons.flag),
      core.WaypointKind.via => (scheme.secondary, null),
    };
    return Tooltip(
      message: 'Dotknij, by usunąć',
      child: GestureDetector(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.onPrimary, width: 2),
            boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black38)],
          ),
          child: Center(
            child: icon != null
                ? Icon(icon, size: 20, color: scheme.onPrimary)
                : Text(
                    '$number',
                    style: TextStyle(
                      color: scheme.onPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Dolny pasek akcji. Tylko to, co robi się z gotową (albo niegotową) trasą.
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.model,
    required this.attribution,
    required this.onCalculate,
    this.onExport,
    this.onNavigate,
  });

  final PlannerModel model;

  /// ODbL wymaga widocznej atrybucji przy mapie. Pasek jest nakladka, wiec
  /// badge na mapie zostawalby pod nim — stad miejsce tutaj.
  final String attribution;

  final VoidCallback onCalculate;
  final VoidCallback? onExport;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 8,
      color: scheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Ostrzezenie profilu widoczne ZAWSZE. „Nie kazdy motocykl…"
              // przy szutrze ma trafic do kierowcy przed wyjazdem, a nie
              // po rozwinieciu panelu.
              if (model.profile.warning != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber,
                          size: 18, color: scheme.tertiary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          model.profile.warning!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              if (model.error != null) ...[
                _ErrorRow(message: model.error!, kind: model.errorKind),
                const SizedBox(height: 8),
              ],
              // Akcja główna dostaje całą szerokość — w rękawicy trafia
              // się w nią bez celowania. Jazda i eksport idą niżej, żeby
              // trzy podpisy nie ścisnęły się w jednym rzędzie na wąskim
              // telefonie.
              FilledButton.icon(
                onPressed: model.canRoute && !model.busy ? onCalculate : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 52),
                ),
                icon: Icon(model.route == null ? Icons.route : Icons.refresh),
                label: Text(
                  !model.canRoute
                      ? 'Dotknij mapy, by dodać punkty'
                      : (model.route == null ? 'Wyznacz trasę' : 'Przelicz'),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  // Podpisy zamiast golych ikon: tooltip na ekranie
                  // dotykowym nie istnieje, wiec ikona bez slowa to zagadka.
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: onNavigate,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      icon: const Icon(Icons.navigation),
                      label: const Text('Jedź'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: onExport,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Udostępnij'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  attribution,
                  style: Theme.of(context).textTheme.labelSmall,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Blad zostaje na ekranie, dopoki uzytkownik czegos nie zmieni.
///
/// Wczesniej leciał znikajacym SnackBarem — komunikat w rodzaju „Punkt 2 lezy
/// poza pobranym regionem" znikal, zanim dalo sie go powiazac z punktem.
class _ErrorRow extends StatelessWidget {
  const _ErrorRow({required this.message, this.kind});

  final String message;
  final core.RoutingErrorKind? kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hint = switch (kind) {
      core.RoutingErrorKind.pointOutOfBounds =>
        'Przesuń punkt w obszar, dla którego instancja ma dane.',
      core.RoutingErrorKind.pointNotFound =>
        'Dotknij bliżej drogi — w tym miejscu nie ma nic przejezdnego.',
      core.RoutingErrorKind.network =>
        'Sprawdź, czy instancja jest osiągalna.',
      _ => null,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: scheme.onErrorContainer, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message,
                      style: TextStyle(color: scheme.onErrorContainer)),
                  if (hint != null)
                    Text(hint,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onErrorContainer)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteSummaryRow extends StatelessWidget {
  const _RouteSummaryRow({required this.route, this.loop = false});

  final core.Route route;
  final bool loop;

  @override
  Widget build(BuildContext context) {
    final km = (route.distanceM / 1000).toStringAsFixed(1);
    final h = route.durationS ~/ 3600;
    final min = (route.durationS % 3600) ~/ 60;
    // Trzy liczby z ikonami nie mieszczą się w karcie na wąskim telefonie
    // (a przy powiększonej czcionce systemowej tym bardziej). Wolę odrobinę
    // mniejszy tekst niż żółto-czarną tapetę i uciętą wartość.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          if (loop)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Icon(Icons.loop, size: 18),
            ),
          _Stat(icon: Icons.straighten, value: '$km km'),
          const SizedBox(width: 12),
          _Stat(
            icon: Icons.schedule,
            value: h > 0 ? '$h h $min min' : '$min min',
          ),
          // Krętość pokazujemy odwróconą, bo „0.62” nic nie mówi,
          // a „38% zakrętów” już tak. Przy pętli w ogóle jej nie pokazujemy:
          // start pokrywa się z metą, więc iloraz „linia prosta / droga”
          // degeneruje się do zera i każda pętla wychodzi „100% zakrętów”.
          if (!loop) ...[
            const SizedBox(width: 12),
            _Stat(
              icon: Icons.turn_sharp_right,
              value: '${((1 - route.curvatureRatio) * 100).round()}%',
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value});

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16),
          const SizedBox(width: 4),
          Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ],
      );
}

class _BusyChip extends StatelessWidget {
  const _BusyChip({this.progress});

  /// (policzone, wszystkie) wariantów pętli. Zwykła trasa to jedno
  /// zapytanie i wraca w sekundę; pętla to kilkanaście, więc bez licznika
  /// ekran wygląda na zawieszony i ludzie zabijają aplikację.
  final (int, int)? progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Chip(
      avatar: SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: p == null ? null : p.$1 / p.$2,
        ),
      ),
      label: Text(
        p == null ? 'Liczę trasę…' : 'Układam pętlę… ${p.$1}/${p.$2}',
      ),
    );
  }
}

/// Warianty pętli do porównania. Generator zwraca trzy różne trasy —
/// pokazanie tylko najlepszej marnowałoby kilkanaście zapytań do silnika
/// i odbierało wybór temu, kto zna okolicę lepiej niż scoring.
class _LoopVariants extends StatelessWidget {
  const _LoopVariants({
    required this.variants,
    required this.selected,
    required this.onSelect,
  });

  final List<core.LoopCandidate> variants;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    // Trzy pigułki z dystansem i krętością nie mieszczą się w szerokości
    // telefonu — przy 411 dp wychodziły poza ekran. Pasek jedzie poziomo,
    // a nie zawija się w drugi rząd: mapa jest ważniejsza niż wygoda
    // układu i nie ma oddawać kolejnych 48 dp wysokości.
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: variants.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) => ChoiceChip(
          selected: i == selected,
          onSelected: (_) => onSelect(i),
          avatar: i == selected
              ? null
              : const Icon(Icons.turn_sharp_right, size: 18),
          label: Text(_label(variants[i])),
          tooltip: _details(variants[i]),
        ),
      ),
    );
  }

  /// Na pigułce dystans i udział powtórzonych odcinków — to one różnicują
  /// pętle. Krętości tu **nie ma** i nie może być: liczy się ją jako
  /// „linia prosta / długość”, a przy pętli start pokrywa się z metą, więc
  /// każdy wariant wychodzi „100% zakrętów”. Na emulatorze trzy różne pętle
  /// pokazywały tę samą, bezużyteczną liczbę.
  String _label(core.LoopCandidate c) {
    final km = (c.route.distanceM / 1000).round();
    final repeats = (c.score.repeatShare * 100).round();
    return repeats == 0 ? '$km km · bez powtórek' : '$km km · $repeats% powtórek';
  }

  String _details(core.LoopCandidate c) {
    final major = (c.score.majorRoadShare * 100).round();
    final names = c.corridorNames.take(2).join(', ');
    return [
      'ocena ${(c.score.total * 100).round()}/100',
      'drogi główne $major%',
      if (names.isNotEmpty) 'przez $names',
    ].join(' · ');
  }
}


/// Ikona ostrzeżenia na mapie. Kształt niesie rodzaj — przy trasie
/// z dziesięcioma punktami nikt nie czyta podpisów.
IconData hazardIcon(core.HazardKind kind) => switch (kind) {
      core.HazardKind.speedCamera => Icons.photo_camera,
      core.HazardKind.sectionControl => Icons.linear_scale,
      core.HazardKind.redLight => Icons.traffic,
      core.HazardKind.levelCrossing => Icons.train,
      core.HazardKind.sharpCurve => Icons.turn_sharp_right,
      core.HazardKind.dangerousJunction => Icons.dangerous,
      core.HazardKind.animalCrossing => Icons.pets,
      core.HazardKind.looseGravel => Icons.grain,
      core.HazardKind.slippery => Icons.water_drop,
      core.HazardKind.unknown => Icons.warning_amber,
    };

class _HazardPin extends StatelessWidget {
  const _HazardPin({required this.hazard, required this.onTap});

  final core.Hazard hazard;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = const core.HazardText().label(hazard.kind);
    return Tooltip(
      message: hazard.name == null ? label : '$label — ${hazard.name}',
      child: GestureDetector(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.tertiary, width: 2),
            boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26)],
          ),
          child: Icon(hazardIcon(hazard.kind), size: 18, color: scheme.tertiary),
        ),
      ),
    );
  }
}

/// Pasek wyszukiwania celu.
///
/// Wygląda jak pole tekstowe, ale jest przyciskiem: klawiatura otwiera się
/// dopiero w arkuszu wyników, gdzie jest na nią miejsce. Gdy instancja nie
/// ma geokodera, pasek mówi to wprost — martwe pole byłoby gorsze.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final available = onTap != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  available ? Icons.search : Icons.search_off,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    available
                        ? 'Szukaj miejsca'
                        : 'Ta instancja nie ma wyszukiwarki',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Menu pod zębatką.
///
/// Ostrzeżenia o kontroli prędkości są przełącznikiem, a nie ustawieniem
/// zakopanym gdzieś głębiej: w części krajów (Niemcy, §23 ust. 1c StVO)
/// kierowcy nie wolno z nich korzystać w czasie jazdy i musi je wyłączyć
/// przed przekroczeniem granicy, w rękawicy, jednym ruchem.
class _SettingsMenu extends StatelessWidget {
  const _SettingsMenu({
    required this.enforcementWarnings,
    required this.onEnforcementWarnings,
    required this.onOpenInstance,
    this.onOpenRegions,
    this.onOpenOfflineRouting,
    this.onOpenLink,
    this.onOpenAi,
  });

  final bool enforcementWarnings;
  final ValueChanged<bool>? onEnforcementWarnings;
  final VoidCallback? onOpenInstance;
  final VoidCallback? onOpenRegions;
  final VoidCallback? onOpenOfflineRouting;
  final VoidCallback? onOpenLink;
  final VoidCallback? onOpenAi;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<void>(
      icon: const Icon(Icons.settings_outlined),
      tooltip: 'Ustawienia',
      itemBuilder: (context) => [
        if (onEnforcementWarnings != null)
          PopupMenuItem<void>(
            onTap: () => onEnforcementWarnings!(!enforcementWarnings),
            child: Row(
              children: [
                Icon(enforcementWarnings
                    ? Icons.check_box
                    : Icons.check_box_outline_blank),
                const SizedBox(width: 12),
                const Expanded(child: Text('Ostrzegaj o kontroli prędkości')),
              ],
            ),
          ),
        if (onOpenRegions != null)
          PopupMenuItem<void>(
            onTap: onOpenRegions,
            child: const Row(
              children: [
                Icon(Icons.download_for_offline_outlined),
                SizedBox(width: 12),
                Text('Regiony offline'),
              ],
            ),
          ),
        if (onOpenOfflineRouting != null)
          PopupMenuItem<void>(
            onTap: onOpenOfflineRouting,
            child: const Row(
              children: [
                Icon(Icons.signal_cellular_off_outlined),
                SizedBox(width: 12),
                Expanded(child: Text('Routing bez zasięgu')),
              ],
            ),
          ),
        if (onOpenLink != null)
          PopupMenuItem<void>(
            onTap: onOpenLink,
            child: const Row(
              children: [
                Icon(Icons.link),
                SizedBox(width: 12),
                // Expanded, bo menu bywa węższe niż napis — bez tego
                // pozycja się rozlewa i Flutter przycina ją paskami.
                Expanded(child: Text('Otwórz link z trasą')),
              ],
            ),
          ),
        if (onOpenAi != null)
          PopupMenuItem<void>(
            onTap: onOpenAi,
            child: const Row(
              children: [
                Icon(Icons.auto_awesome_outlined),
                SizedBox(width: 12),
                Expanded(child: Text('Planowanie zdaniem')),
              ],
            ),
          ),
        PopupMenuItem<void>(
          onTap: onOpenInstance,
          child: const Row(
            children: [
              Icon(Icons.dns_outlined),
              SizedBox(width: 12),
              Text('Zmień instancję'),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opis i zastrzeżenia od warstwy AI.
///
/// Opis siedzi **pod** trasą, nie zamiast niej: liczby w karcie u góry
/// pochodzą z silnika i to one są wiążące. Zastrzeżenia są tu po to, żeby
/// „prosiłeś o wodospady, nie ma tu żadnego” nie zniknęło razem ze
/// SnackBarem po trzech sekundach.
class _AiCard extends StatelessWidget {
  const _AiCard({
    required this.description,
    required this.notes,
    required this.stops,
    required this.onClose,
  });

  final String? description;
  final List<String> notes;
  final List<core.Poi> stops;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        elevation: 3,
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Trasa ułożona ze zdania',
                        style: Theme.of(context).textTheme.titleSmall),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Zamknij',
                    onPressed: onClose,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (description != null)
                      Text(description!,
                          style: Theme.of(context).textTheme.bodyMedium),
                    if (stops.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Przez: ${stops.map((s) => s.label).join(' → ')}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    for (final note in notes) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline,
                              size: 16, color: scheme.tertiary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(note,
                                style: Theme.of(context).textTheme.bodySmall),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dwie drogi podania trasy dalej — plik i link.
enum _ShareKind { gpx, link }

/// Jednoliniowy pasek: czym policzono tę trasę i co z tego wynika.
///
/// Zostaje na ekranie, a nie znika jak SnackBar — to nie jest zdarzenie,
/// tylko właściwość leżącej przed użytkownikiem trasy. Trasa z telefonu
/// jest INNA niż ta z instancji, a nie gorszą wersją tej samej, i to jest
/// jedyne miejsce, w którym da się to powiedzieć w chwili, gdy ma
/// znaczenie.
///
/// Trasa z instancji nie pokazuje niczego: to jest stan domyślny i pasek
/// przy każdej trasie byłby szumem.
class _ZrodloTrasy extends StatelessWidget {
  const _ZrodloTrasy({required this.source});

  final core.RouteSource source;

  @override
  Widget build(BuildContext context) {
    final zdania = _zdania();
    if (zdania.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            source.offline ? Icons.signal_cellular_off_outlined : Icons.cloud_outlined,
            size: 15,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              zdania.join(' '),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        ],
      ),
    );
  }

  List<String> _zdania() {
    final out = <String>[];

    // Notatka o okolicznościach idzie pierwsza: „instancja nieosiągalna”
    // tłumaczy, dlaczego w ogóle czytamy resztę.
    final note = source.note;
    if (note != null && note.isNotEmpty) out.add(note);

    if (source.offline) {
      if (source.usedCorridors) {
        out.add('Policzone na telefonie; zakręty z bazy korytarzy '
            '(przez: ${source.corridorNames.take(3).join(', ')}).');
      } else {
        // Brak korytarzy to nie drobiazg: bez nich silnik nie ma czym
        // premiować zakrętów i trasa wychodzi wyraźnie prostsza.
        out.add('Policzone na telefonie, bez bazy korytarzy — trasa jest '
            'prostsza niż ta z instancji.');
      }
      if (source.degradedFrom != null) {
        out.add('Offline nie zna nachyleń — użyto profilu „Maksimum zakrętów”.');
      }
    }
    return out;
  }
}
