import 'package:flutter/services.dart';
import 'package:moto_core/moto_core.dart';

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
      profiles.add(RouteProfile.fromJsonString(id, source));
    }
    return profiles;
  }
}
