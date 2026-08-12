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

  /// Brak wartości domyślnej jest celowy: aplikacja nie ma „naszego”
  /// serwera wpisanego w kod. Przy pierwszym uruchomieniu użytkownik
  /// podaje adres własnej albo publicznej instancji.
  Uri? get instanceUrl {
    final raw = _prefs.getString(_kInstanceUrl);
    if (raw == null || raw.isEmpty) return null;
    return Uri.tryParse(raw);
  }

  Future<void> setInstanceUrl(Uri? url) async {
    if (url == null) {
      await _prefs.remove(_kInstanceUrl);
    } else {
      await _prefs.setString(_kInstanceUrl, url.toString());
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

  /// Klucz API. Leży w zwykłych ustawieniach, bo to klucz do **cudzej**
  /// usługi wpisany świadomie przez użytkownika, a nie sekret aplikacji —
  /// instancja z własnym proxy w ogóle go nie potrzebuje.
  String get aiKey => _prefs.getString(_kAiKey) ?? '';
  Future<void> setAiKey(String v) => _prefs.setString(_kAiKey, v);
}
