import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart';
import 'package:path_provider/path_provider.dart';

import 'src/data/corridor_sources.dart';
import 'src/data/hazards_client.dart';
import 'src/data/http_transport_impl.dart';
import 'src/data/incoming_links.dart';
import 'src/data/instance_config.dart';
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
import 'src/navigation/position_source.dart';
import 'src/navigation/tts_speaker.dart';
import 'src/planner/planner_model.dart';
import 'src/planner/planner_page.dart';
import 'src/routing/valhalla_ffi_actor.dart';
import 'src/settings/ai_page.dart';
import 'src/settings/appearance_page.dart';
import 'src/settings/instance_page.dart';
import 'src/settings/offline_routing_page.dart';
import 'src/settings/regions_page.dart';
import 'src/ui/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await SettingsStore.open();
  runApp(MotoRouterApp(settings: settings));
}

class MotoRouterApp extends StatefulWidget {
  const MotoRouterApp({
    super.key,
    required this.settings,
    this.incomingLinks = const PlatformIncomingLinks(),
  });

  final SettingsStore settings;

  /// Trasy przychodzące linkiem (`motorouter://plan#…`). Wstrzykiwane,
  /// żeby testy nie potrzebowały Androida.
  final IncomingLinks incomingLinks;

  @override
  State<MotoRouterApp> createState() => _MotoRouterAppState();
}

class _MotoRouterAppState extends State<MotoRouterApp> {
  final HttpClientTransport _transport = HttpClientTransport();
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
  bool _loadingProfiles = false;

  /// Czy trwa odtwarzanie zapamiętanej instancji przy starcie. Osobno od
  /// [_loadingProfiles], bo to jest stan **przed** pierwszym ekranem, a nie
  /// przełączanie instancji w działającej aplikacji.
  late bool _restoring = widget.settings.instanceUrl != null;

  /// Powód, dla którego mimo zapamiętanego adresu stoimy na ekranie
  /// instancji. `null`, gdy nikt nie próbował albo się udało.
  String? _restoreError;

  /// Warstwa ostrzeżeń. Pusta, dopóki się nie wczyta albo gdy instancja
  /// jej nie ma — planowanie działa tak samo, po prostu bez fotoradarów.
  List<Hazard> _hazardList = const [];

  /// Kategorie POI, które ta instancja faktycznie ma. Model wybiera z nich,
  /// zamiast wymyślać własne — wtedy filtr w bazie nie zwraca pustki.
  List<String> _poiCategories = const [];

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
    unawaited(_openRegionStore());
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

  @override
  void dispose() {
    _linkSub?.cancel();
    unawaited(_links.close());
    _transport.close();
    _planner?.dispose();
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
      if (instance != null) unawaited(_loadTiles(instance));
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
  /// Zdolności i tak trzeba pobrać od nowa: instancja mogła w międzyczasie
  /// dostać nowe dane albo stracić którąś warstwę. Odtwarzamy więc adres,
  /// a nie zapamiętaną odpowiedź.
  Future<void> _restoreInstance() async {
    final saved = widget.settings.instanceUrl;
    if (saved == null) return;
    try {
      final reply = await _transport
          .get(saved.replace(path: '${saved.path}/instance.json'));
      if (!reply.ok) throw StateError('HTTP ${reply.statusCode}');
      final config = InstanceConfig.fromJson(saved, reply.body);
      if (!mounted) return;
      setState(() => _restoring = false);
      await _useInstance(config);
    } on Object catch (e) {
      // Instancja bywa wyłączona albo poza zasięgiem. Wtedy ekran instancji
      // — ale z powodem, a nie w milczeniu, bo w milczeniu wygląda to
      // dokładnie jak pierwsze uruchomienie.
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _restoreError = 'Nie udało się połączyć z zapamiętaną instancją: $e';
      });
    }
  }

  Future<void> _useInstance(InstanceConfig config) async {
    setState(() => _loadingProfiles = true);
    final profiles = await const ProfileAssets().load(only: config.profileIds);
    await widget.settings.setInstanceUrl(config.baseUrl);
    // Kategorie POI muszą być **przed** zbudowaniem planera: model dostaje
    // je w prompcie, a planer trzyma go od chwili powstania.
    final categories = await _loadPoiCategories(config);
    if (!mounted) return;
    // Przed zbudowaniem planera: model dostaje zrodlo raz i trzyma je do konca.
    _refreshCorridors(config);
    setState(() {
      _instance = config;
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
        tuning: ProfileTuning(
          curviness: widget.settings.curviness,
          detourTolerance: widget.settings.detourTolerance,
        ),
      );
      _loadingProfiles = false;
      _hazardList = const [];
    });
    _hazards.clear();
    unawaited(_loadTiles(config));
    unawaited(_loadCurvyTiles(config));
    unawaited(_loadHazards(config));
    unawaited(_loadRegionCatalog(config));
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
  Future<void> _loadTiles(InstanceConfig config) async {
    // Pobrany region wygrywa z instancją: po to został pobrany. Ten sam
    // PmTilesVectorTileProvider czyta plik i adres HTTP, więc offline to
    // podmiana źródła, a nie druga implementacja warstwy.
    final local = _localFile(RegionKind.tiles);
    final tiles = local ?? config.endpointUri('tiles')?.toString();
    if (tiles == null || (local == null && !config.can('tiles'))) return;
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
  Future<void> _loadCurvyTiles(InstanceConfig config) async {
    final local = _localFile(RegionKind.curvy);
    final tiles = local ?? config.endpointUri('curvy')?.toString();
    if (tiles == null || (local == null && !config.can('curvy_map'))) return;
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
  /// Pytamy tylko wtedy, gdy warstwa AI jest włączona: to jedno zapytanie
  /// więcej przy każdym starcie, a bez AI nikt z tej listy nie korzysta.
  /// Awaria jest cicha — bez podpowiedzi model poda swoje kategorie,
  /// a baza i tak odsieje te, których nie zna.
  Future<List<String>> _loadPoiCategories(InstanceConfig config) async {
    if (!widget.settings.aiEnabled || !config.can('poi')) return const [];
    final endpoint = config.endpointUri('poi');
    if (endpoint == null) return const [];
    try {
      final reply = await _transport.get(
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
      _showSnack('To zaproszenie już wygasło — poproś o nowe.');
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
      speaker: TtsSpeaker(),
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

  /// Planer „zdaniem”. `null`, gdy warstwa AI jest wyłączona, nie ma
  /// endpointu albo instancja nie ma bazy POI — bez współrzędnych z OSM
  /// nie ma z czego układać trasy, a model ich nie dostarczy.
  TripPlanner? _tripPlanner(InstanceConfig config, List<RouteProfile> profiles) {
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
      ),
      poi: HttpPoiSource(endpoint: poiEndpoint, transport: _transport),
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
        tuning: ProfileTuning(
          curviness: widget.settings.curviness,
          detourTolerance: widget.settings.detourTolerance,
        ),
      );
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
    if (path == _actorGraphPath && (_actor?.ready ?? false)) return;

    _stopOfflineEngine();
    try {
      final config = await const ValhallaConfig().forTiles(path);
      final actor = await ValhallaFfiActor.start(configJson: config);
      final profiles = await const ProfileAssets().loadOffline();
      if (!mounted) {
        actor.dispose();
        return;
      }
      setState(() {
        _actor = actor;
        _actorGraphPath = path;
        _offlineRouting = ValhallaRoutingProvider(
          actor: actor,
          offlineProfiles: profiles,
          // Ksztaltowanie krętością bierze **zmienne** źródło korytarzy:
          // dociągnięta baza ma działać bez restartu silnika.
          shaper: CorridorRouteShaper(source: _corridorSource),
        );
      });
    } on Object catch (_) {
      _stopOfflineEngine();
      if (mounted) setState(() {});
    }
  }

  void _stopOfflineEngine() {
    _actor?.dispose();
    _actor = null;
    _actorGraphPath = null;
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
      title: 'moto-router',
      debugShowCheckedModeBanner: false,
      theme: motoTheme(_palette, Brightness.light),
      darkTheme: motoTheme(_palette, Brightness.dark),
      themeMode: _themeMode,
      home: _loadingProfiles || _restoring
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (instance == null || planner == null)
              ? InstancePage(
                  transport: _transport,
                  initialUrl: widget.settings.instanceUrl,
                  note: _restoreError,
                  onConnected: _useInstance,
                )
              : PlannerPage(
                  model: planner,
                  instance: instance,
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
                ),
    );
  }
}
