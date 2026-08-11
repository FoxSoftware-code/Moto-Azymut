import 'dart:typed_data';

/// Źródło kafli. `PmtilesRemote` (faza 1) czyta plik na serwerze przez
/// HTTP Range, `PmtilesLocal` (faza 2) ten sam plik z pamięci telefonu.
abstract class TileProvider {
  Future<Uint8List?> tile(int z, int x, int y);

  /// Tekst atrybucji do wyświetlenia na mapie. ODbL wymaga go zawsze.
  String get attribution => '(c) OpenStreetMap contributors';
}
