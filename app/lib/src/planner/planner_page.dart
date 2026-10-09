import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as fm;
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/l10n/app_localizations.dart';

import '../data/instance_config.dart';
import '../data/route_library_store.dart';
import '../data/track_store.dart';
import '../track/track_recording_controller.dart';
import 'explorer_layer.dart';
import 'track_sheets.dart';
import '../group/group_controller.dart';
import '../map/map_style.dart';
import '../text/phrases.dart';
import '../ui/ui.dart';
import '../navigation/navigation_controller.dart';
import '../navigation/navigation_page.dart';
import '../navigation/position_source.dart';
import '../navigation/tts_speaker.dart';
import 'library_sheets.dart';
import 'planner_model.dart';
import 'planner_overlays.dart';
import 'planner_sheet.dart';
import 'poi_layer.dart';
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
    this.onOpenAppearance,
    this.hazards = const [],
    this.hazardAttribution,
    this.geocoder,
    this.enforcementWarnings = true,
    this.onEnforcementWarnings,
    this.positions = const LocationManagerPositionSource(),
    this.backgroundLocation = const PlatformBackgroundLocation(),
    this.export = const RouteExport(),
    this.palette = MotoPalette.ziemia,
    this.incomingLinks,
    this.group,
    this.onOpenGroup,
    this.offline = false,
    this.reconnecting = false,
    this.onReconnect,
    this.elevation,
    this.routeLibrary,
    this.poiLayer,
    this.poiCategories = const [],
    this.poiMap = false,
    this.onPoiMap,
    this.onPoiCategories,
    this.fuelRangeKm = 0,
    this.onFuelRangeKm,
    this.trackStore,
    this.explorerLayer,
    this.explorerMap = false,
    this.onExplorerMap,
    this.trackRecording,
  });

  final PlannerModel model;
  final InstanceConfig instance;

  /// Czy zdolności instancji znamy z pamięci, a nie z odpowiedzi serwera.
  /// Widoczne przy nazwie instancji, bo to ona odpowiada na pytanie „skąd
  /// biorą się trasy".
  final bool offline;

  /// Trwa próba powrotu na instancję.
  final bool reconnecting;

  /// Ręczny powrót na instancję. `null`, gdy nie ma po co — jesteśmy online.
  final VoidCallback? onReconnect;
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

  /// Ekran wygladu: paleta i jasnosc.
  final VoidCallback? onOpenAppearance;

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

  /// Jazda w grupie, gdy jakaś stoi. Planer nie tworzy kontrolera i nie
  /// niszczy go — właścicielem jest aplikacja, bo grupa musi przeżyć
  /// przejście na ekran jazdy i z powrotem.
  final GroupController? group;

  /// Wejście do ekranu grupy. `null`, gdy instancja nie prowadzi grup.
  final VoidCallback? onOpenGroup;

  /// Pozycja przy zgaszonym ekranie na czas jazdy. Wstrzykiwane, żeby testy
  /// nie startowały usługi systemowej.
  final BackgroundLocation backgroundLocation;

  /// Zapis i podanie trasy dalej. Wstrzykiwane z tego samego powodu —
  /// arkusz „Udostępnij” ma się dać przetestować bez systemowego okna.
  final RouteExport export;

  /// Paleta aplikacji. Planer sam jej nie używa (motyw idzie z [MaterialApp]),
  /// ale przekazuje ją ekranowi jazdy, który buduje z niej własny motyw
  /// dzienny albo nocny.
  final MotoPalette palette;

  /// Trasy przychodzące linkiem z systemu. `null`, gdy aplikacja nie ma
  /// skąd ich brać — wtedy zostaje wklejanie ręczne spod zębatki.
  final Stream<String>? incomingLinks;

  /// Raster wysokości z pobranego regionu — do profilu w arkuszu.
  final core.ElevationSource? elevation;

  /// Lokalna biblioteka tras na telefonie.
  final RouteLibraryStore? routeLibrary;

  /// Warstwa POI z instancji. `null`, gdy instancja nie ma `/poi`.
  final PoiLayerController? poiLayer;

  /// Kategorie dostępne na tej instancji.
  final List<String> poiCategories;
  final bool poiMap;
  final ValueChanged<bool>? onPoiMap;
  final ValueChanged<Set<String>>? onPoiCategories;

  /// Zasięg baku w km. Zero = bez ostrzeżeń wzdłuż trasy.
  final double fuelRangeKm;
  final ValueChanged<double>? onFuelRangeKm;

  /// Lokalne nagrania przejazdów.
  final TrackStore? trackStore;

  /// Warstwa Odkrywcy — ślady i mgła siatki.
  final ExplorerLayerController? explorerLayer;
  final bool explorerMap;
  final ValueChanged<bool>? onExplorerMap;

  /// Współdzielony kontroler nagrywania (planer i nawigacja).
  final TrackRecordingController? trackRecording;

  @override
  State<PlannerPage> createState() => _PlannerPageState();
}

class _PlannerPageState extends State<PlannerPage> {
  final MapController _map = MapController();

  /// Sterowanie dolnym arkuszem: wjazd po policzeniu trasy i osadzanie na
  /// zatrzaskach po przeciągnięciu za uchwyt.
  final DraggableScrollableController _sheet =
      DraggableScrollableController();

  /// Przewijanie panelu bocznego w układzie poziomym (tam nie ma arkusza,
  /// który dawałby własny kontroler).
  final ScrollController _panelScroll = ScrollController();

  /// Trasa wychodzi poza pobrane regiony. Trzymane w stanie, bo komunikat
  /// ma zostać na ekranie do czasu, aż użytkownik coś z tym zrobi —
  /// wcześniej znikał SnackBarem po ośmiu sekundach.
  core.CoverageResult? _coverage;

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

  /// Obrót mapy dwoma palcami — do pokazania kompasu „północ u góry".
  double _mapRotation = 0;

  PlannerModel get model => widget.model;

  /// Nakładka jest widoczna tylko wtedy, gdy jest co pokazać. Włączony
  /// przełącznik z instancją bez kafli krętości nie rysuje pustki.
  bool get _curvyOn => widget.curvyMap && widget.curvyStyle != null;

  bool get _poiOn => widget.poiMap && widget.poiLayer != null;

  bool get _explorerOn =>
      widget.explorerMap && widget.explorerLayer != null;

  VoidCallback? _poiListener;
  VoidCallback? _explorerListener;
  VoidCallback? _recordingListener;
  StreamSubscription<String>? _linkSub;

  /// Tap na trasę blokuje odcinek zamiast dodawać punkt.
  bool _blockMode = false;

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
    _attachPoiLayer(widget.poiLayer);
    _attachExplorerLayer(widget.explorerLayer);
    _attachRecording(widget.trackRecording);
    if (_poiOn && _mapReady) {
      _refreshPoiLayer();
    }
  }

  @override
  void didUpdateWidget(PlannerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.poiLayer, widget.poiLayer)) {
      _detachPoiLayer(oldWidget.poiLayer);
      _attachPoiLayer(widget.poiLayer);
    }
    if (!oldWidget.poiMap && widget.poiMap) {
      _refreshPoiLayer();
    }
    if (oldWidget.poiMap && !widget.poiMap) {
      widget.poiLayer?.clear();
    }
    if (!identical(oldWidget.explorerLayer, widget.explorerLayer)) {
      _detachExplorerLayer(oldWidget.explorerLayer);
      _attachExplorerLayer(widget.explorerLayer);
    }
    if (!oldWidget.explorerMap && widget.explorerMap) {
      _refreshExplorerViewport();
    }
    if (!identical(oldWidget.trackRecording, widget.trackRecording)) {
      _detachRecording(oldWidget.trackRecording);
      _attachRecording(widget.trackRecording);
    }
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
    _detachPoiLayer(widget.poiLayer);
    _detachExplorerLayer(widget.explorerLayer);
    _detachRecording(widget.trackRecording);
    _sheet.dispose();
    _panelScroll.dispose();
    _sheetPixels.dispose();
    super.dispose();
  }

  void _attachPoiLayer(PoiLayerController? layer) {
    if (layer == null) return;
    _poiListener ??= () {
      if (mounted) setState(() {});
    };
    layer.addListener(_poiListener!);
  }

  void _detachPoiLayer(PoiLayerController? layer) {
    if (layer == null || _poiListener == null) return;
    layer.removeListener(_poiListener!);
  }

  void _attachExplorerLayer(ExplorerLayerController? layer) {
    if (layer == null) return;
    _explorerListener ??= () {
      if (mounted) setState(() {});
    };
    layer.addListener(_explorerListener!);
  }

  void _detachExplorerLayer(ExplorerLayerController? layer) {
    if (layer == null || _explorerListener == null) return;
    layer.removeListener(_explorerListener!);
  }

  void _attachRecording(TrackRecordingController? recording) {
    if (recording == null) return;
    _recordingListener ??= () {
      if (mounted) setState(() {});
    };
    recording.addListener(_recordingListener!);
  }

  void _detachRecording(TrackRecordingController? recording) {
    if (recording == null || _recordingListener == null) return;
    recording.removeListener(_recordingListener!);
  }

  void _refreshExplorerViewport() {
    final layer = widget.explorerLayer;
    if (!_explorerOn || layer == null || !_mapReady) return;
    layer.updateViewport(_map.camera);
  }

  Future<void> _openTracks() async {
    final store = widget.trackStore;
    if (store == null) return;
    await showTrackListSheet(
      context,
      store: store,
      recording: widget.trackRecording,
      onChanged: widget.explorerLayer?.onStoreChanged,
    );
  }

  void _refreshPoiLayer() {
    final layer = widget.poiLayer;
    if (!_poiOn || layer == null || !_mapReady) return;
    final center = _here ?? _toCore(_map.camera.center);
    layer.scheduleRefresh(center);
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

  /// Dodanie punktu dotknięciem mapy.
  ///
  /// Krótkie stuknięcie w silniczek jest jedynym potwierdzeniem, jakie da się
  /// poczuć w rękawicy — pinezka bywa dokładnie pod palcem.
  void _addWaypoint(core.LatLng position) {
    unawaited(HapticFeedback.selectionClick());
    model.addWaypoint(position);
  }

  /// Kasowanie punktu — z cofnieciem, bo decyzja zapada w rekawicy przy
  /// odstawionej nodze, a odtworzenie punktu z pamieci juz sie nie uda.
  void _removeWaypoint(int index) {
    final removed = model.waypoints[index].position;
    unawaited(HapticFeedback.selectionClick());
    model.removeWaypoint(index);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).pointRemoved(index + 1)),
        action: SnackBarAction(
          label: AppLocalizations.of(context).actionUndo,
          onPressed: () => model.insertWaypoint(index, removed),
        ),
      ));
  }

  /// Punkt czekający na przeniesienie. `null`, gdy dotknięcie mapy znaczy
  /// „dodaj punkt" — czyli przez większość czasu.
  int? _movingIndex;

  /// Dotknięcie mapy: zwykle nowy punkt, a w trybie przenoszenia — nowe
  /// miejsce dla punktu wybranego w arkuszu.
  void _onMapTap(core.LatLng position) {
    final moving = _movingIndex;
    if (moving != null) {
      _moveWaypoint(moving, position);
      return;
    }
    if (_blockMode && model.route != null) {
      model.blockSegmentNear(position);
      if (model.blockedAreas.isNotEmpty) {
        unawaited(_calculate());
      }
      return;
    }
    _addWaypoint(position);
  }

  Future<void> _configureFuelRange() async {
    var km = widget.fuelRangeKm > 0 ? widget.fuelRangeKm : 250.0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(AppLocalizations.of(context).fuelRangeTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${km.round()} km'),
              Slider(
                value: km,
                min: 0,
                max: 500,
                divisions: 50,
                label: km <= 0
                    ? AppLocalizations.of(context).fuelRangeOff
                    : '${km.round()} km',
                onChanged: (v) => setState(() => km = v),
              ),
              Text(AppLocalizations.of(context).fuelRangeHint),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(AppLocalizations.of(context).actionCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(AppLocalizations.of(context).actionSave),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      widget.onFuelRangeKm?.call(km);
      setState(() {});
    }
  }

  /// Arkusz punktu: najpierw „co to jest", potem decyzja.
  Future<void> _openWaypoint(int index) async {
    unawaited(HapticFeedback.selectionClick());
    // Otwarcie arkusza kończy rozpoczęte przenoszenie: dwa tryby naraz
    // („dotknij mapy" i „wybierz z arkusza") to jeden za dużo.
    if (_movingIndex != null) setState(() => _movingIndex = null);
    final action = await showWaypointDetailSheet(context, model, index);
    if (!mounted || action == null) return;
    switch (action) {
      case WaypointAction.remove:
        _removeWaypoint(index);
      case WaypointAction.move:
        setState(() => _movingIndex = index);
    }
  }

  /// Przeniesienie punktu w nowe miejsce — z cofnięciem, bo w rękawicy
  /// palec ląduje obok, a stara pozycja nie jest już nigdzie zapisana.
  void _moveWaypoint(int index, core.LatLng position) {
    if (index < 0 || index >= model.waypoints.length) {
      setState(() => _movingIndex = null);
      return;
    }
    final before = model.waypoints[index].position;
    unawaited(HapticFeedback.selectionClick());
    model.moveWaypoint(index, position);
    setState(() => _movingIndex = null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).pointMoved(index + 1)),
        action: SnackBarAction(
          label: AppLocalizations.of(context).actionUndo,
          onPressed: () => model.moveWaypoint(index, before),
        ),
      ));
  }

  void _onModelChanged() {
    if (!mounted) return;
    // Lista punktów mogła się skrócić (link z trasą, „Wyczyść wszystkie") —
    // wtedy trzymany indeks wskazuje już kogoś innego albo nikogo.
    if (_movingIndex != null && _movingIndex! >= model.waypoints.length) {
      _movingIndex = null;
    }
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
  List<core.HazardOnRoute> _routeHazardHits = const [];
  core.Route? _hazardsComputedFor;
  bool _hazardsComputedWithEnforcement = true;
  final Set<String> _hiddenHazardKeys = {};

  List<core.Hazard> get _routeHazards => [
        for (final hit in _visibleHazardHits) hit.hazard,
      ];

  List<core.HazardOnRoute> get _visibleHazardHits => [
        for (final hit in _routeHazardHits)
          if (!_hiddenHazardKeys.contains(_hazardKey(hit.hazard))) hit,
      ];

  String _hazardKey(core.Hazard h) =>
      '${h.kind.name}:${h.position.lat}:${h.position.lon}';

  void _recomputeHazards() {
    final route = model.route;
    if (route == null) {
      _hazardsComputedFor = null;
      _routeHazardHits = const [];
      return;
    }
    if (identical(route, _hazardsComputedFor) &&
        _hazardsComputedWithEnforcement == widget.enforcementWarnings) {
      return;
    }
    _hazardsComputedFor = route;
    _hazardsComputedWithEnforcement = widget.enforcementWarnings;
    _hiddenHazardKeys.clear();
    _routeHazardHits =
        core.hazardsAlongRoute(route, _allowedHazards);
  }

  fm.LatLng _toMap(core.LatLng p) => fm.LatLng(p.lat, p.lon);
  core.LatLng _toCore(fm.LatLng p) => core.LatLng(p.latitude, p.longitude);

  /// Marginesy kadru: ile ekranu zasłaniają nakładki.
  ///
  /// Dół liczymy z **docelowej** wysokości arkusza, a nie z bieżącej —
  /// policzenie trasy rozkłada arkusz i ustawia kadr w tej samej chwili.
  /// Obie wartości są ograniczone do ułamka ekranu: przy marginesach
  /// większych niż wysokość widoku dopasowanie kamery degeneruje się
  /// i cała trasa ląduje w jednym punkcie (na krótkim ekranie znaczniki
  /// nakładały się wtedy na siebie).
  EdgeInsets _kadrPadding(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    if (_landscape) {
      // Panel z lewej, przyciski mapy z prawej, pasek górny nad mapą.
      final panel = MotoLayout.panelExtent(context);
      final top = math.min(120.0, height * 0.3);
      return EdgeInsets.fromLTRB(panel + 32, top, 72, 32);
    }
    final sheet = math.max(_sheetPixels.value, _snaps(context).mid * height);
    final top = math.min(180.0, height * 0.2);
    // Marginesy nie mogą zjeść całego widoku: przy sumie większej niż
    // wysokość mapy dopasowanie kamery degeneruje się i cała trasa ląduje
    // w jednym punkcie (na krótkim ekranie znaczniki nakładały się wtedy
    // na siebie). Sto pikseli to minimum, w którym trasę jeszcze widać.
    final bottom = math.min(sheet + 24, height - 100 - top);
    final right = _phoneLayout ? 72.0 : 32.0;
    return EdgeInsets.fromLTRB(32, top, right, math.max(bottom, 0));
  }

  void _fitRoute(core.Route route) {
    if (route.points.isEmpty) return;
    _map.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(route.points.map(_toMap).toList()),
      // Symetryczny margines wypychałby trasę pod nakładki.
      padding: _kadrPadding(context),
    ));
  }

  Future<void> _calculate() async {
    final ok = await model.calculate();
    if (!mounted) return;
    final route = model.route;
    if (ok && route != null) {
      await _rememberRoute(starred: false);
      await _revealSheet();
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitRoute(route);
      });
      _warnAboutCoverage(route);
      if (model.waypoints.length == 2 && !model.isLoop) {
        unawaited(model.calculateAlternatives());
      }
    }
    // Bledu nie pokazujemy SnackBarem: siedzi w arkuszu, przy przycisku,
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
        ..showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context).noPosition),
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

  void _onMapEvent(MapEvent event) {
    if (event.source == MapEventSource.mapController) return;
    if (event is! MapEventWithMove || event is MapEventNonRotatedSizeChange) {
      return;
    }
    final rotation = _map.camera.rotation;
    if ((rotation - _mapRotation).abs() > 0.5) {
      setState(() => _mapRotation = rotation);
    }
    if (_poiOn) {
      _refreshPoiLayer();
    }
    if (_explorerOn) {
      _refreshExplorerViewport();
    }
  }

  void _resetNorth() {
    if (!_mapReady) return;
    _map.rotate(0);
    setState(() => _mapRotation = 0);
  }

  bool get _phoneLayout =>
      MediaQuery.sizeOf(context).shortestSide < 600;

  bool get _landscape => MotoLayout.of(context).isLandscape;

  /// Ile w poziomie zajmuje pasek górny (bez marginesu systemowego).
  /// Pasek ma stałą wysokość — nie rośnie z czcionką, bo to rząd ikon.
  static const double _topBarReserve = 104 + MotoSpace.sm;

  /// Pętla w stylu „wyjeżdżam sprzed domu i wracam pod dom”. Start bierzemy
  /// z GPS-u, a gdy go nie ma — z pierwszego postawionego punktu. Środek
  /// ekranu jest ostatecznością i wtedy trzeba to napisać wprost.
  Future<void> _planLoop() async {
    final waypoints = model.waypoints;
    final l = AppLocalizations.of(context);
    final fallback = waypoints.isNotEmpty
        ? (waypoints.first.position, l.loopStartFirstPoint)
        : (_mapReady ? (_toCore(_map.camera.center), l.loopStartMapCenter) : null);
    final source = _here != null ? (_here!, l.loopStartMyLocation) : fallback;
    if (source == null) return;

    final wybor = await showLoopSheet(
      context,
      startLabel: source.$2,
      profileLabel: Phrases.of(context).messages.profileLabel(model.profile.id),
      initialAnchors: model.loopAnchors,
      corridorsAvailable: model.corridors != null,
      placesAvailable: model.places != null,
    );
    if (wybor == null || !mounted) return;
    final ok = wybor.byTime
        ? await model.planLoopByDuration(
            start: source.$1,
            durationS: ((wybor.hours ?? 3) * 3600).round(),
            anchors: wybor.anchors,
          )
        : await model.planLoop(
            start: source.$1,
            distanceM: (wybor.km ?? 100) * 1000,
            anchors: wybor.anchors,
          );
    if (!mounted) return;
    final route = model.route;
    if (ok && route != null) {
      await _revealSheet();
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitRoute(route);
      });
      _warnAboutCoverage(route);
    }
    // Ostrzeżenie generatora („ułożone bez bazy korytarzy”) pokazuje sam
    // arkusz — jest właściwością tej pętli, a nie zdarzeniem sprzed chwili.
  }

  /// Przełączenie wariantu pętli. Warianty są policzone, więc zmiana jest
  /// natychmiastowa — kadr dopasowujemy, bo druga pętla bywa w innym
  /// miejscu niż pierwsza.
  void _selectLoopVariant(int index) {
    model.selectLoopVariant(index);
    final route = model.route;
    if (route != null) _fitRoute(route);
  }

  void _selectAlternative(int index) {
    model.selectAlternative(index);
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
    setState(() => _coverage = result);
  }

  /// Przeliczenie w trakcie jazdy: od bieżącej pozycji do mety, przez
  /// te punkty pośrednie, których jeszcze nie minęliśmy.
  Future<core.Route?> _reroute(
    core.LatLng from,
    List<core.Waypoint> remaining,
  ) async {
    return model.routing.route(
      [core.Waypoint(from, kind: core.WaypointKind.start), ...remaining],
      model.effectiveProfile,
      tuning: model.tuning,
      blockedAreas: model.blockedAreas,
    );
  }

  Future<void> _startNavigation() async {
    final route = model.route;
    if (route == null) return;
    // Kolumna ustawia się wzdłuż trasy dopiero wtedy, gdy trasa jest znana.
    // Bez tego sortowanie idzie po odległości ode mnie i nie mówi, kto jest
    // z przodu, a kto z tyłu.
    widget.group?.attachRoute(route.points);
    // Ekran gaśnie na dłuższej prostej także w trasie, a wtedy zapowiedzi
    // milkną razem z odbiornikiem. Bez `await`, bo to włącznik usługi —
    // czekanie na niego wstrzymywałoby wejście w nawigację, a `context`
    // poniżej musi być ten sam, co przed dotknięciem przycisku.
    unawaited(widget.backgroundLocation.setActive(true));
    final phrases = Phrases.of(context);
    final controller = NavigationController(
      route: route,
      waypoints: model.waypoints,
      positions: widget.positions,
      phrases: phrases,
      speaker: TtsSpeaker(language: phrases.speechLocale),
      onReroute: _reroute,
      hazards: _allowedHazards,
    );
    widget.trackRecording?.holdBackground();
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => NavigationPage(
        controller: controller,
        mapStyle: widget.mapStyle,
        attribution: widget.instance.attribution,
        palette: widget.palette,
        group: widget.group,
        trackRecording: widget.trackRecording,
        trackStore: widget.trackStore,
      ),
    ));
    widget.trackRecording?.releaseBackground();
    // Grupa trzyma usługę dalej na własny rachunek — wyłączenie jej tutaj
    // wygasiłoby kolegom nasz znacznik zaraz po dojechaniu do celu.
    if (widget.group == null) {
      unawaited(widget.backgroundLocation.setActive(false));
    }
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
        title: Text(AppLocalizations.of(context).aiDialogTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 3,
              minLines: 2,
              decoration: InputDecoration(
                hintText: AppLocalizations.of(context).aiDialogHint,
              ),
              onSubmitted: (v) => Navigator.of(context).pop(v),
            ),
            const SizedBox(height: 12),
            Text(
              AppLocalizations.of(context).aiDialogExplain,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(AppLocalizations.of(context).actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(AppLocalizations.of(context).aiDialogPlan),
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
      await _revealSheet();
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitRoute(route);
      });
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
              title: Text(AppLocalizations.of(context).shareLinkTitle),
              subtitle: Text(AppLocalizations.of(context).shareLinkSubtitle),
              onTap: () => Navigator.of(context).pop(_ShareKind.link),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(AppLocalizations.of(context).shareGpxTitle),
              subtitle: Text(AppLocalizations.of(context).shareGpxSubtitle),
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
        title: Text(AppLocalizations.of(context).openLinkTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          decoration: InputDecoration(
            hintText: AppLocalizations.of(context).openLinkHint,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(AppLocalizations.of(context).actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(AppLocalizations.of(context).actionOpen),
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
  Future<void> _rememberRoute({required bool starred}) async {
    final library = widget.routeLibrary;
    if (library == null) return;
    final saved = model.toSavedRoute(id: newRouteId(), starred: starred);
    if (saved == null) return;
    await library.save(saved);
  }

  Future<void> _openLibrary() async {
    final library = widget.routeLibrary;
    if (library == null) return;
    await showRouteLibrarySheet(
      context,
      library: library,
      model: model,
      onLoad: _loadSavedRoute,
      onImportGpx: _importGpx,
      onOpenLink: _openLinkDialog,
    );
  }

  void _loadSavedRoute(core.SavedRoute saved) {
    model.applySavedRoute(saved);
    if (_mapReady && saved.waypoints.isNotEmpty) {
      _map.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(
          [for (final w in saved.waypoints) _toMap(w.position)],
        ),
        padding: _kadrPadding(context),
      ));
    }
    final route = model.route;
    if (route != null) {
      unawaited(_revealSheet());
      _warnAboutCoverage(route);
    } else if (model.canRoute) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).routeLoaded),
      ));
    }
  }

  Future<void> _importGpx() async {
    final mode = await showGpxImportSheet(context);
    if (mode == null || !mounted) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['gpx'],
      withData: true,
    );
    if (!mounted) return;
    final bytes = picked?.files.singleOrNull?.bytes;
    if (bytes == null) return;
    final xml = String.fromCharCodes(bytes);
    try {
      const importer = core.GpxImporter();
      final doc = importer.parse(xml);
      if (mode == GpxImportMode.plan) {
        model.applyGpxPlan(doc, importer: importer);
      } else {
        model.applyGpxTrack(doc, importer: importer);
      }
    } on core.GpxImportException catch (e) {
      if (!mounted) return;
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (e.problem) {
            core.GpxProblem.empty => l.gpxEmpty,
            core.GpxProblem.notGpx => l.gpxNotGpx,
            core.GpxProblem.noPoints => l.gpxNoPoints,
            core.GpxProblem.tooFewPoints => l.gpxTooFewPoints,
          }),
        ),
      );
      return;
    }
    if (!mounted) return;
    final points = model.waypoints;
    if (_mapReady && points.isNotEmpty) {
      _map.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(
          [for (final w in points) _toMap(w.position)],
        ),
        padding: _kadrPadding(context),
      ));
    }
    if (mode == GpxImportMode.track && model.route != null) {
      await _revealSheet();
      _warnAboutCoverage(model.route!);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).gpxLoaded),
      ));
    }
  }

  Future<void> _configurePoiLayer() async {
    final layer = widget.poiLayer;
    if (layer == null) return;
    await showPoiLayerSheet(
      context,
      selected: layer.enabledCategories,
      available: widget.poiCategories,
      onChanged: (categories) {
        layer.setCategories(categories);
        widget.onPoiCategories?.call(categories);
        _refreshPoiLayer();
      },
    );
  }

  void openSharedLink(String text) {
    final plan = core.SharedPlan.tryParse(text);
    if (plan == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context).notRouteLink),
      ));
      return;
    }
    model.applySharedPlan(plan);
    if (_mapReady && plan.waypoints.isNotEmpty) {
      _map.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(plan.waypoints.map(_toMap).toList()),
        padding: _kadrPadding(context),
      ));
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        AppLocalizations.of(context).linkPlanLoaded(
          plan.name ?? AppLocalizations.of(context).linkPlanDefaultName,
          plan.waypoints.length,
        ),
      ),
    ));
  }

  /// Wysokość arkusza w pikselach. Trzymana osobno od stanu, bo zmienia się
  /// przy każdej klatce przeciągania — `setState` przerysowywałby wtedy mapę
  /// razem z całą resztą, a chodzi tylko o przesunięcie przycisków.
  final ValueNotifier<double> _sheetPixels = ValueNotifier<double>(0);

  /// Zatrzaski arkusza policzone dla tego ekranu. Ułamki, bo tego oczekuje
  /// [DraggableScrollableSheet], ale liczone z wysokości w dp — inaczej na
  /// niskim telefonie z powiększoną czcionką „peek” ucinałby przycisk.
  /// Wysokość arkusza w pikselach, z podłogą na rozmiar startowy.
  ///
  /// [DraggableScrollableNotification] przychodzi dopiero przy **pierwszym
  /// przeciągnięciu**, więc do tego czasu notyfikator stoi na zerze. Same
  /// piksele nie wystarczą: nakładki muszą siedzieć nad arkuszem już
  /// w pierwszej klatce, zanim ktokolwiek go dotknie.
  ///
  /// W poziomie arkusza nie ma (treść stoi w panelu z boku), więc nakładki
  /// siadają przy dolnej krawędzi mapy.
  double _nadArkuszem(BuildContext context, double zNotyfikatora) => _landscape
      ? MediaQuery.paddingOf(context).bottom
      : math.max(
          zNotyfikatora,
          _snaps(context).peek * MediaQuery.sizeOf(context).height,
        );

  ({double peek, double mid, double full}) _snaps(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    // Uchwyt (24) + linia podsumowania (44) + akcja główna (52) + rząd
    // „Jedź / Udostępnij” (48) + odstępy. Stan złożony musi pokazywać
    // **całą** akcję: arkusz, w którym trzeba przewinąć, żeby dojść do
    // „Jedź”, jest gorszy od dawnego paska na stałe.
    final peekPx = (204 * scale) + MediaQuery.paddingOf(context).bottom;
    final peek = (peekPx / height).clamp(0.14, 0.5);
    return (
      peek: peek,
      // Stan średni nigdy nie zabiera więcej niż 55% ekranu: powyżej tego
      // arkusz przestaje być nakładką na mapę, a staje się ekranem z mapą
      // w tle — a to nie jest ekran, który tu budujemy.
      mid: (peek + 0.24).clamp(peek, 0.55),
      full: 0.92,
    );
  }

  /// Przeciąganie za uchwyt. Sam arkusz reaguje na gest tylko wewnątrz
  /// swojej listy — a uchwyt jest pierwszą rzeczą, za którą sięga palec.
  void _dragSheet(double dy, double height) {
    if (!_sheet.isAttached || height <= 0) return;
    final snaps = _snaps(context);
    final next = (_sheet.size - dy / height).clamp(snaps.peek, snaps.full);
    _sheet.jumpTo(next);
  }

  /// Po puszczeniu uchwytu arkusz siada na najbliższym zatrzasku, zamiast
  /// zostawać w połowie — pół arkusza to stan, którego nikt nie wybrał.
  void _settleSheet() {
    if (!_sheet.isAttached) return;
    final snaps = _snaps(context);
    final size = _sheet.size;
    final target = [snaps.peek, snaps.mid, snaps.full]
        .reduce((a, b) => (a - size).abs() <= (b - size).abs() ? a : b);
    _sheet.animateTo(target,
        duration: MotoMotion.normal, curve: MotoMotion.curve);
  }

  /// Arkusz sam wjeżdża tam, gdzie jest co pokazać: po policzeniu trasy
  /// w stan średni (podsumowanie i „Jedź”), a nie zostaje złożony.
  Future<void> _revealSheet() async {
    if (!_sheet.isAttached) return;
    final snaps = _snaps(context);
    if (_sheet.size >= snaps.mid - 0.01) return;
    await _sheet.animateTo(snaps.mid,
        duration: MotoMotion.slow, curve: MotoMotion.curve);
  }

  Future<void> _openRouteHazards() async {
    final hits = _visibleHazardHits;
    if (hits.isEmpty) return;
    await showRouteHazardsSheet(
      context,
      hazards: hits,
      onShowOnMap: (hazard) {
        if (_mapReady) {
          _map.move(_toMap(hazard.position), 14);
        }
        unawaited(showHazardSheet(context, hazard,
            attribution: widget.hazardAttribution));
      },
      onHide: (hazard) {
        setState(() => _hiddenHazardKeys.add(_hazardKey(hazard)));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final route = model.route;
    final l = AppLocalizations.of(context);
    final snaps = _snaps(context);
    final landscape = _landscape;
    // W poziomie panel stoi po lewej, więc wszystko, co pływa nad mapą,
    // zaczyna się dopiero za nim.
    final panel =
        landscape ? MotoLayout.panelExtent(context) : 0.0;
    // Jedna lista dla obu układów: w pionie kolumna, w poziomie `Wrap`.
    final mapButtons = <Widget>[
      if (widget.curvyStyle != null)
        MapButton(
          icon: Icons.multiline_chart,
          tooltip: _curvyOn ? l.mapCurvyHide : l.mapCurvyShow,
          selected: _curvyOn,
          onPressed: () => widget.onCurvyMap?.call(!_curvyOn),
        ),
      if (widget.poiLayer != null)
        MapButton(
          icon: Icons.local_gas_station_outlined,
          tooltip: _poiOn ? l.mapPoiHide : l.mapPoiShow,
          selected: _poiOn,
          onLongPress: _configurePoiLayer,
          onPressed: () => widget.onPoiMap?.call(!_poiOn),
        ),
      if (widget.explorerLayer != null)
        MapButton(
          icon: Icons.explore_outlined,
          tooltip: _explorerOn ? l.mapExplorerHide : l.mapExplorerShow,
          selected: _explorerOn,
          onPressed: () => widget.onExplorerMap?.call(!_explorerOn),
        ),
      if (route != null)
        MapButton(
          icon: Icons.block,
          tooltip: _blockMode ? l.mapBlockActive : l.mapBlock,
          selected: _blockMode,
          onPressed: () => setState(() => _blockMode = !_blockMode),
        ),
      if (!_phoneLayout) ...[
        MapButton(
          icon: Icons.add,
          tooltip: l.mapZoomIn,
          onPressed: () => _zoom(1),
        ),
        MapButton(
          icon: Icons.remove,
          tooltip: l.mapZoomOut,
          onPressed: () => _zoom(-1),
        ),
      ],
      if (_mapRotation.abs() > 1)
        MapButton(
          icon: Icons.explore,
          tooltip: l.mapNorthUp,
          onPressed: _resetNorth,
        ),
      MapButton(
        icon: _locating ? Icons.hourglass_top : Icons.my_location,
        tooltip: l.mapShowMyLocation,
        onPressed: _locating ? null : _locate,
      ),
    ];
    return Scaffold(
      // Klucze przy dzieciach stosu nie są ozdobą: bez nich warunkowy chip
      // „Liczę…”, wstawiony przed arkuszem, przesuwa indeksy — Flutter
      // dopasowuje `Positioned` po pozycji i buduje arkusz od nowa, a nowy
      // DraggableScrollableSheet podpina `_sheet`, zanim stary zdąży się
      // odpiąć („controller is already attached to a sheet”).
      body: Stack(
        children: [
          Positioned.fill(key: const ValueKey('map'), child: _mapArea(route)),

          // Przyciski mapy jadą nad arkuszem: przy rozłożonym arkuszu
          // wisiałyby pod nim i nie dało się ich dotknąć.
          ValueListenableBuilder<double>(
            key: const ValueKey('mapButtons'),
            valueListenable: _sheetPixels,
            builder: (context, sheet, child) => AnimatedPositioned(
              duration: MotoMotion.fast,
              curve: MotoMotion.curve,
              // Prawe wcięcie: telefon bokiem ma tam wyspę albo wycięcie,
              // pod którym przyciski były nie do trafienia.
              right: MotoSpace.md + MediaQuery.paddingOf(context).right,
              // W poziomie kolumna ma górną granicę pod paskiem górnym —
              // inaczej na 320 dp wysokości czwarty przycisk wchodził pod
              // pasek. Przy braku miejsca `Wrap` zawija ją w drugą kolumnę.
              top: landscape
                  ? MediaQuery.paddingOf(context).top + _topBarReserve
                  : null,
              bottom: _nadArkuszem(context, sheet) + MotoSpace.md,
              child: child!,
            ),
            child: landscape
                ? Wrap(
                    direction: Axis.vertical,
                    verticalDirection: VerticalDirection.up,
                    spacing: MotoSpace.sm,
                    runSpacing: MotoSpace.sm,
                    children: mapButtons.reversed.toList(),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (i, b) in mapButtons.indexed) ...[
                        if (i > 0) const SizedBox(height: MotoSpace.sm),
                        b,
                      ],
                    ],
                  ),
          ),

          if (_curvyOn)
            ValueListenableBuilder<double>(
              key: const ValueKey('curvyLegend'),
              valueListenable: _sheetPixels,
              builder: (context, sheet, child) => Positioned(
                left: panel + MotoSpace.md,
                bottom: _nadArkuszem(context, sheet) + MotoSpace.md,
                child: child!,
              ),
              child: const CurvyLegend(),
            ),

          if (_explorerOn)
            ValueListenableBuilder<double>(
              key: const ValueKey('explorerLegend'),
              valueListenable: _sheetPixels,
              builder: (context, sheet, child) => Positioned(
                left: panel + MotoSpace.md,
                bottom: _nadArkuszem(context, sheet) +
                    MotoSpace.md +
                    (_curvyOn ? 44 : 0),
                child: child!,
              ),
              child: ExplorerLegend(
                showFogHint: !(widget.explorerLayer?.showFog ?? true),
              ),
            ),

          if (widget.trackRecording?.isActive ?? false)
            Positioned(
              key: const ValueKey('recordingChip'),
              top: MediaQuery.paddingOf(context).top + (landscape ? 72 : 120),
              left: panel,
              right: 0,
              child: Center(
                child: ActionChip(
                  avatar: const Icon(Icons.fiber_manual_record, size: 16),
                  label: Text(
                    l.recordingChip((widget.trackRecording!.liveDistanceM / 1000)
                        .toStringAsFixed(1)),
                  ),
                  backgroundColor:
                      Theme.of(context).colorScheme.errorContainer,
                  onPressed: _openTracks,
                ),
              ),
            ),

          Positioned(
            key: const ValueKey('topBar'),
            top: 0,
            left: panel,
            right: 0,
            child: SafeArea(
              bottom: false,
              // Lewe wcięcie już jest w szerokości panelu.
              left: !landscape,
              child: PlannerTopBar(
                model: model,
                offline: widget.offline,
                reconnecting: widget.reconnecting,
                onReconnect: widget.onReconnect,
                onOpenSettings: widget.onOpenSettings,
                onOpenRegions: widget.onOpenRegions,
                onOpenOfflineRouting: widget.onOpenOfflineRouting,
                onOpenAppearance: widget.onOpenAppearance,
                onOpenLibrary:
                    widget.routeLibrary == null ? null : _openLibrary,
                onOpenTracks:
                    widget.trackStore == null ? null : _openTracks,
                onOpenGroup: widget.onOpenGroup,
                groupCount: widget.group?.riderCount,
                onPlanWithAi: model.canPlanWithAi ? _planWithAi : null,
                versionWarning: switch (model.aiBlockReason) {
                  final status? => Phrases.of(context).status.compatibility(status),
                  null => null,
                },
                enforcementWarnings: widget.enforcementWarnings,
                onEnforcementWarnings:
                    widget.hazards.isEmpty ? null : widget.onEnforcementWarnings,
                onSearch: widget.geocoder == null ? null : _search,
                onOpenProfile: () => showProfileSheet(
                      context,
                      model,
                      onFuelRange: widget.onFuelRangeKm == null
                          ? null
                          : _configureFuelRange,
                      onOpenAi: widget.onOpenAi,
                    ),
                onOpenAvoid: () => showAvoidSheet(context, model),
                // Pętla nie wymaga zdolności `round_trip` po stronie silnika:
                // LoopPlanner składa ją ze zwykłych zapytań o trasę.
                onLoop: _planLoop,
              ),
            ),
          ),

          // „Liczę…” pod paskiem górnym, na środku mapy — tam, gdzie patrzy
          // oko czekające na trasę.
          if (model.busy)
            Positioned(
              key: const ValueKey('busy'),
              top: landscape ? 96 : 160,
              left: panel,
              right: 0,
              child: Center(child: BusyChip(progress: model.loopProgress)),
            ),

          // Tryb przenoszenia mówi o sobie na ekranie, nie tylko obwódką
          // pinezki: bez tego dotknięcie mapy raz dodaje punkt, a raz coś
          // przenosi, i nie widać dlaczego.
          if (_movingIndex != null && !model.busy)
            Positioned(
              key: const ValueKey('movingHint'),
              top: landscape ? 88 : 150,
              left: panel + MotoSpace.md,
              right: MotoSpace.md,
              child: StatusBanner(
                tone: StatusTone.info,
                icon: Icons.open_with,
                message: l.movingPoint(_movingIndex! + 1),
                hint: l.movingPointHint,
                actionLabel: l.actionCancel,
                onAction: () => setState(() => _movingIndex = null),
              ),
            ),

          if (landscape)
            Positioned(
              key: const ValueKey('sidePanel'),
              left: 0,
              top: 0,
              bottom: 0,
              width: panel,
              child: _sidePanel(context, route),
            )
          else
          Positioned.fill(
            key: const ValueKey('sheet'),
            // `LayoutBuilder`, bo `extent` z powiadomienia to **ułamek**
            // wysokości rodzica, a nakładki nad arkuszem (przyciski mapy,
            // legenda krętości) potrzebują pikseli. Mnożenie `extent`
            // przez `maxExtent` dawało ułamek razy ułamek — liczbę rzędu
            // 0,4 zamiast ~840 — więc kolumna przycisków siadała 16 dp nad
            // dolną krawędzią ekranu, czyli pod arkuszem. Widać było tylko
            // najwyższy przycisk; zoom był nie do trafienia.
            child: LayoutBuilder(
              builder: (context, constraints) =>
                  NotificationListener<DraggableScrollableNotification>(
                onNotification: (n) {
                  _sheetPixels.value = n.extent * constraints.maxHeight;
                  return false;
                },
                child: DraggableScrollableSheet(
                controller: _sheet,
                initialChildSize: snaps.peek,
                minChildSize: snaps.peek,
                maxChildSize: snaps.full,
                snap: true,
                snapSizes: [snaps.mid],
                // Cień własny, a nie `Material.elevation`: elewacja Materiala
                // rysuje pod krawędzią twardą ciemną kreskę, która na mapie
                // wygląda jak ramka. Ten sam miękki cień noszą pigułki
                // i przyciski mapy, więc nakładki wyglądają jak jedna rodzina.
                builder: (context, scroll) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: MotoRadius.sheet,
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 16,
                        offset: const Offset(0, -2),
                        color:
                            context.tokens.markerShadow.withValues(alpha: 0.18),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      _Uchwyt(
                        onDrag: (dy) =>
                            _dragSheet(dy, MediaQuery.sizeOf(context).height),
                        onDragEnd: _settleSheet,
                      ),
                      Expanded(
                        child: _plannerSheet(context, scroll, route),
                      ),
                    ],
                  ),
                ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Treść arkusza — ta sama w arkuszu na dole (pion) i w panelu bocznym
  /// (poziom). Różni się tylko kontener i to, kto daje `scroll`.
  Widget _plannerSheet(
          BuildContext context, ScrollController scroll, core.Route? route) =>
      PlannerSheet(
        model: model,
        scroll: scroll,
        sidePanel: _landscape,
        attribution: widget.instance.attribution,
        hazardCount: _visibleHazardHits.length,
        onCalculate: _calculate,
        onOpenWaypoints: () => showWaypointSheet(context, model),
        onOpenHazards: _openRouteHazards,
        elevation: widget.elevation,
        onNavigate: route == null ? null : _startNavigation,
        onShare: route == null ? null : _share,
        onSearch: widget.geocoder == null ? null : _search,
        onLocate: _locating ? null : _locate,
        onLoop: _planLoop,
        onSelectVariant: _selectLoopVariant,
        coverageWarning: switch (_coverage) {
          final c? => Phrases.of(context).status.coverage(c),
          null => null,
        },
        onOpenRegions: widget.onOpenRegions,
        onDismissCoverage: () => setState(() => _coverage = null),
        aiVisible: _aiCard,
        onCloseAi: () => setState(() => _aiCardClosed = true),
        onSelectAlternative:
            model.hasAlternatives ? _selectAlternative : null,
        fuelRangeKm: widget.fuelRangeKm,
        routePois: _poiOn ? widget.poiLayer?.pois ?? const [] : const [],
        onClearBlocks: model.blockedAreas.isNotEmpty
            ? () {
                model.clearBlockedAreas();
                unawaited(_calculate());
              }
            : null,
      );

  /// Panel boczny planera w układzie poziomym.
  ///
  /// Arkusz przeciągany z dołu nie ma sensu na 320 dp wysokości: zatrzaski
  /// liczone w ułamkach ekranu degenerują (stan złożony zabiera pół ekranu,
  /// a rozłożony całą mapę). W poziomie miejsce jest z boku, więc treść
  /// arkusza stoi tam na stałe i przewija się sama.
  Widget _sidePanel(BuildContext context, core.Route? route) => DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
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
          child: _plannerSheet(context, _panelScroll, route),
        ),
      );

  Widget _mapArea(core.Route? route) {
    // Kafle idą za motywem aplikacji: w planerze ciemna mapa pod jasnym
    // interfejsem (albo odwrotnie) świeci w oczy dokładnie tam, gdzie się
    // patrzy. Ekran jazdy ma inne źródło jasności — patrz NavigationPage.
    final brightness = Theme.of(context).brightness;
    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        // Kadr z zasiegu danych instancji. Krakow zostaje tylko jako
        // awaryjny srodek, gdy instancja nie daje kafli.
        initialCameraFit: widget.mapStyle?.coverage == null
            ? null
            : CameraFit.bounds(
                bounds: widget.mapStyle!.coverage!,
                padding: const EdgeInsets.all(24),
              ),
        initialCenter: const fm.LatLng(50.05, 19.94),
        initialZoom: 9,
        onMapEvent: _onMapEvent,
        onTap: (_, point) => _onMapTap(_toCore(point)),
        // Gdy zasieg byl znany juz przy budowie, initialCameraFit zrobil
        // swoje. Gdy kafle dopiero leca - dopasowanie przyjdzie
        // z didUpdateWidget, wiec nie wolno go tu zablokowac.
        onMapReady: () {
          _mapReady = true;
          if (widget.mapStyle?.coverage != null) {
            _fittedToCoverage = true;
          }
          _refreshPoiLayer();
          _refreshExplorerViewport();
        },
      ),
      children: [
        // Brak kafli nie blokuje planowania: trasa i punkty rysują się tak
        // samo, po prostu bez tła.
        if (widget.mapStyle != null) widget.mapStyle!.layer(brightness),
        // Krętość idzie NAD mapą, ale POD trasą: warstwa ma pomagać wybrać
        // drogę, a nie zasłaniać tej już wybranej.
        if (_curvyOn) widget.curvyStyle!.layer(brightness),
        if (_explorerOn) ...[
          ExplorerFogLayer(
            cells: widget.explorerLayer?.fogCells ?? const [],
            visible: widget.explorerLayer?.showFog ?? false,
          ),
          ExplorerTracksLayer(
            lines: widget.explorerLayer?.trackLines ?? const [],
            visible: true,
          ),
        ],
        if (route != null)
          _RysowanaTrasa(
            points: _mapPoints(route),
            // Kolorowanie wg krętości tylko przy włączonej mapie krętości:
            // kto o nią poprosił, ten pyta „którędy kręto” — i ma dostać
            // odpowiedź także o trasie, nie tylko o drogach obok niej.
            runs: _curvyOn ? _kretosc(route) : const [],
            surfaceRuns: _nawierzchnia(route),
          ),
        MarkerLayer(markers: _markers(context)),
      ],
    );
  }

  /// Punkty trasy w układzie mapy, policzone raz na trasę. Przeliczanie ich
  /// w każdej klatce animacji rysowania kosztowałoby tyle, co sama animacja.
  List<fm.LatLng> _mapPoints(core.Route route) {
    if (!identical(route, _pointsFor)) {
      _pointsFor = route;
      _cachedPoints = [for (final p in route.points) _toMap(p)];
    }
    return _cachedPoints;
  }

  core.Route? _pointsFor;
  List<fm.LatLng> _cachedPoints = const [];

  /// Odcinki trasy pogrupowane krętością, w układzie mapy. Liczone raz na
  /// trasę: przechodzenie po całej geometrii w każdej klatce animacji
  /// rysowania kosztowałoby więcej niż samo rysowanie.
  List<({List<fm.LatLng> points, core.CurvatureBand band})> _kretosc(
      core.Route route) {
    if (!identical(route, _runsFor)) {
      _runsFor = route;
      _cachedRuns = [
        for (final run in core.curvatureRuns(route.points))
          (points: [for (final p in run.points) _toMap(p)], band: run.band),
      ];
    }
    return _cachedRuns;
  }

  core.Route? _runsFor;
  List<({List<fm.LatLng> points, core.CurvatureBand band})> _cachedRuns =
      const [];

  /// Odcinki nawierzchni z odpowiedzi silnika — kolor na linii trasy.
  List<({List<fm.LatLng> points, core.SurfaceBand band})> _nawierzchnia(
      core.Route route) {
    final details = route.details;
    if (details == null || details.surfaceRuns.isEmpty) return const [];
    return [
      for (final run in details.surfaceRuns)
        (
          points: [for (final p in run.points) _toMap(p)],
          band: run.band,
        ),
    ];
  }

  static String? _closedHint(String? hours, Phrases phrases) {
    if (hours == null || hours.trim().isEmpty) return null;
    if (core.OpeningHours.isOpen(hours, DateTime.now())) return null;
    return phrases.messages.closedNow(hours);
  }

  List<Marker> _markers(BuildContext context) {
    final phrases = Phrases.of(context);
    final pois = _poiOn ? widget.poiLayer?.pois ?? const [] : const [];
    return [
      for (final poi in pois)
        Marker(
          point: _toMap(poi.position),
          width: 28,
          height: 28,
          child: PoiMarker(
            category: poi.category,
            label: poi.label,
            closedHint: _closedHint(poi.tags['opening_hours'], phrases),
            onTap: () => model.addWaypoint(poi.position, name: poi.label),
          ),
        ),
      for (final hazard in _routeHazards)
        Marker(
          point: _toMap(hazard.position),
          width: 34,
          height: 34,
          child: HazardMarker(
            kind: hazard.kind,
            tooltip: hazard.name == null
                ? null
                : '${phrases.hazards.label(hazard.kind)} — ${hazard.name}',
            onTap: () => showHazardSheet(
              context,
              hazard,
              attribution: widget.hazardAttribution,
              onAddWaypoint: () => model.addWaypoint(
                hazard.position,
                name: phrases.hazards.label(hazard.kind),
              ),
            ),
          ),
        ),
      // Uczestnicy grupy: NAD ostrzeżeniami, POD pinezkami punktów trasy.
      // Kolega nie może zasłonić punktu, który się właśnie stawia palcem.
      for (final rider in widget.group?.state?.riders ?? const <core.GroupRider>[])
        Marker(
          point: _toMap(rider.position),
          width: 44,
          height: 44,
          child: RiderMarker(
            riderId: rider.riderId,
            label: rider.name,
            headingDeg: rider.headingDeg,
            stale: rider.stale,
          ),
        ),
      if (_here != null)
        Marker(
          point: _toMap(_here!),
          width: 24,
          height: 24,
          child: const HereDot(),
        ),
      for (var i = 0; i < model.waypoints.length; i++)
        Marker(
          point: _toMap(model.waypoints[i].position),
          width: 44,
          height: 44,
          child: WaypointPin(
            // Klucz po pozycji, a nie po numerze: bez niego skasowanie
            // punktu przenosiłoby animację na sąsiada i pinezki
            // podskakiwałyby bez powodu.
            key: ValueKey(model.waypoints[i].position),
            waypoint: model.waypoints[i],
            // Numer liczony od 1, tak jak w komunikatach rdzenia
            // („Punkt 2 lezy poza pobranym regionem").
            number: i + 1,
            moving: _movingIndex == i,
            onTap: () => _openWaypoint(i),
          ),
        ),
    ];
  }
}

/// Uchwyt arkusza. Poza wyglądem ma zadanie: łapie gest przeciągania, którego
/// sam [DraggableScrollableSheet] nie widzi (reaguje tylko wewnątrz swojej
/// listy), a to za uchwyt sięga palec.
class _Uchwyt extends StatelessWidget {
  const _Uchwyt({required this.onDrag, required this.onDragEnd});

  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (d) => onDrag(d.delta.dy),
      onVerticalDragEnd: (_) => onDragEnd(),
      child: SizedBox(
        height: 24,
        width: double.infinity,
        child: Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.outlineVariant,
              borderRadius: MotoRadius.sm,
            ),
          ),
        ),
      ),
    );
  }
}

/// Trasa rysowana od startu do mety.
///
/// Animacja niesie treść, a nie ozdobę: pokazuje kierunek przejazdu i to,
/// którędy trasa idzie, zanim oko samo prześledzi kreskę. Obwódka pod linią
/// jest po to, żeby na mapie z żółtymi drogami trasa nie gubiła się przy
/// każdym skrzyżowaniu.
class _RysowanaTrasa extends StatelessWidget {
  const _RysowanaTrasa({
    required this.points,
    this.runs = const [],
    this.surfaceRuns = const [],
  });

  final List<fm.LatLng> points;

  /// Trasa pocięta na odcinki wg krętości. Pusta lista znaczy „rysuj jednym
  /// kolorem” — tak wygląda planer, dopóki nikt nie poprosił o mapę krętości.
  final List<({List<fm.LatLng> points, core.CurvatureBand band})> runs;

  /// Nawierzchnia z OSM — ma pierwszeństwo przed krętością, gdy jest dostępna.
  final List<({List<fm.LatLng> points, core.SurfaceBand band})> surfaceRuns;

  /// Kolory pasm są **te same**, co w nakładce i w legendzie
  /// ([MapStyle.curvyLegend]). Dwa różne czerwone na „bardzo kręte”
  /// znaczyłyby, że trasa i mapa pod nią mówią o czymś innym.
  static Color _kolor(BuildContext context, core.CurvatureBand band) =>
      switch (band) {
        core.CurvatureBand.mocno => const Color(0xFFD4145A),
        core.CurvatureBand.krete => const Color(0xFFF26B0F),
        core.CurvatureBand.lekko => const Color(0xFFF2B705),
        // Prosto zostaje kolorem trasy: brak krętości to brak wyróżnienia,
        // a nie czwarty kolor do odczytania.
        core.CurvatureBand.prosto => context.tokens.routeLine,
      };

  static Color _kolorNawierzchni(
    BuildContext context,
    core.SurfaceBand band,
  ) =>
      switch (band) {
        core.SurfaceBand.paved => context.tokens.routeLine,
        core.SurfaceBand.gravel => const Color(0xFFB8860B),
        core.SurfaceBand.unpaved => const Color(0xFF8B4513),
        core.SurfaceBand.unknown => context.tokens.routeLine,
      };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return TweenAnimationBuilder<double>(
      // Klucz po tożsamości listy: nowa trasa rysuje się od nowa, ta sama
      // (np. po przesunięciu mapy) nie mruga.
      key: ValueKey(points),
      tween: Tween(begin: 0, end: 1),
      duration: MotoMotion.draw,
      curve: Curves.easeOutCubic,
      builder: (context, t, _) {
        final count = (points.length * t).round().clamp(2, points.length);
        final drawn = points.sublist(0, count);
        return PolylineLayer(
          polylines: [
            // Obwódka zawsze pod spodem i zawsze cała: to ona odkleja trasę
            // od mapy, niezależnie od tego, ilu kolorów użyjemy wyżej.
            Polyline(points: drawn, strokeWidth: 9, color: tokens.routeCasing),
            if (surfaceRuns.isNotEmpty)
              for (final run in _przycietePow(surfaceRuns, count))
                Polyline(
                  points: run.points,
                  strokeWidth: 5,
                  color: _kolorNawierzchni(context, run.band),
                )
            else if (runs.isEmpty)
              Polyline(points: drawn, strokeWidth: 5, color: tokens.routeLine)
            else
              for (final run in _przyciete(runs, count))
                Polyline(
                  points: run.points,
                  strokeWidth: 5,
                  color: _kolor(context, run.band),
                ),
          ],
        );
      },
    );
  }

  /// Odcinki przycięte do tego, co zdążyła narysować animacja.
  ///
  /// Indeksy odcinków są liczone w tej samej przestrzeni, co [points], więc
  /// wystarczy je odciąć na [count] — bez tego cała kolorowa trasa
  /// pojawiałaby się od razu, a obwódka dojeżdżałaby do niej z opóźnieniem.
  static List<({List<fm.LatLng> points, core.SurfaceBand band})> _przycietePow(
    List<({List<fm.LatLng> points, core.SurfaceBand band})> runs,
    int count,
  ) {
    final out = <({List<fm.LatLng> points, core.SurfaceBand band})>[];
    var zjedzone = 0;
    for (final run in runs) {
      final wnosi = out.isEmpty ? run.points.length : run.points.length - 1;
      if (zjedzone + wnosi <= count) {
        out.add(run);
        zjedzone += wnosi;
      } else {
        final need = count - zjedzone + (out.isEmpty ? 0 : 1);
        if (need >= 2) {
          out.add((points: run.points.sublist(0, need), band: run.band));
        }
        break;
      }
    }
    return out;
  }

  static List<({List<fm.LatLng> points, core.CurvatureBand band})> _przyciete(
    List<({List<fm.LatLng> points, core.CurvatureBand band})> runs,
    int count,
  ) {
    final out = <({List<fm.LatLng> points, core.CurvatureBand band})>[];
    var zjedzone = 0;
    for (final run in runs) {
      // Sąsiednie odcinki dzielą punkt styku, więc każdy kolejny wnosi
      // o jeden punkt mniej, niż ma.
      final wnosi = out.isEmpty ? run.points.length : run.points.length - 1;
      if (zjedzone + wnosi <= count) {
        out.add(run);
        zjedzone += wnosi;
        continue;
      }
      final zostalo = count - zjedzone;
      if (zostalo >= 2) {
        out.add((points: run.points.sublist(0, zostalo), band: run.band));
      }
      break;
    }
    return out;
  }
}

/// Dwie drogi podania trasy dalej — plik i link.
enum _ShareKind { gpx, link }
