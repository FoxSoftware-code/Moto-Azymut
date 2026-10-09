import 'dart:convert';
import 'dart:io';

import 'package:moto_core/moto_core.dart';
import 'package:path_provider/path_provider.dart';

/// Lokalna biblioteka tras. Plik JSON w katalogu aplikacji — bez kont,
/// bez synchronizacji, bez telemetrii.
class RouteLibraryStore {
  RouteLibraryStore(this._file);

  static const maxRoutes = 50;

  final File _file;
  /// Lista **modyfikowalna**: `save` i `delete` zmieniają ją w miejscu.
  /// Stała `const []` wywracała pierwszy zapis na świeżej instalacji.
  List<SavedRoute> _cache = [];
  bool _loaded = false;

  static Future<RouteLibraryStore> open() async {
    final dir = await getApplicationDocumentsDirectory();
    return RouteLibraryStore(File('${dir.path}/route_library.json'));
  }

  Future<List<SavedRoute>> list() async {
    await _ensureLoaded();
    return List.unmodifiable(_cache);
  }

  Future<SavedRoute?> byId(String id) async {
    await _ensureLoaded();
    for (final route in _cache) {
      if (route.id == id) return route;
    }
    return null;
  }

  /// Zapisuje trasę. Duplikat (te same punkty i profil) aktualizuje wpis.
  Future<SavedRoute> save(SavedRoute route) async {
    await _ensureLoaded();
    final fingerprint = _fingerprint(route);
    _cache.removeWhere((r) => _fingerprint(r) == fingerprint);
    _cache.insert(0, route);
    if (_cache.length > maxRoutes) {
      _cache = _cache.sublist(0, maxRoutes);
    }
    await _persist();
    return route;
  }

  Future<void> delete(String id) async {
    await _ensureLoaded();
    _cache.removeWhere((r) => r.id == id);
    await _persist();
  }

  Future<void> setStarred(String id, bool starred) async {
    await _ensureLoaded();
    final index = _cache.indexWhere((r) => r.id == id);
    if (index < 0) return;
    final old = _cache[index];
    _cache[index] = SavedRoute(
      id: old.id,
      name: old.name,
      savedAt: old.savedAt,
      starred: starred,
      waypoints: old.waypoints,
      profileId: old.profileId,
      tuning: old.tuning,
      avoid: old.avoid,
      loopDistanceM: old.loopDistanceM,
      routePoints: old.routePoints,
    );
    await _persist();
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    if (!await _file.exists()) {
      _cache = [];
      return;
    }
    try {
      final raw = await _file.readAsString();
      _cache = List.of(SavedRoute.decodeList(raw));
    } on Object catch (_) {
      _cache = [];
    }
  }

  Future<void> _persist() async {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(SavedRoute.encodeList(_cache));
  }

  String _fingerprint(SavedRoute route) {
    final payload = jsonEncode({
      'profile': route.profileId,
      'avoid': route.avoid,
      'points': [
        for (final w in route.waypoints)
          [w.position.lat, w.position.lon, w.name],
      ],
    });
    return payload;
  }
}

/// Krótki identyfikator wpisu — wystarczy do pliku lokalnego.
String newRouteId() {
  final ms = DateTime.now().millisecondsSinceEpoch;
  return ms.toRadixString(36);
}
