import 'dart:async';
import 'dart:math';

import 'package:moto_core/moto_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ustawienia użytkownika. Świadomie płaskie i lokalne — nie ma konta,
/// nie ma synchronizacji, nie ma czego wykradać.
class SettingsStore {
  SettingsStore(this._prefs);

  static Future<SettingsStore> open() async =>
      SettingsStore(await SharedPreferences.getInstance());

  final SharedPreferences _prefs;

  static const _kInstanceUrl = 'instance_url';
  static const _kInstanceJson = 'instance_json';
  static const _kProfileId = 'profile_id';
  static const _kCurviness = 'tuning_curviness';
  static const _kDetour = 'tuning_detour';
  static const _kHazards = 'hazard_warnings';
  static const _kCurvyMap = 'curvy_map';
  static const _kOfflineRegion = 'offline_region';
  static const _kRoutingMode = 'routing_mode';
  static const _kAiEnabled = 'ai_enabled';
  static const _kAiBaseUrl = 'ai_base_url';
  static const _kAiModel = 'ai_model';
  static const _kAiKey = 'ai_key';
  static const _kPalette = 'palette';
  static const _kThemeMode = 'theme_mode';
  static const _kLanguage = 'language';
  static const _kOrientation = 'orientation';
  static const _kRiderId = 'rider_id';
  static const _kRiderLabel = 'rider_label';
  static const _kGroupMuted = 'group_muted';
  static const _kPoiMap = 'poi_map';
  static const _kPoiCategories = 'poi_map_categories';
  static const _kFuelRangeKm = 'fuel_range_km';
  static const _kExplorerMap = 'explorer_map';

  /// Brak wartości domyślnej jest celowy: aplikacja nie ma „naszego”
  /// serwera wpisanego w kod. Przy pierwszym uruchomieniu użytkownik
  /// podaje adres własnej albo publicznej instancji.
  Uri? get instanceUrl {
    final raw = _prefs.getString(_kInstanceUrl);
    if (raw == null || raw.isEmpty) return null;
    return Uri.tryParse(raw);
  }

  /// Kasuje też zapamiętany opis: [instanceSnapshot] opisuje **ten** adres,
  /// a nie „jakiś serwer". Po przesiadce na inną instancję stary opis
  /// obiecywałby zdolności, których nowa może nie mieć.
  Future<void> setInstanceUrl(Uri? url) async {
    if (url == null) {
      await _prefs.remove(_kInstanceUrl);
      await _prefs.remove(_kInstanceJson);
    } else {
      await _prefs.setString(_kInstanceUrl, url.toString());
    }
  }

  /// Ostatnia udana odpowiedź `instance.json` z zapamiętanego adresu.
  ///
  /// To nie jest cache dla oszczędzenia zapytania — sondę i tak wysyłamy przy
  /// każdym starcie. To jedyny sposób, żeby aplikacja wstała bez zasięgu:
  /// planer powstaje z opisu zdolności, a bez niego pobrane kafle i graf na
  /// telefonie są nie do użycia. Ostatni znany opis jest tu lepszy niż żaden.
  String? get instanceSnapshot {
    final raw = _prefs.getString(_kInstanceJson);
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  /// Zapisuje adres i opis razem — para musi być spójna, bo opis czytamy
  /// wyłącznie w kontekście adresu, spod którego przyszedł.
  Future<void> rememberInstance(Uri url, String? snapshot) async {
    await _prefs.setString(_kInstanceUrl, url.toString());
    if (snapshot == null || snapshot.isEmpty) {
      await _prefs.remove(_kInstanceJson);
    } else {
      await _prefs.setString(_kInstanceJson, snapshot);
    }
  }

  String get profileId => _prefs.getString(_kProfileId) ?? 'curvy';
  Future<void> setProfileId(String id) => _prefs.setString(_kProfileId, id);

  double get curviness => _prefs.getDouble(_kCurviness) ?? 0.5;
  Future<void> setCurviness(double v) => _prefs.setDouble(_kCurviness, v);

  double get detourTolerance => _prefs.getDouble(_kDetour) ?? 0.5;
  Future<void> setDetourTolerance(double v) => _prefs.setDouble(_kDetour, v);

  /// Ostrzeżenia o kontroli prędkości. Domyślnie włączone, ale świadomie
  /// wyłączalne: w części krajów (np. Niemcy, §23 ust. 1c StVO) kierowcy
  /// nie wolno z nich korzystać w czasie jazdy. Pozostałe ostrzeżenia —
  /// przejazdy kolejowe, ostre zakręty — zostają niezależnie od tego.
  bool get enforcementWarnings => _prefs.getBool(_kHazards) ?? true;
  Future<void> setEnforcementWarnings(bool v) => _prefs.setBool(_kHazards, v);

  /// Nakładka „mapa krętości”. Domyślnie wyłączona: to warstwa do
  /// oglądania okolicy przed planowaniem, a nad policzoną trasą tylko
  /// zaciemnia obraz. Wybór zostaje między uruchomieniami — kto jej
  /// używa, ten używa jej stale.
  bool get curvyMap => _prefs.getBool(_kCurvyMap) ?? false;
  Future<void> setCurvyMap(bool v) => _prefs.setBool(_kCurvyMap, v);

  /// Region, z którego mapa czyta kafle. `null` = prosto z instancji.
  /// Wybór jest jawny, bo mapa czyta jeden plik PMTiles — aplikacja nie
  /// zgaduje, który z pobranych regionów jest teraz właściwy.
  String? get offlineRegionId => _prefs.getString(_kOfflineRegion);

  Future<void> setOfflineRegionId(String? id) async {
    if (id == null) {
      await _prefs.remove(_kOfflineRegion);
    } else {
      await _prefs.setString(_kOfflineRegion, id);
    }
  }

  /// Czym liczyć trasy: instancją, telefonem, czy jednym i drugim.
  ///
  /// Domyślnie [RoutingMode.auto] — instancja daje pełną jakość profili
  /// (zna krętość dróg), więc jest pierwszym wyborem, a telefon wchodzi
  /// dopiero po zjechaniu z zasięgu. Kto jedzie z wyłączonym transferem,
  /// ustawia `preferOffline` raz i ma spokój.
  RoutingMode get routingMode {
    final raw = _prefs.getString(_kRoutingMode);
    // Nieznana wartość (starsze albo nowsze ustawienia) wraca do domyślnej,
    // zamiast wywracać start aplikacji.
    return RoutingMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => RoutingMode.auto,
    );
  }

  Future<void> setRoutingMode(RoutingMode mode) =>
      _prefs.setString(_kRoutingMode, mode.name);

  /// Warstwa AI. **Domyślnie wyłączona** — to jedyna część aplikacji,
  /// która wysyła zdanie użytkownika do usługi trzeciej strony, i musi
  /// być świadomym wyborem, a nie ustawieniem fabrycznym.
  bool get aiEnabled => _prefs.getBool(_kAiEnabled) ?? false;
  Future<void> setAiEnabled(bool v) => _prefs.setBool(_kAiEnabled, v);

  /// Adres endpointu zgodnego z OpenAI. `null` = weź to, co daje
  /// instancja (`endpoints.ai`), o ile w ogóle coś daje.
  Uri? get aiBaseUrl {
    final raw = _prefs.getString(_kAiBaseUrl);
    if (raw == null || raw.isEmpty) return null;
    return Uri.tryParse(raw);
  }

  Future<void> setAiBaseUrl(Uri? url) async {
    if (url == null) {
      await _prefs.remove(_kAiBaseUrl);
    } else {
      await _prefs.setString(_kAiBaseUrl, url.toString());
    }
  }

  String get aiModel => _prefs.getString(_kAiModel) ?? '';
  Future<void> setAiModel(String v) => _prefs.setString(_kAiModel, v);

  /// Paleta kolorów. Wybór jest w ustawieniach, a nie w kodzie, bo
  /// rozstrzyga się go patrząc na mapę w słońcu — na próbce w edytorze
  /// każda paleta wygląda dobrze.
  String get paletteName => _prefs.getString(_kPalette) ?? 'ziemia';
  Future<void> setPaletteName(String name) =>
      _prefs.setString(_kPalette, name);

  /// Jasny czy ciemny. Domyślnie za systemem — motocyklista, który ustawił
  /// telefon na ciemny, chce ciemnego także tutaj. Wymuszenie jest dla
  /// tych, którzy trzymają telefon w uchwycie w pełnym słońcu i chcą
  /// jasnego ekranu niezależnie od pory.
  String get themeModeName => _prefs.getString(_kThemeMode) ?? 'system';
  Future<void> setThemeModeName(String name) =>
      _prefs.setString(_kThemeMode, name);

  /// Orientacja ekranu: `auto`, `landscape` albo `portrait`. Domyślnie
  /// za czujnikiem; poziom na stałe jest dla nawigacji motocyklowych
  /// i uchwytów, w których telefon stoi bokiem.
  String get orientationName => _prefs.getString(_kOrientation) ?? 'auto';
  Future<void> setOrientationName(String name) =>
      _prefs.setString(_kOrientation, name);

  /// Język interfejsu i mowy: kod języka (`pl`, `en`) albo `null` — za
  /// systemem. Wymuszenie jest dla tych, którzy mają telefon po angielsku,
  /// a jeżdżą po polsku (i odwrotnie: dla gościa z zagranicy na
  /// pożyczonym telefonie).
  String? get languageCode => _prefs.getString(_kLanguage);
  Future<void> setLanguageCode(String? code) => code == null
      ? _prefs.remove(_kLanguage)
      : _prefs.setString(_kLanguage, code);

  /// Mój identyfikator w temacie grupy — środkowy człon `grupa/{uuid}/{ja}`.
  ///
  /// Losowany raz i trzymany na stałe, bo to po nim koledzy poznają, że
  /// telefon po restarcie w tunelu to nadal ta sama osoba, a nie nowy
  /// uczestnik obok starego. **Nie jest kontem**: nie wychodzi poza tematy
  /// grup, do których sam wejdę, i nikt go nigdzie nie rejestruje.
  ///
  /// Zapis jest asynchroniczny, ale wartość wraca od razu — pierwsze
  /// dołączenie do grupy nie ma czekać na dysk.
  String get riderId {
    final saved = _prefs.getString(_kRiderId);
    if (saved != null && saved.isNotEmpty) return saved;
    final fresh = _randomRiderId();
    unawaited(_prefs.setString(_kRiderId, fresh));
    return fresh;
  }

  /// Etykieta widoczna przy znaczniku. Dwa znaki, bo tyle wozi pole `tid`
  /// OwnTracks — a klienci zapasowi mają widzieć to samo, co my.
  String get riderLabel {
    final saved = _prefs.getString(_kRiderLabel);
    if (saved != null && saved.isNotEmpty) return saved;
    return riderId.substring(0, 2).toUpperCase();
  }

  Future<void> setRiderLabel(String label) {
    final trimmed = label.trim();
    return _prefs.setString(
      _kRiderLabel,
      trimmed.substring(0, trimmed.length.clamp(0, 2)),
    );
  }

  /// Czy alerty grupy mają być czytane głosem. Domyślnie tak — sens tej
  /// funkcji jest w tym, żeby prowadzący dowiedział się o odpadnięciu
  /// kolegi bez patrzenia na ekran.
  bool get groupSpoken => _prefs.getBool(_kGroupMuted) != true;
  Future<void> setGroupSpoken(bool v) => _prefs.setBool(_kGroupMuted, !v);

  /// Osiem znaków z generatora kryptograficznego. Temat grupy jest jedyną
  /// kontrolą dostępu, więc identyfikator uczestnika też nie ma prawa być
  /// zgadywalny — inaczej ktoś ze znajomością tematu mógłby podszyć się pod
  /// konkretną osobę w kolumnie, zamiast tylko dopisać się jako obcy.
  static String _randomRiderId() {
    const alfabet = 'abcdefghijkmnopqrstuvwxyz23456789';
    final random = Random.secure();
    return GroupInvite.sanitizeRiderId(
      String.fromCharCodes([
        for (var i = 0; i < 8; i++)
          alfabet.codeUnitAt(random.nextInt(alfabet.length)),
      ]),
    );
  }

  /// Klucz API. Leży w zwykłych ustawieniach, bo to klucz do **cudzej**
  /// usługi wpisany świadomie przez użytkownika, a nie sekret aplikacji —
  /// instancja z własnym proxy w ogóle go nie potrzebuje.
  String get aiKey => _prefs.getString(_kAiKey) ?? '';
  Future<void> setAiKey(String v) => _prefs.setString(_kAiKey, v);

  /// Warstwa POI na mapie planera. Domyślnie wyłączona — to podpowiedź
  /// przy planowaniu, nie stały szum na ekranie.
  bool get poiMap => _prefs.getBool(_kPoiMap) ?? false;
  Future<void> setPoiMap(bool v) => _prefs.setBool(_kPoiMap, v);

  /// Włączone kategorie warstwy POI. Puste = domyślny zestaw w aplikacji.
  Set<String> get poiMapCategories {
    final raw = _prefs.getString(_kPoiCategories);
    if (raw == null || raw.isEmpty) {
      return const {'paliwo', 'widok', 'kawa', 'jedzenie'};
    }
    return raw.split(',').where((s) => s.isNotEmpty).toSet();
  }

  Future<void> setPoiMapCategories(Set<String> categories) =>
      _prefs.setString(_kPoiCategories, categories.join(','));

  /// Zasięg baku w km. Zero = wyłączone ostrzeżenie.
  double get fuelRangeKm => _prefs.getDouble(_kFuelRangeKm) ?? 0;
  Future<void> setFuelRangeKm(double v) => _prefs.setDouble(_kFuelRangeKm, v);

  /// Mapa Odkrywcy — ślady i mgła na nieodwiedzonych polach.
  bool get explorerMap => _prefs.getBool(_kExplorerMap) ?? false;
  Future<void> setExplorerMap(bool v) => _prefs.setBool(_kExplorerMap, v);
}
