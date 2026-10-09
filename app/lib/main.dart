import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';
import 'package:moto_core/moto_core.dart';
import 'package:path_provider/path_provider.dart';

import 'src/data/corridor_sources.dart';
import 'src/data/route_library_store.dart';
import 'src/data/track_store.dart';
import 'src/planner/explorer_layer.dart';
import 'src/track/track_recording_controller.dart';
import 'src/data/hazards_client.dart';
import 'src/data/http_transport_impl.dart';
import 'src/data/incoming_links.dart';
import 'src/data/instance_compatibility.dart';
import 'src/data/instance_config.dart';
import 'src/text/phrases.dart';
import 'src/data/profile_assets.dart';
import 'src/data/region_store.dart';
import 'src/data/regions_client.dart';
import 'src/data/settings_store.dart';
import 'src/data/valhalla_config.dart';
import 'src/group/group_controller.dart';
import 'src/group/group_page.dart';
import 'src/group/group_scanner_page.dart';
import 'src/group/mqtt_group_transport.dart';
import 'src/map/map_style.dart';
import 'src/map/map_tile_cache.dart';
import 'src/navigation/position_source.dart';
import 'src/navigation/tts_speaker.dart';
import 'src/planner/planner_model.dart';
import 'src/planner/planner_page.dart';
import 'src/planner/poi_layer.dart';
import 'src/routing/valhalla_ffi_actor.dart';
import 'src/settings/ai_page.dart';
import 'src/settings/appearance_page.dart';
import 'src/settings/instance_page.dart';
import 'src/settings/offline_routing_page.dart';
import 'src/settings/regions_page.dart';
import 'src/ui/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MapTileCache.init();
  final settings = await SettingsStore.open();
  runApp(MotoAzymutApp(settings: settings));
}

class MotoAzymutApp extends StatefulWidget {
  const MotoAzymutApp({
    super.key,
    required this.settings,
    this.incomingLinks = const PlatformIncomingLinks(),
  });

  final SettingsStore settings;

  /// Trasy przychodzące linkiem (`motoazymut://plan#…`). Wstrzykiwane,
  /// żeby testy nie potrzebowały Androida.
  final IncomingLinks incomingLinks;

  @override
  State<MotoAzymutApp> createState() => _MotoAzymutAppState();
}

class _MotoAzymutAppState extends State<MotoAzymutApp>
    with WidgetsBindingObserver {
  final HttpClientTransport _transport = HttpClientTransport();

  /// Transport do sond, czyli do zapytań stojących **przed** pierwszym
  /// ekranem: `instance.json` i kategorie POI. Osobny wyłącznie dla timeoutu —
  /// trzydzieści sekund jest właściwe dla trasy przez pół kraju, ale na starcie
  /// znaczy pół minuty pustego ekranu w miejscu bez zasięgu.
  final HttpClientTransport _probeTransport =
      HttpClientTransport(timeout: const Duration(seconds: 4));
  late final HazardsClient _hazards = HazardsClient(transport: _transport);
  late final RegionsClient _regionsClient = RegionsClient(transport: _transport);

  /// Nawigator aplikacji. `context` tego stanu siedzi **nad** [MaterialApp],
  /// więc `Navigator.of(context)` z tego miejsca nie ma czego znaleźć —
  /// ekrany pchamy kluczem.
  final GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();

  /// Silnik routingu na telefonie. `null`, dopóki nie ma czym liczyć:
  /// bez biblioteki natywnej (aplikacja zbudowana bez submodułów) albo
  /// bez pobranego pliku routingu. Kompozyt widzi wtedy sam `remote`.
  RoutingProvider? _offlineRouting;

  /// Aktor trzymający uchwyt Valhalli w izolacie roboczej. Przypisany do
  /// **jednego** pliku kafli — zmiana regionu znaczy nowego aktora.
  ValhallaFfiActor? _actor;
  String? _actorGraphPath;

  /// Raster wysokości wpięty w aktualny silnik offline. Trzymany osobno,
  /// bo użytkownik może dociągnąć sam raster do regionu, którego kafle
  /// routingu już ma — a wtedy silnik trzeba przebudować mimo tych samych
  /// kafli.
  String? _actorElevationPath;

  /// Czy ta wersja aplikacji w ogóle ma bibliotekę natywną. Liczone raz:
  /// to nie zmienia się w trakcie życia procesu, a odpowiedź jest inna
  /// niż „nie pobrałeś pliku routingu” i UI musi je rozróżniać.
  late final bool _hasNativeEngine = ValhallaFfiActor.libraryAvailable();

  /// Korytarze widziane przez planer. Warstwa pośrednia, bo źródło zmienia
  /// się w trakcie życia planera (przełączony region, dociągnięta baza),
  /// a przebudowa modelu kasowałaby ułożone punkty trasy.
  final ActiveCorridorSource _corridorSource = ActiveCorridorSource();

  /// Regiony pobrane na telefon. `null`, dopóki nie znamy katalogu danych —
  /// `path_provider` jest asynchroniczny, a ekran ma wstać od razu.
  RegionStore? _regions;

  /// Katalog regionów z instancji. Pusty, gdy instancja go nie wystawia.
  List<RegionListing> _regionCatalog = const [];
  InstanceConfig? _instance;
  PlannerModel? _planner;
  MapStyle? _mapStyle;

  /// Nakładka „mapa krętości”. `null`, gdy instancja jej nie wystawia —
  /// przełącznik w planerze wtedy w ogóle się nie pojawia, zamiast
  /// włączać pustą warstwę.
  MapStyle? _curvyStyle;
  ElevationSource? _elevationSource;
  bool _loadingProfiles = false;

  /// Czy trwa odtwarzanie zapamiętanej instancji przy starcie. Osobno od
  /// [_loadingProfiles], bo to jest stan **przed** pierwszym ekranem, a nie
  /// przełączanie instancji w działającej aplikacji.
  late bool _restoring = widget.settings.instanceUrl != null;

  /// Powód, dla którego mimo zapamiętanego adresu stoimy na ekranie
  /// instancji. `null`, gdy nikt nie próbował albo się udało. Sam wyjątek,
  /// a nie zdanie — zdanie zależy od języka, który można jeszcze zmienić.
  Object? _restoreError;

  /// Czy pracujemy na **zapamiętanym** opisie instancji.
  ///
  /// To nie jest „brak sieci" — tego nie sprawdzamy i sprawdzać nie chcemy.
  /// To znaczy tyle: instancja nie odpowiedziała, więc zdolności znamy z
  /// ostatniego razu, a trasy policzy telefon. Użytkownik musi to widzieć,
  /// bo od tego zależy, czego może się po aplikacji spodziewać.
  bool _offline = false;

  /// Trwa próba powrotu na instancję. Strażnik przed dwiema równoległymi
  /// sondami: przycisk i powrót z tła potrafią trafić w tę samą chwilę.
  bool _reconnecting = false;

  /// Warstwa ostrzeżeń. Pusta, dopóki się nie wczyta albo gdy instancja
  /// jej nie ma — planowanie działa tak samo, po prostu bez fotoradarów.
  List<Hazard> _hazardList = const [];

  /// Kategorie POI, które ta instancja faktycznie ma. Model wybiera z nich,
  /// zamiast wymyślać własne — wtedy filtr w bazie nie zwraca pustki.
  List<String> _poiCategories = const [];

  RouteLibraryStore? _routeLibrary;
  TrackStore? _trackStore;
  ExplorerLayerController? _explorerLayer;
  TrackRecordingController? _trackRecording;
  PoiLayerController? _poiLayer;

  /// Linki idą jednym strumieniem — i ten z uruchomienia, i te dochodzące
  /// w trakcie. Planer nie musi wiedzieć, którędy trasa przyszła.
  final StreamController<String> _links = StreamController<String>.broadcast();
  StreamSubscription<String>? _linkSub;

  /// Jazda w grupie. Właścicielem jest **ten** stan, a nie planer — z tego
  /// samego powodu, dla którego trzyma tu planer i strumień linków: grupa ma
  /// przeżyć przejście planer → ekran jazdy → planer, a kontroler stworzony
  /// w [PlannerPage] ginąłby przy każdym wejściu w nawigację.
  GroupController? _group;
  MqttGroupTransport? _groupTransport;
  GroupInvite? _invite;

  /// Link, który przyszedł, zanim planer stanął (brak instancji, wczytywanie
  /// profili). Czeka zamiast zniknąć — trafienie w link bez skonfigurowanej
  /// instancji jest typowym pierwszym kontaktem z aplikacją.
  String? _pendingLink;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Wymuszona orientacja (np. poziom na nawigacji motocyklowej) musi
    // obowiązywać od pierwszej klatki, a nie dopiero po wejściu w „Wygląd”.
    unawaited(_orientation.apply());
    unawaited(_openRegionStore());
    unawaited(_openRouteLibrary());
    unawaited(_openTrackStore());
    _linkSub = widget.incomingLinks.links().listen(_onLink);
    unawaited(_takeInitialLink());
    if (_restoring) unawaited(_restoreInstance());
  }

  Future<void> _takeInitialLink() async {
    final link = await widget.incomingLinks.takeInitial();
    if (link != null && mounted) _onLink(link);
  }

  /// Zaproszenie do grupy i plan trasy przychodzą tym samym kanałem — patrz
  /// [isGroupLink] po powód, dla którego rozstrzyga o tym host.
  void _onLink(String link) {
    if (isGroupLink(link)) {
      final invite = GroupInvite.tryParse(link);
      if (invite != null) {
        unawaited(_joinGroup(invite));
        return;
      }
    }
    if (!_links.hasListener) {
      _pendingLink = link;
      return;
    }
    _links.add(link);
  }

  /// Link czekający na planer wchodzi dopiero po klatce — wcześniej ekran
  /// jeszcze nie zdążył się na strumień zapisać.
  void _flushPendingLink() {
    final link = _pendingLink;
    if (link == null) return;
    _pendingLink = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _links.hasListener) _links.add(link);
    });
  }

  /// Powrót z tła to najtańszy moment na sprawdzenie, czy zasięg wrócił:
  /// użytkownik i tak właśnie patrzy na ekran, a radio już nie śpi. Dlatego
  /// nie ma tu żadnego odpytywania w pętli — w trasie kosztowałoby baterię
  /// za informację, po którą nikt w tej chwili nie sięga.
  /// Język aplikacji: wymuszony w ustawieniach albo pierwszy obsługiwany
  /// z listy języków systemu.
  Locale get _locale => switch (widget.settings.languageCode) {
        final code? => Locale(code),
        null => resolveLocale(
            WidgetsBinding.instance.platformDispatcher.locales),
      };

  Phrases get _phrases => phrasesFor(_locale);

  /// Zdania dla modeli, które nie znają `BuildContext`. Wołane po każdej
  /// zmianie języka i przy każdym nowym modelu.
  void _applyPhrases() {
    final phrases = _phrases;
    _planner?.phrases = phrases;
    final group = _group;
    if (group != null) {
      group.phrases = phrases;
      if (group.speaker case final TtsSpeaker tts) {
        tts.language = phrases.speechLocale;
      }
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (widget.settings.languageCode != null) return;
    setState(_applyPhrases);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _offline) {
      unawaited(_reconnect());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSub?.cancel();
    unawaited(_links.close());
    _transport.close();
    _probeTransport.close();
    _planner?.dispose();
    _poiLayer?.dispose();
    _trackRecording?.dispose();
    _explorerLayer?.dispose();
    _group?.dispose();
    unawaited(_groupTransport?.close());
    _corridorSource.close();
    _actor?.dispose();
    _regions?.dispose();
    super.dispose();
  }

  /// Sklep regionów siedzi w katalogu wsparcia aplikacji, a nie w cache:
  /// system czyści cache, kiedy zabraknie miejsca, a 2 GB kafli pobranych
  /// przed wyjazdem mają przeżyć do wyjazdu.
  Future<void> _openRouteLibrary() async {
    try {
      final store = await RouteLibraryStore.open();
      if (!mounted) return;
      setState(() => _routeLibrary = store);
    } on Object catch (_) {
      // Brak biblioteki nie blokuje planowania.
    }
  }

  Future<void> _openTrackStore() async {
    try {
      final store = await TrackStore.open();
      final explorer = ExplorerLayerController(store: store);
      await explorer.reload();
      final recording = TrackRecordingController(
        store: store,
        positions: const LocationManagerPositionSource(),
        backgroundLocation: const PlatformBackgroundLocation(),
        keepBackgroundActive: () => _group != null,
        onTrackSaved: () => explorer.onStoreChanged(),
      );
      if (!mounted) {
        recording.dispose();
        explorer.dispose();
        return;
      }
      setState(() {
        _trackStore = store;
        _explorerLayer = explorer;
        _trackRecording = recording;
      });
    } on Object catch (_) {
      // Brak magazynu nagrań nie blokuje planowania.
    }
  }

  Future<void> _openRegionStore() async {
    try {
      final base = await getApplicationSupportDirectory();
      final store = RegionStore(directory: Directory('${base.path}/regions'));
      await store.load();
      if (!mounted) {
        store.dispose();
        return;
      }
      setState(() => _regions = store);
      final instance = _instance;
      _refreshCorridors(instance);
      unawaited(_refreshOfflineEngine());
      // Bez warunku na instancję: pobrany region ma się pokazać także wtedy,
      // gdy sonda startowa jeszcze trwa albo się nie udała.
      unawaited(_loadTiles(instance));
      unawaited(_loadCurvyTiles(instance));
    } on Object catch (_) {
      // Brak dostępu do katalogu = brak trybu offline. Reszta działa.
    }
  }

  /// Połączenie z zapamiętaną instancją przy starcie.
  ///
  /// Adres był zapamiętywany, ale służył wyłącznie do wypełnienia pola —
  /// po każdym uruchomieniu trzeba było przeklikać „Sprawdź połączenie"
  /// i „Używaj tej instancji", zanim dało się cokolwiek zaplanować. Na
  /// postoju, w rękawicy, to dwa dotknięcia za dużo.
  ///
  /// Zdolności próbujemy pobrać od nowa: instancja mogła w międzyczasie
  /// dostać nowe dane albo stracić którąś warstwę. Ale kiedy nie odpowiada,
  /// wchodzimy na **zapamiętany** opis, zamiast odsyłać na ekran adresu.
  ///
  /// Bez tego cały tryb offline był nieosiągalny: kafle, graf Valhalli i baza
  /// korytarzy leżały pobrane na telefonie, a wejście do nich prowadziło przez
  /// jedno zapytanie HTTP. Motocyklista pobiera region **przed** wyjazdem
  /// właśnie dlatego, że tam, gdzie jedzie, zasięgu nie ma.
  Future<void> _restoreInstance() async {
    final saved = widget.settings.instanceUrl;
    if (saved == null) return;
    try {
      final config = await _probeInstance(saved);
      if (!mounted) return;
      setState(() => _restoring = false);
      await _useInstance(config);
    } on Object catch (e) {
      if (!mounted) return;
      final cached = _cachedInstance(saved);
      if (cached != null) {
        setState(() => _restoring = false);
        await _useInstance(cached, offline: true);
        return;
      }
      // Nie ma czego odtworzyć: albo pierwsze uruchomienie skończyło się
      // na wpisaniu adresu, albo zapis jest uszkodzony. Wtedy ekran
      // instancji — ale z powodem, a nie w milczeniu, bo w milczeniu
      // wygląda to dokładnie jak pierwsze uruchomienie.
      setState(() {
        _restoring = false;
        _restoreError = e;
      });
    }
  }

  /// Sonda `instance.json`. Rzuca, gdy instancja nie odpowiada — obsługa
  /// tego wyjątku jest tym, co odróżnia start online od startu bez zasięgu.
  Future<InstanceConfig> _probeInstance(Uri baseUrl) async {
    final reply = await _probeTransport
        .get(baseUrl.replace(path: '${baseUrl.path}/instance.json'));
    if (!reply.ok) throw StateError('HTTP ${reply.statusCode}');
    return InstanceConfig.fromJson(baseUrl, reply.body);
  }

  /// Zapamiętany opis instancji, o ile jest i daje się sparsować.
  /// Uszkodzony zapis traktujemy jak jego brak — start ma się udać albo
  /// uczciwie skończyć na ekranie adresu, nigdy wywalić.
  InstanceConfig? _cachedInstance(Uri baseUrl) {
    final snapshot = widget.settings.instanceSnapshot;
    if (snapshot == null) return null;
    try {
      return InstanceConfig.fromJson(baseUrl, snapshot);
    } on Object catch (_) {
      return null;
    }
  }

  /// [offline] mówi, że [config] pochodzi z pamięci, a nie z odpowiedzi
  /// serwera. Poza znacznikiem na ekranie nic się przez to nie zmienia:
  /// planer składa się tak samo, a warstwy sieciowe padają po cichu.
  Future<void> _useInstance(
    InstanceConfig config, {
    bool offline = false,
  }) async {
    setState(() => _loadingProfiles = true);
    final profiles = await const ProfileAssets().load(only: config.profileIds);
    // Adres i opis zapisujemy razem: to z tej pary wstaje aplikacja bez
    // zasięgu. Opis odtworzony z pamięci wraca tu ze swoim własnym `raw`,
    // więc ponowny zapis jest tożsamościowy.
    await widget.settings.rememberInstance(config.baseUrl, config.raw);
    // Kategorie POI muszą być **przed** zbudowaniem planera: model dostaje
    // je w prompcie, a planer trzyma go od chwili powstania.
    final categories = await _loadPoiCategories(config);
    if (!mounted) return;
    // Przed zbudowaniem planera: model dostaje zrodlo raz i trzyma je do konca.
    _refreshCorridors(config);
    _poiLayer?.dispose();
    _poiLayer = _poiLayerFor(config);
    setState(() {
      _instance = config;
      _offline = offline;
      _mapStyle = null;
      _curvyStyle = null;
      _planner?.dispose();
      _poiCategories = categories;
      _planner = PlannerModel(
        routing: _routing(config),
        profiles: profiles,
        profileId: widget.settings.profileId,
        corridors: _corridorSource,
        places: _places(config),
        tripPlanner: _tripPlanner(config, profiles),
        aiBlockReason: _aiBlockReason(config),
        tuning: ProfileTuning(
          curviness: widget.settings.curviness,
          detourTolerance: widget.settings.detourTolerance,
        ),
      )..phrases = _phrases;
      _loadingProfiles = false;
      _hazardList = const [];
    });
    _hazards.clear();
    unawaited(_loadTiles(config));
    unawaited(_loadCurvyTiles(config));
    // Ostrzeżenia i katalog regionów są wyłącznie z sieci. Przy starcie
    // z pamięci nie ma ich skąd wziąć, a samo pytanie to tylko zajęte
    // gniazdo i obudzone radio. Wejdą przy powrocie na instancję.
    if (!offline) {
      unawaited(_loadHazards(config));
      unawaited(_loadRegionCatalog(config));
    }
  }

  /// Wejście na zapamiętany opis z ekranu instancji. `null`, gdy nie ma czego
  /// odtworzyć — przycisk pojawia się tylko wtedy, gdy naprawdę jest dokąd
  /// wrócić.
  ///
  /// Bez tego ekran instancji był bez zasięgu ślepą uliczką: wejście w niego
  /// z menu planera zeruje `_instance`, a wyjście prowadziło wyłącznie przez
  /// udaną odpowiedź serwera.
  VoidCallback? get _useCachedInstance {
    final saved = widget.settings.instanceUrl;
    if (saved == null) return null;
    final cached = _cachedInstance(saved);
    if (cached == null) return null;
    return () => unawaited(_useInstance(cached, offline: true));
  }

  /// Powrót na instancję po starcie z pamięci.
  ///
  /// Kiedy opis jest ten sam, co zapamiętany, **nie** przebudowujemy planera:
  /// [_useInstance] go `dispose()`uje, a to skasowałoby ułożone punkty trasy.
  /// Nagrodą za powrót jest wtedy sam routing z instancji (kompozyt pyta ją
  /// pierwszą) plus warstwy sieciowe. Przebudowa należy się dopiero wtedy,
  /// gdy instancja odpowiedziała czymś innym niż ostatnio — bo wtedy zmieniły
  /// się zdolności, z których planer powstał.
  Future<void> _reconnect() async {
    final config = _instance;
    if (config == null || _reconnecting) return;
    setState(() => _reconnecting = true);
    try {
      final fresh = await _probeInstance(config.baseUrl);
      if (!mounted) return;
      if (fresh.raw != config.raw) {
        setState(() => _reconnecting = false);
        await _useInstance(fresh);
        return;
      }
      setState(() {
        _offline = false;
        _reconnecting = false;
      });
      unawaited(_loadTiles(fresh));
      unawaited(_loadCurvyTiles(fresh));
      unawaited(_loadHazards(fresh));
      unawaited(_loadRegionCatalog(fresh));
    } on Object catch (_) {
      // Nadal poza zasięgiem. Znacznik zostaje tam, gdzie był — komunikat
      // o nieudanej próbie powrotu nie niesie nic ponad to, co użytkownik
      // już widzi.
      if (mounted) setState(() => _reconnecting = false);
    }
  }

  Future<void> _loadRegionCatalog(InstanceConfig config) async {
    final catalog = await _regionsClient.load(config);
    if (!mounted) return;
    setState(() => _regionCatalog = catalog);
  }

  /// Ścieżka do pobranego pliku danego rodzaju ([RegionKind]) z wybranego
  /// regionu — o ile użytkownik jakiś wybrał i plik nadal istnieje.
  String? _localFile(String kind) {
    final id = widget.settings.offlineRegionId;
    final store = _regions;
    if (id == null || store == null) return null;
    final path = store[id]?.paths[kind];
    if (path == null || !File(path).existsSync()) return null;
    return path;
  }

  /// Kafle wczytujemy po starcie planera. Gdyby instancja ich nie miała
  /// albo plik był niedostępny, planowanie i tak działa — mapa jest wtedy
  /// bez tła, ale trasa rysuje się normalnie.
  ///
  /// [config] bywa `null`: sklep regionów otwiera się niezależnie od tego,
  /// czy i kiedy instancja odpowiedziała, a pobrany plik nie potrzebuje jej
  /// pozwolenia, żeby się wyświetlić.
  Future<void> _loadTiles(InstanceConfig? config) async {
    // Pobrany region wygrywa z instancją: po to został pobrany. Ten sam
    // PmTilesVectorTileProvider czyta plik i adres HTTP, więc offline to
    // podmiana źródła, a nie druga implementacja warstwy.
    final local = _localFile(RegionKind.tiles);
    final remote = config != null && config.can('tiles')
        ? config.endpointUri('tiles')?.toString()
        : null;
    final tiles = local ?? remote;
    if (tiles == null) return;
    try {
      final style = await MapStyle.load(tiles);
      if (!mounted) return;
      setState(() => _mapStyle = style);
    } on Object catch (_) {
      // Cicho, ale nie na ślepo: brak kafli widać na ekranie.
    }
  }

  /// Kafle „mapy krętości”. Powstają w osobnym kroku pipeline'u i wymagają
  /// tippecanoe, więc instancja z pełną mapą wcale nie musi ich mieć —
  /// stąd osobna zdolność `curvy_map`, a nie założenie z kodu.
  Future<void> _loadCurvyTiles(InstanceConfig? config) async {
    final local = _localFile(RegionKind.curvy);
    final remote = config != null && config.can('curvy_map')
        ? config.endpointUri('curvy')?.toString()
        : null;
    final tiles = local ?? remote;
    if (tiles == null) return;
    try {
      final style = await MapStyle.loadCurvy(tiles);
      if (!mounted) return;
      setState(() => _curvyStyle = style);
    } on Object catch (_) {
      // Brak nakładki nie psuje planowania - przełącznik po prostu
      // zostaje ukryty.
    }
  }

  /// Geokoder instancji. `null`, gdy instancja nie deklaruje `geocoding`
  /// albo nie podaje endpointu — wtedy pasek wyszukiwania mówi o tym wprost.
  Geocoder? _geocoder(InstanceConfig instance) {
    if (!instance.can('geocoding')) return null;
    final endpoint = instance.endpointUri('geocode');
    if (endpoint == null) return null;
    return PhotonGeocoder(endpoint: endpoint, transport: _transport);
  }

  /// Indeks miejscowości do pętli „przez miejscowości”.
  ///
  /// Ten sam endpoint, co geokoder, tylko inne pytanie (`/geocode/near`).
  /// Wystawia go lokalny `geocode_server.py`; goły Photon nie ma takiego
  /// zapytania i odpowie 404 — [HttpPlaceSource] zwraca wtedy pustą listę,
  /// a arkusz pętli pokazuje ten tryb jako niedostępny.
  PlaceSource? _places(InstanceConfig instance) {
    if (!instance.can('geocoding')) return null;
    final endpoint = instance.endpointUri('geocode');
    if (endpoint == null) return null;
    return HttpPlaceSource(endpoint: endpoint, transport: _transport);
  }

  /// Routing widziany przez planer: instancja, telefon albo jedno i drugie.
  ///
  /// Planer dostaje zwykły [RoutingProvider] i nie wie, że silniki są dwa —
  /// to jest cała nagroda za abstrakcję z ARCHITECTURE.md. Kompozyt czyta
  /// pokrycie **grafem** (nie mapą), więc region z samymi kaflami nie
  /// obiecuje tras bez zasięgu.
  RoutingProvider _routing(InstanceConfig config) => CompositeRoutingProvider(
        remote: config.routing(_transport),
        offline: _offlineRouting,
        offlineRegions: () =>
            _regions?.coverageFor(RegionKind.graph) ?? const [],
        mode: widget.settings.routingMode,
      );

  /// Przestawia korytarze na właściwe źródło: baza pobrana z regionem, a
  /// w jej braku instancja. Wołane przy zmianie instancji i przy zmianie
  /// aktywnego regionu — bez tego drugiego użytkownik dociągnąłby bazę
  /// i dalej pytał instancję aż do restartu aplikacji.
  ///
  /// Generator pętli działa też bez korytarzy, tylko snapuje punkty do
  /// surowego okręgu, i mówi o tym wprost po policzeniu.
  void _refreshCorridors(InstanceConfig? instance) {
    _corridorSource.swap(pickCorridorSource(
      instance: instance,
      localPath: localCorridorsPath(_regions, widget.settings.offlineRegionId),
      transport: _transport,
    ));
  }

  /// Kategorie POI z instancji (`/poi/categories`).
  ///
  /// Używane przez warstwę mapy i opcjonalne planowanie zdaniem. Awaria
  /// jest cicha — aplikacja ma wtedy domyślny zestaw kategorii.
  Future<List<String>> _loadPoiCategories(InstanceConfig config) async {
    if (!config.can('poi')) return const [];
    final endpoint = config.endpointUri('poi');
    if (endpoint == null) return const [];
    try {
      // Sondą, nie zwykłym transportem: to zapytanie stoi przed pierwszym
      // ekranem, więc jego timeout jest czasem oczekiwania na aplikację.
      final reply = await _probeTransport.get(
        endpoint.replace(path: '${endpoint.path}/categories'),
      );
      if (!reply.ok) return const [];
      final decoded = jsonDecode(reply.body);
      if (decoded is! Map) return const [];
      final categories = decoded['categories'];
      if (categories is! Map) return const [];
      return [for (final key in categories.keys) '$key'];
    } on Object catch (_) {
      return const [];
    }
  }

  MotoPalette get _palette =>
      MotoPalette.byName(widget.settings.paletteName);

  ScreenOrientation get _orientation =>
      ScreenOrientation.byName(widget.settings.orientationName);

  ThemeMode get _themeMode => switch (widget.settings.themeModeName) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  /// Zakłada nową grupę i od razu do niej wchodzi.
  ///
  /// Temat jest **losowy i nieodgadywalny**, bo to jedyna kontrola dostępu,
  /// jaką ta funkcja ma. Ważność ośmiu godzin to jeden dzień jazdy —
  /// zaproszenie sprzed tygodnia w cudzym komunikatorze nie ma prawa nikogo
  /// wpuścić na dzisiejszy wyjazd.
  Future<void> _createGroup(InstanceConfig instance) async {
    final broker = instance.groupBrokerUri();
    if (broker == null) return;
    await _joinGroup(GroupInvite(
      broker: broker,
      topicId: _randomTopicId(),
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 8)),
      name: instance.name,
    ));
  }

  static String _randomTopicId() {
    const alfabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    return String.fromCharCodes([
      for (var i = 0; i < 16; i++)
        alfabet.codeUnitAt(random.nextInt(alfabet.length)),
    ]);
  }

  Future<void> _joinGroup(GroupInvite invite) async {
    // Wygasłe zaproszenie kończy się zdaniem, a nie milczeniem: inaczej
    // dotknięcie linku sprzed tygodnia wygląda jak zepsuta aplikacja.
    if (invite.expiredAt(DateTime.now().toUtc())) {
      _showSnack(_phrases.messages.inviteExpired);
      return;
    }
    await _leaveGroup();

    final riderId = widget.settings.riderId;
    final transport = MqttGroupTransport(
      willTopic: invite.topicFor(riderId),
    );
    final controller = GroupController(
      transport: transport,
      positions: const LocationManagerPositionSource(),
      invite: invite,
      riderId: riderId,
      label: widget.settings.riderLabel,
      speaker: TtsSpeaker(language: _phrases.speechLocale),
      phrases: _phrases,
      spoken: widget.settings.groupSpoken,
      departures: transport.departures,
      status: transport.status,
      // Grupa bez pozycji w tle znaczy „kolega chowa telefon i znika" -
      // patrz LocationService.kt po powód, dla którego to osobny włącznik.
      onBackground: (on) =>
          const PlatformBackgroundLocation().setActive(on),
    );
    if (!mounted) {
      await transport.close();
      controller.dispose();
      return;
    }
    setState(() {
      _groupTransport = transport;
      _group = controller;
      _invite = invite;
    });
    await controller.join();
    if (!mounted) return;
    setState(() {});
    _openGroup();
  }

  Future<void> _leaveGroup() async {
    final controller = _group;
    final transport = _groupTransport;
    if (controller == null && transport == null) return;
    await controller?.leave();
    await transport?.close();
    controller?.dispose();
    if (!mounted) return;
    setState(() {
      _group = null;
      _groupTransport = null;
      _invite = null;
    });
  }

  /// Ekran grupy. Bez grupy zakłada nową — „Jazda w grupie" w menu ma
  /// prowadzić do czegoś także wtedy, gdy nikt nas jeszcze nie zaprosił.
  Future<void> _openGroup() async {
    final instance = _instance;
    if (instance == null) return;
    final controller = _group;
    final invite = _invite;
    if (controller == null || invite == null) {
      await _createGroup(instance);
      return;
    }
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    await navigator.push(MaterialPageRoute<void>(
      builder: (_) => StatefulBuilder(
        builder: (context, setPageState) => GroupPage(
          controller: controller,
          invite: invite,
          privacyModel: instance.privacyModel,
          label: widget.settings.riderLabel,
          onLabel: (label) async {
            await widget.settings.setRiderLabel(label);
            if (mounted) setState(() {});
          },
          onScan: () => unawaited(_scanInvite()),
          onLeave: () async {
            await _leaveGroup();
            navigator.pop();
          },
        ),
      ),
    ));
    if (!mounted) return;
    // Wyciszenie alertów jest ustawieniem trwałym, a przełącznik siedzi
    // na tamtym ekranie - zapisujemy przy wyjściu, nie przy każdym kliknięciu.
    await widget.settings.setGroupSpoken(controller.spoken);
  }

  /// Skanowanie cudzego zaproszenia. Wynik wraca ekranem, a nie linkiem
  /// z systemu — nie ma po co przechodzić przez intent, skoro zaproszenie
  /// jest już w ręku.
  Future<void> _scanInvite() async {
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    final invite = await navigator.push(MaterialPageRoute<GroupInvite>(
      builder: (_) => const GroupScannerPage(),
    ));
    if (invite == null || !mounted) return;
    // Skaner otwiera się **z** ekranu grupy, więc po jego zamknięciu ten ekran
    // jest z powrotem na wierzchu - i trzyma kontroler oraz zaproszenie
    // sprzed skanowania. Zdejmujemy go, zanim `_joinGroup` postawi nowy;
    // inaczej zostaje ekran pokazujący grupę, z której właśnie wyszliśmy.
    if (navigator.canPop()) navigator.pop();
    // Wejście do cudzej grupy znaczy wyjście z własnej - `_joinGroup` robi to
    // sam, razem z pożegnaniem.
    await _joinGroup(invite);
  }

  void _showSnack(String message) {
    final messenger = _navigator.currentState?.overlay?.context;
    if (messenger == null) return;
    ScaffoldMessenger.of(messenger).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// Ekran wyglądu. Nie przeładowuje planera: motyw wchodzi przez
  /// [MaterialApp], więc wystarczy przebudowanie tego stanu.
  Future<void> _openAppearance() async {
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    await navigator.push(MaterialPageRoute<void>(
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) => AppearancePage(
          palette: _palette,
          themeMode: _themeMode,
          languageCode: widget.settings.languageCode,
          onLanguage: (code) async {
            await widget.settings.setLanguageCode(code);
            _applyPhrases();
            setSheetState(() {});
            if (mounted) setState(() {});
          },
          onPalette: (p) async {
            await widget.settings.setPaletteName(p.name);
            setSheetState(() {});
            if (mounted) setState(() {});
          },
          onThemeMode: (m) async {
            await widget.settings.setThemeModeName(m.name);
            setSheetState(() {});
            if (mounted) setState(() {});
          },
          orientation: _orientation,
          onOrientation: (o) async {
            await widget.settings.setOrientationName(o.name);
            await o.apply();
            setSheetState(() {});
          },
        ),
      ),
    ));
  }

  /// Ustawienia warstwy AI, tak jak je widzi ekran.
  AiSettings get _ai => AiSettings(
        enabled: widget.settings.aiEnabled,
        baseUrl: widget.settings.aiBaseUrl,
        model: widget.settings.aiModel,
        apiKey: widget.settings.aiKey,
      );

  /// Endpoint warstwy AI: własny adres użytkownika, a w jego braku proxy
  /// instancji. `null`, gdy nie ma ani jednego, ani drugiego.
  Uri? _aiEndpoint(InstanceConfig config) =>
      widget.settings.aiBaseUrl ??
      (config.can('ai') ? config.endpointUri('ai') : null);

  /// Powód, dla którego planowanie zdaniem jest niedostępne mimo połączenia
  /// z instancją — dziś głównie rozjazd wersji API.
  ApiCompatibility? _aiBlockReason(InstanceConfig config) =>
      switch (InstanceCompatibility(config).status) {
        ApiCompatibility.compatible => null,
        final other => other,
      };

  PoiSource? _poiSource(InstanceConfig config) {
    if (!config.can('poi')) return null;
    final endpoint = config.endpointUri('poi');
    if (endpoint == null) return null;
    return HttpPoiSource(endpoint: endpoint, transport: _transport);
  }

  PoiLayerController? _poiLayerFor(InstanceConfig config) {
    final source = _poiSource(config);
    if (source == null) return null;
    return PoiLayerController(
      source: source,
      enabledCategories: widget.settings.poiMapCategories,
    );
  }

  /// Planer „zdaniem”. `null`, gdy warstwa AI jest wyłączona, nie ma
  /// endpointu albo instancja nie ma bazy POI — bez współrzędnych z OSM
  /// nie ma z czego układać trasy, a model ich nie dostarczy.
  TripPlanner? _tripPlanner(InstanceConfig config, List<RouteProfile> profiles) {
    if (!InstanceCompatibility(config).isCompatible) return null;
    if (!widget.settings.aiEnabled) return null;
    final endpoint = _aiEndpoint(config);
    if (endpoint == null) return null;
    final poiEndpoint = config.can('poi') ? config.endpointUri('poi') : null;
    if (poiEndpoint == null) return null;
    final model = widget.settings.aiModel;
    return TripPlanner(
      ai: OpenAiCompatibleProvider(
        baseUrl: endpoint,
        transport: _transport,
        model: model.isEmpty ? 'gpt-4o-mini' : model,
        apiKey: widget.settings.aiKey,
        knownProfiles: [for (final p in profiles) p.id],
        knownCategories: _poiCategories,
        // Język z chwili zbudowania planera. Zmiana języka w ustawieniach
        // wchodzi do opisów od następnego przeładowania instancji.
        language: _phrases.modelLanguage,
      ),
      poi: _poiSource(config)!,
      routing: _routing(config),
      profiles: profiles,
      geocoder: _geocoder(config),
    );
  }

  /// Ekran routingu bez zasięgu.
  ///
  /// Zmiana trybu przeładowuje planer, bo tryb wchodzi do kompozytu przy
  /// jego budowie — inaczej wybór działałby dopiero po restarcie aplikacji.
  Future<void> _openOfflineRouting() async {
    final navigator = _navigator.currentState;
    final instance = _instance;
    if (navigator == null || instance == null) return;

    final before = widget.settings.routingMode;
    await navigator.push(MaterialPageRoute<void>(
      builder: (_) => OfflineRoutingPage(
        mode: widget.settings.routingMode,
        hasEngine: _hasNativeEngine,
        regionsWithGraph: [
          for (final r in _regions?.coverageFor(RegionKind.graph) ?? const [])
            r.name,
        ],
        hasCorridors: _corridorSource.isLocal,
        hasElevation: _localFile(RegionKind.elevation) != null,
        onModeChanged: (mode) async {
          await widget.settings.setRoutingMode(mode);
          if (mounted) setState(() {});
        },
      ),
    ));
    if (!mounted) return;
    if (widget.settings.routingMode != before) _rebuildPlanner(instance);
  }

  /// Przebudowuje planer z zachowaniem ułożonych punktów trasy.
  ///
  /// Potrzebne, gdy zmienia się coś, co planer dostaje **raz**, przy
  /// powstaniu — jak wybór silnika. Punkty przenosimy ręcznie, bo ich
  /// utrata przy zmianie ustawienia byłaby karą za zajrzenie do ustawień.
  void _rebuildPlanner(InstanceConfig instance) {
    final previous = _planner;
    if (previous == null) return;
    final waypoints = previous.waypoints.toList();
    setState(() {
      _planner = PlannerModel(
        routing: _routing(instance),
        profiles: previous.profiles,
        profileId: previous.profile.id,
        corridors: _corridorSource,
        tripPlanner: _tripPlanner(instance, previous.profiles),
        aiBlockReason: _aiBlockReason(instance),
        tuning: ProfileTuning(
          curviness: widget.settings.curviness,
          detourTolerance: widget.settings.detourTolerance,
        ),
      )..phrases = _phrases;
      for (final w in waypoints) {
        _planner!.addWaypoint(w.position, name: w.name);
      }
    });
    previous.dispose();
  }

  /// Ekran ustawień warstwy AI. Zmiana przeładowuje planer, bo od niej
  /// zależy, czy „Zdaniem” w ogóle jest w UI.
  Future<void> _openAi(InstanceConfig instance) async {
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    await navigator.push(MaterialPageRoute<void>(
      builder: (_) => AiPage(
        settings: _ai,
        instanceEndpoint:
            instance.can('ai') ? instance.endpointUri('ai') : null,
        instanceName: instance.name,
        onChanged: (next) async {
          await widget.settings.setAiEnabled(next.enabled);
          await widget.settings.setAiBaseUrl(next.baseUrl);
          await widget.settings.setAiModel(next.model);
          await widget.settings.setAiKey(next.apiKey);
        },
      ),
    ));
    if (!mounted) return;
    await _useInstance(instance);
  }

  /// Ostrzeżenia lecą po kaflach i po profilach — nic od nich nie zależy
  /// poza nimi samymi, więc opóźnienie tutaj nie blokuje planowania.
  Future<void> _loadHazards(InstanceConfig config) async {
    final hazards = await _hazards.load(config);
    if (!mounted || hazards.isEmpty) return;
    setState(() => _hazardList = hazards);
  }

  /// Ekran regionów offline. Zmiana wybranego regionu przeładowuje kafle —
  /// inaczej użytkownik zobaczyłby stare źródło aż do restartu aplikacji.
  Future<void> _openRegions(InstanceConfig instance) async {
    final store = _regions;
    if (store == null) return;
    final navigator = _navigator.currentState;
    if (navigator == null) return;
    final before = widget.settings.offlineRegionId;
    await navigator.push(MaterialPageRoute<void>(
      builder: (_) => RegionsPage(
        store: store,
        available: _regionCatalog,
        activeRegionId: widget.settings.offlineRegionId,
        onUseOffline: (id) async {
          await widget.settings.setOfflineRegionId(id);
          if (mounted) setState(() {});
        },
      ),
    ));
    if (!mounted) return;
    setState(() {});
    if (widget.settings.offlineRegionId != before) {
      setState(() {
        _mapStyle = null;
        _curvyStyle = null;
      });
      unawaited(_loadTiles(instance));
      unawaited(_loadCurvyTiles(instance));
    }
    _elevationSource =
        await _loadElevation(_localFile(RegionKind.elevation));
    // Poza samym przelaczeniem regionu doszlo tez pobieranie: uzytkownik
    // mogl dociagnac baze korytarzy do regionu, ktory juz byl aktywny.
    _refreshCorridors(instance);
    final hadEngine = _offlineRouting != null;
    await _refreshOfflineEngine();
    if (!mounted) return;
    // Planer dostaje kompozyt raz, przy budowie, wiec pojawienie sie (albo
    // zniknieciu) silnika musi go przebudowac - inaczej pobrany wlasnie plik
    // routingu zaczalby dzialac dopiero po restarcie aplikacji.
    if ((_offlineRouting != null) != hadEngine) _rebuildPlanner(instance);
  }

  /// Ustawia silnik na telefonie pod aktualnie wybrany region.
  ///
  /// Idempotentne, bo wołane z kilku miejsc: ten sam plik kafli i żywy
  /// aktor znaczą, że nie ma czego robić. Awaria jest **cicha** — ekran
  /// „Routing bez zasięgu” i tak pokazuje stan, a wyskakujący komunikat
  /// przy starcie aplikacji mówiłby o czymś, o co nikt w tej chwili
  /// nie prosił.
  Future<void> _refreshOfflineEngine() async {
    final path = _hasNativeEngine ? _localFile(RegionKind.graph) : null;
    if (path == null) {
      _stopOfflineEngine();
      if (mounted) setState(() {});
      return;
    }
    final elevationPath = _localFile(RegionKind.elevation);
    if (path == _actorGraphPath &&
        elevationPath == _actorElevationPath &&
        (_actor?.ready ?? false)) {
      return;
    }

    _stopOfflineEngine();
    try {
      final config = await const ValhallaConfig().forTiles(path);
      final actor = await ValhallaFfiActor.start(configJson: config);
      final profiles = await const ProfileAssets().loadOffline();
      final elevation = await _loadElevation(elevationPath);
      _elevationSource = elevation;
      if (!mounted) {
        actor.dispose();
        return;
      }
      setState(() {
        _actor = actor;
        _actorGraphPath = path;
        _actorElevationPath = elevationPath;
        _offlineRouting = ValhallaRoutingProvider(
          actor: actor,
          offlineProfiles: profiles,
          // Ksztaltowanie krętością bierze **zmienne** źródło korytarzy:
          // dociągnięta baza ma działać bez restartu silnika.
          shaper: CorridorRouteShaper(source: _corridorSource),
          // Bez rastra trasa liczy się tak samo, tylko bez przewyższeń -
          // ekran „Routing bez zasięgu" mówi o tym wprost.
          elevation: elevation,
        );
      });
    } on Object catch (_) {
      _stopOfflineEngine();
      if (mounted) setState(() {});
    }
  }

  /// Raster wysokości z pobranego pliku. `null` zamiast wyjątku: przerwane
  /// pobieranie albo plik z innej wersji formatu mają odebrać przewyższenia,
  /// a nie routing offline.
  ///
  /// Czytany w całość, bo [ElevationSource.at] jest synchroniczne —
  /// generator pętli próbkuje setki punktów i nie ma na czym czekać.
  /// Raster województwa waży poniżej megabajta.
  Future<ElevationSource?> _loadElevation(String? path) async {
    if (path == null) return null;
    try {
      return RasterElevationSource.parse(await File(path).readAsBytes());
    } on Object catch (_) {
      return null;
    }
  }

  void _stopOfflineEngine() {
    _actor?.dispose();
    _actor = null;
    _actorGraphPath = null;
    _actorElevationPath = null;
    _offlineRouting = null;
  }

  @override
  Widget build(BuildContext context) {
    final instance = _instance;
    final planner = _planner;
    if (instance != null && planner != null && !_loadingProfiles) {
      _flushPendingLink();
    }
    return MaterialApp(
      navigatorKey: _navigator,
      title: 'Moto Azymut',
      debugShowCheckedModeBanner: false,
      locale: _locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: motoTheme(_palette, Brightness.light),
      darkTheme: motoTheme(_palette, Brightness.dark),
      themeMode: _themeMode,
      home: _loadingProfiles || _restoring
          // Podpis, bo to są sekundy, w których nic się nie rusza, a goły
          // wskaźnik na pustym ekranie wygląda jak zawieszenie aplikacji.
          ? Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: MotoSpace.md),
                    // Builder, bo `context` tego stanu stoi nad MaterialApp
                    // i nie widzi ani motywu, ani tekstów.
                    Builder(
                      builder: (context) => Text(
                        _restoring
                            ? AppLocalizations.of(context).appConnecting
                            : AppLocalizations.of(context).appLoadingProfiles,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : (instance == null || planner == null)
              ? InstancePage(
                  transport: _transport,
                  initialUrl: widget.settings.instanceUrl,
                  note: switch (_restoreError) {
                    final e? => _phrases.messages.restoreFailed(e),
                    null => null,
                  },
                  onConnected: _useInstance,
                  onUseCached: _useCachedInstance,
                )
              : PlannerPage(
                  model: planner,
                  instance: instance,
                  offline: _offline,
                  reconnecting: _reconnecting,
                  onReconnect: _offline ? () => unawaited(_reconnect()) : null,
                  incomingLinks: _links.stream,
                  mapStyle: _mapStyle,
                  curvyStyle: _curvyStyle,
                  curvyMap: widget.settings.curvyMap,
                  onCurvyMap: (on) async {
                    await widget.settings.setCurvyMap(on);
                    if (mounted) setState(() {});
                  },
                  offlineRegions: _regions?.coverage ?? const [],
                  onOpenRegions:
                      _regions == null ? null : () => _openRegions(instance),
                  onOpenOfflineRouting: _openOfflineRouting,
                  onOpenAppearance: _openAppearance,
                  palette: _palette,
                  hazards: _hazardList,
                  hazardAttribution: _hazards.attribution,
                  geocoder: _geocoder(instance),
                  enforcementWarnings: widget.settings.enforcementWarnings,
                  onEnforcementWarnings: (on) async {
                    await widget.settings.setEnforcementWarnings(on);
                    if (mounted) setState(() {});
                  },
                  onOpenSettings: () => setState(() => _instance = null),
                  onOpenAi: () => _openAi(instance),
                  group: _group,
                  onOpenGroup: instance.groupBrokerUri() == null
                      ? null
                      : _openGroup,
                  elevation: _elevationSource,
                  routeLibrary: _routeLibrary,
                  trackStore: _trackStore,
                  explorerLayer: _explorerLayer,
                  explorerMap: widget.settings.explorerMap,
                  onExplorerMap: (on) async {
                    await widget.settings.setExplorerMap(on);
                    if (on) unawaited(_explorerLayer?.reload());
                    if (mounted) setState(() {});
                  },
                  trackRecording: _trackRecording,
                  poiLayer: _poiLayer,
                  poiCategories: _poiCategories,
                  poiMap: widget.settings.poiMap,
                  fuelRangeKm: widget.settings.fuelRangeKm,
                  onFuelRangeKm: (km) async {
                    await widget.settings.setFuelRangeKm(km);
                    if (mounted) setState(() {});
                  },
                  onPoiMap: _poiLayer == null
                      ? null
                      : (on) async {
                          await widget.settings.setPoiMap(on);
                          if (!on) _poiLayer?.clear();
                          if (mounted) setState(() {});
                        },
                  onPoiCategories: (categories) async {
                    await widget.settings.setPoiMapCategories(categories);
                    _poiLayer?.setCategories(categories);
                  },
                ),
    );
  }
}
