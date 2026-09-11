import 'package:flutter/services.dart';
import 'package:moto_core/moto_core.dart';

import '../text/routing_text.dart';

/// Wczytuje profile z assetów.
///
/// Pliki są kopią katalogu `profiles/` z korzenia repo — Flutter nie
/// potrafi pakować assetów spoza katalogu pakietu. Zgodność pilnuje
/// `scripts/sync_profile_assets.sh` i osobny krok w CI, żeby kalibracja
/// nie rozjechała się z tym, co dostaje serwer.
class ProfileAssets {
  const ProfileAssets({this.bundle});

  final AssetBundle? bundle;

  static const ids = ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel'];

  Future<List<RouteProfile>> load({List<String>? only}) async {
    final loader = bundle ?? rootBundle;
    final wanted = only == null || only.isEmpty
        ? ids
        : ids.where(only.contains).toList();
    final profiles = <RouteProfile>[];
    for (final id in wanted.isEmpty ? ids : wanted) {
      final source = await loader.loadString('assets/profiles/$id.json');
      // Etykieta jest tekstem dla użytkownika, więc nadaje ją warstwa
      // językowa aplikacji — rdzeń zna wyłącznie `id`.
      profiles.add(
          RouteProfile.fromJsonString(id, source, label: profileLabel(id)));
    }
    return profiles;
  }

  /// Odpowiedniki profili dla silnika na telefonie.
  ///
  /// Osobna metoda, a nie pole w [RouteProfile], bo to są **inne** liczby:
  /// pokrętła Valhalli tylko przybliżają custom model GraphHoppera i każdy
  /// profil niesie własne zdanie o tym, czym się to różni
  /// ([OfflineProfile.difference]). Walidator w CI pilnuje, żeby komplet
  /// się zgadzał z `profiles/offline/`.
  Future<Map<String, OfflineProfile>> loadOffline() async {
    final loader = bundle ?? rootBundle;
    final profiles = <String, OfflineProfile>{};
    for (final id in ids) {
      final source = await loader.loadString('assets/profiles/offline/$id.json');
      profiles[id] = OfflineProfile.fromJsonString(id, source);
    }
    return profiles;
  }
}
