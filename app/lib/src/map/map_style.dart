import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

/// Warstwa kafli.
///
/// Ten sam kod obsługuje online i offline: `PmTilesVectorTileProvider`
/// przyjmuje adres HTTP **albo** ścieżkę w systemie plików. Pobranie
/// regionu na telefon sprowadza się więc do podmiany źródła, a nie do
/// drugiej implementacji [TileProvider].
///
/// Ta sama klasa obsługuje mapę podstawową i „mapę krętości”: różnią się
/// stylem i nazwą źródła, a nie mechanizmem. Nakładka jest osobnym plikiem
/// PMTiles, bo powstaje z osobnego kroku pipeline'u (`curvature_index.py`
/// + tippecanoe) i instancja może jej po prostu nie mieć.
class MapStyle {
  const MapStyle({
    required this.theme,
    required this.providers,
    this.coverage,
  });

  final vtr.Theme theme;
  final TileProviders providers;

  /// Zasieg danych, wprost z naglowka PMTiles.
  ///
  /// Mapa ma sie otwierac tam, gdzie sa dane. Bez tego planer startowal nad
  /// sztywno wpisanym Krakowem niezaleznie od regionu instancji, a pierwsze
  /// punkty ladowaly poza pokryciem i routing odmawial.
  final LatLngBounds? coverage;

  static const styleAsset = 'assets/style/moto-basic.json';

  /// Styl nakładki „mapa krętości”. Świadomie bez warstwy `background` —
  /// pod spodem ma być widać mapę podstawową.
  static const curvyStyleAsset = 'assets/style/curvy-overlay.json';

  /// Nazwa źródła musi zgadzać się z `sources` w stylu i ze schematem,
  /// który produkuje Planetiler (OpenMapTiles).
  static const sourceName = 'openmaptiles';

  /// Nazwa źródła nakładki. Musi zgadzać się z `sources` w stylu krętości
  /// oraz z `-l curvy` w wywołaniu tippecanoe (`scripts/build-data.sh`).
  static const curvySourceName = 'curvy';

  static Future<vtr.Theme> loadTheme({
    AssetBundle? bundle,
    String asset = styleAsset,
  }) async {
    final raw = await (bundle ?? rootBundle).loadString(asset);
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return vtr.ThemeReader().read(json);
  }

  /// [source] to adres `*.pmtiles` z `/instance.json` albo ścieżka do
  /// pobranego pliku.
  static Future<MapStyle> load(String source, {AssetBundle? bundle}) =>
      _load(source, bundle: bundle, asset: styleAsset, sourceName: sourceName);

  /// Nakładka „mapa krętości”: te same kafle wektorowe, inny styl i inne
  /// źródło. [source] to endpoint `curvy` z `/instance.json`.
  static Future<MapStyle> loadCurvy(String source, {AssetBundle? bundle}) =>
      _load(
        source,
        bundle: bundle,
        asset: curvyStyleAsset,
        sourceName: curvySourceName,
      );

  static Future<MapStyle> _load(
    String source, {
    required AssetBundle? bundle,
    required String asset,
    required String sourceName,
  }) async {
    final theme = await loadTheme(bundle: bundle, asset: asset);
    final provider = await PmTilesVectorTileProvider.fromSource(source);
    final archive = provider.archive;
    return MapStyle(
      theme: theme,
      providers: TileProviders({sourceName: provider}),
      coverage: LatLngBounds(archive.minPosition, archive.maxPosition),
    );
  }

  /// Legenda „mapy krętości”: progi i kolory pasm.
  ///
  /// Trzymana obok stylu i **sprawdzana testem**, bo legenda kłamiąca
  /// o kolorach jest gorsza niż jej brak — użytkownik czyta z mapy, jak
  /// bardzo kręta jest droga, zanim tam pojedzie.
  static const curvyLegend = <CurvyBand>[
    CurvyBand('krete-mocno', 'bardzo kręte', 0xFFD4145A),
    CurvyBand('krete-srednio', 'kręte', 0xFFF26B0F),
    CurvyBand('krete-lekko', 'lekko kręte', 0xFFF2B705),
  ];

  VectorTileLayer layer() => VectorTileLayer(
        theme: theme,
        tileProviders: providers,
        // Kafle są budowane do z14, a jeździmy z14-17. Bez tego
        // powiększenie ponad z14 pokazuje pustkę zamiast rozciągniętej mapy.
        maximumZoom: 18,
        tileOffset: TileOffset.DEFAULT,
      );
}

/// Pasmo legendy „mapy krętości”.
class CurvyBand {
  const CurvyBand(this.layerId, this.label, this.color);

  /// Identyfikator warstwy w [MapStyle.curvyStyleAsset].
  final String layerId;
  final String label;

  /// ARGB, ten sam co `line-color` warstwy o [layerId].
  final int color;
}
