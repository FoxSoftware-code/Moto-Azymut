import 'dart:convert';

import 'package:moto_core/moto_core.dart';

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
    this.capabilities = const {},
    this.endpoints = const {},
    this.profileIds = const ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel'],
  });

  factory InstanceConfig.fromJson(Uri baseUrl, String body) {
    final json = jsonDecode(body);
    if (json is! Map<String, Object?>) {
      throw const FormatException('instance.json nie jest obiektem');
    }
    return InstanceConfig(
      baseUrl: baseUrl,
      name: json['name'] as String? ?? 'Instancja',
      region: json['region'] as String?,
      dataBuilt: json['data_built'] as String?,
      attribution: json['attribution'] as String? ??
          '(c) OpenStreetMap contributors, ODbL',
      capabilities: _boolMap(json['capabilities']),
      endpoints: _stringMap(json['endpoints']),
      profileIds: (json['profiles'] as List?)?.cast<String>() ??
          const ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel'],
    );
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
  final String attribution;
  final Map<String, bool> capabilities;
  final Map<String, String> endpoints;
  final List<String> profileIds;

  bool can(String capability) => capabilities[capability] ?? false;

  /// Czy instancja ma dane wysokościowe. Klient musi to wiedzieć **przed**
  /// pierwszym routingiem: od tego zależy, ile wartości na punkt ma
  /// zakodowana polilinia, a rozjazd nie daje błędu, tylko przesuwa trasę.
  bool get hasElevation => capabilities['elevation'] ?? true;

  Uri? endpointUri(String key) {
    final raw = endpoints[key];
    if (raw == null) return null;
    if (raw.startsWith('http') || raw.startsWith('ws')) return Uri.parse(raw);
    return baseUrl.replace(path: _join(baseUrl.path, raw));
  }

  static String _join(String base, String suffix) {
    final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final s = suffix.startsWith('/') ? suffix : '/$suffix';
    return '$b$s';
  }

  RemoteGraphHopper routing(HttpTransport transport) => RemoteGraphHopper(
        baseUrl: baseUrl,
        transport: transport,
        elevation: hasElevation,
      );
}
