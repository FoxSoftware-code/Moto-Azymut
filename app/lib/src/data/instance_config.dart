import 'dart:convert';

import 'package:moto_core/moto_core.dart';

/// Jak instancja deklaruje przechowywanie danych jazdy w grupie.
///
/// Wartość pochodzi z `privacy.model` w `instance.json`. Brak pola albo
/// nieznana wartość → [operatorEphemeral] (bezpieczniejszy copy dla URL
/// wpisanego ręcznie albo serwera kolegi).
enum PrivacyModel {
  /// Niemodyfikowany stos referencyjny z repozytorium.
  referenceEphemeral,

  /// Publiczna lub cudza instancja — aplikacja cytuje deklarację operatora.
  operatorEphemeral,
}

/// Opis instancji, z którą gadamy. Pochodzi z `GET /instance.json`.
///
/// Aplikacja nie zakłada niczego o serwerze: ani że ma mapę krętości,
/// ani że umie pętle, ani że ma dane wysokościowe. Wszystkiego się pyta.
class InstanceConfig {
  const InstanceConfig({
    required this.baseUrl,
    this.name = 'Instancja',
    this.region,
    this.dataBuilt,
    this.attribution = '(c) OpenStreetMap contributors, ODbL',
    this.apiVersion,
    this.privacyModel = PrivacyModel.operatorEphemeral,
    this.capabilities = const {},
    this.endpoints = const {},
    this.profileIds = const ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel'],
    this.raw,
  });

  factory InstanceConfig.fromJson(Uri baseUrl, String body) {
    final json = jsonDecode(body);
    if (json is! Map<String, Object?>) {
      throw const FormatException('instance.json nie jest obiektem');
    }
    return InstanceConfig(
      baseUrl: baseUrl,
      raw: body,
      name: json['name'] as String? ?? 'Instancja',
      region: json['region'] as String?,
      dataBuilt: json['data_built'] as String?,
      apiVersion: _parseApiVersion(json['api_version']),
      privacyModel: _parsePrivacyModel(json['privacy']),
      attribution: json['attribution'] as String? ??
          '(c) OpenStreetMap contributors, ODbL',
      capabilities: _boolMap(json['capabilities']),
      endpoints: _stringMap(json['endpoints']),
      profileIds: (json['profiles'] as List?)?.cast<String>() ??
          const ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel'],
    );
  }

  static int? _parseApiVersion(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return null;
  }

  static PrivacyModel _parsePrivacyModel(Object? raw) {
    if (raw is! Map) return PrivacyModel.operatorEphemeral;
    final model = raw['model'];
    if (model == 'reference_ephemeral') return PrivacyModel.referenceEphemeral;
    return PrivacyModel.operatorEphemeral;
  }

  static Map<String, bool> _boolMap(Object? raw) => {
        if (raw is Map)
          for (final e in raw.entries) '${e.key}': e.value == true,
      };

  static Map<String, String> _stringMap(Object? raw) => {
        if (raw is Map)
          for (final e in raw.entries)
            if (e.value != null) '${e.key}': '${e.value}',
      };

  final Uri baseUrl;
  final String name;
  final String? region;

  /// Data przebudowy danych. Pokazywana wprost — użytkownik ma wiedzieć,
  /// czy jedzie po mapie sprzed roku.
  final String? dataBuilt;

  /// Wersja API deklarowana przez instancję. `null` traktujemy jak starszą
  /// od aplikacji — handshake bez tego pola nie gwarantuje kompatybilności.
  final int? apiVersion;

  /// Deklaracja prywatności z `instance.json` — decyduje o copy jazdy w grupie.
  final PrivacyModel privacyModel;

  final String attribution;
  final Map<String, bool> capabilities;
  final Map<String, String> endpoints;
  final List<String> profileIds;

  /// Ciało odpowiedzi, z której ten opis powstał. `null` dla konfiguracji
  /// złożonej w kodzie (testy, wartości domyślne).
  ///
  /// Trzymamy surowy tekst, a nie własny serializator: aplikacja ma odtworzyć
  /// **to, co powiedział serwer**, łącznie z polami, których jeszcze nie zna.
  /// Dzięki temu zapamiętany opis wraca przez to samo [InstanceConfig.fromJson],
  /// co odpowiedź z sieci — jedna ścieżka parsowania, jeden zestaw błędów.
  final String? raw;

  bool can(String capability) => capabilities[capability] ?? false;

  /// Czy instancja ma dane wysokościowe. Klient musi to wiedzieć **przed**
  /// pierwszym routingiem: od tego zależy, ile wartości na punkt ma
  /// zakodowana polilinia, a rozjazd nie daje błędu, tylko przesuwa trasę.
  bool get hasElevation => capabilities['elevation'] ?? true;

  Uri? endpointUri(String key) {
    final raw = endpoints[key];
    if (raw == null) return null;
    // Adres bezwzgledny rozpoznajemy po schemacie, a nie po prefiksie
    // „http"/„ws": instancja moze podac `mqtt://`, a doklejenie tego jako
    // sciezki dawalo `ws://host:8080/mqtt://broker:1883` - adres skladniowo
    // poprawny, wiec kontrola protokolu przepuszczala go dalej.
    final parsed = Uri.tryParse(raw);
    if (parsed != null && parsed.hasScheme) return parsed;
    return baseUrl.replace(path: _join(baseUrl.path, raw));
  }

  static String _join(String base, String suffix) {
    final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final s = suffix.startsWith('/') ? suffix : '/$suffix';
    return '$b$s';
  }

  /// Adres brokera grupy po WebSockecie. `null`, gdy instancja nie prowadzi
  /// jazdy w grupie albo nie podaje endpointu.
  ///
  /// Samo [endpointUri] tu nie wystarcza. `endpoints.mqtt_ws` jest ścieżką
  /// względną (`/mqtt`), bo grupa ma iść przez ten sam **jeden** adres
  /// instancji, co routing i kafle — port brokera wpisany na sztywno
  /// w `instance.json` jest błędny u każdego poza autorem instancji. Ścieżka
  /// względna wraca stąd jako `http(s)://…`, a `GroupInvite.parse` odrzuca
  /// wszystko poza `ws`/`wss`: cudzy link nie ma prawa wskazać aplikacji
  /// dowolnego protokołu do wysyłania pozycji.
  ///
  /// Schemat bierze się więc z adresu instancji: `https → wss`, `http → ws`.
  /// Ten drugi przypadek nie jest niedoróbką — instancja domowa stoi pod
  /// `http://192.168.x.x:8080` (stąd `usesCleartextTraffic` w manifeście)
  /// i tam `ws://` jest normalnym stanem świata.
  Uri? groupBrokerUri() {
    if (!can('group_ride')) return null;
    final raw = endpointUri('mqtt_ws');
    if (raw == null) return null;
    // Jawny port przeżywa podmianę schematu (`replace` go zachowuje), a to
    // on decyduje o dojściu do instancji spoza portu 80/443.
    return switch (raw.scheme) {
      'ws' || 'wss' => raw,
      'https' => raw.replace(scheme: 'wss'),
      'http' => raw.replace(scheme: 'ws'),
      _ => null,
    };
  }

  RemoteGraphHopper routing(HttpTransport transport) => RemoteGraphHopper(
        baseUrl: baseUrl,
        transport: transport,
        elevation: hasElevation,
      );
}
