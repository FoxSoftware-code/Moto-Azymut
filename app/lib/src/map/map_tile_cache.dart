import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Trwały katalog cache rasteryzowanych kafli mapy.
///
/// `vector_map_tiles` domyślnie trzyma PNG w katalogu tymczasowym systemu.
/// Po restarcie aplikacji lub aktualizacji OS wpisy potrafią być uszkodzone
/// (`Invalid image data` w logach) — wtedy pakiet je kasuje, ale użytkownik
/// widzi fałszywy błąd. Stała ścieżka w Application Support jest przewidywalna
/// i łatwiejsza do wyczyszczenia przy awarii.
class MapTileCache {
  static Directory? _dir;

  static Future<void> init() async {
    if (_dir != null) return;
    final base = await getApplicationSupportDirectory();
    _dir = await Directory('${base.path}/map-raster-cache').create(
      recursive: true,
    );
  }

  static Future<Directory> folder() async {
    final dir = _dir;
    if (dir == null) {
      await init();
      return _dir!;
    }
    return dir;
  }
}
