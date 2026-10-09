import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

import 'map_tile_cache.dart';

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
    required this.darkTheme,
    required this.providers,
    this.coverage,
  });

  /// Wariant dzienny.
  final vtr.Theme theme;

  /// Wariant nocny. Kafle są te same — różni się wyłącznie paleta, więc
  /// przełączenie jasności nie pobiera niczego z sieci ani z dysku.
  /// Dla nakładek bez własnego ciemnego stylu jest tym samym obiektem
  /// co [theme].
  final vtr.Theme darkTheme;

  final TileProviders providers;

  /// Zasieg danych, wprost z naglowka PMTiles.
  ///
  /// Mapa ma sie otwierac tam, gdzie sa dane. Bez tego planer startowal nad
  /// sztywno wpisanym Krakowem niezaleznie od regionu instancji, a pierwsze
  /// punkty ladowaly poza pokryciem i routing odmawial.
  final LatLngBounds? coverage;

  static const styleAsset = 'assets/style/moto-basic.json';

  /// Ciemny wariant mapy podstawowej. Osobny plik, a nie przyciemnianie
  /// kafli filtrem: filtr gasi razem z tłem także drogi i etykiety, czyli
  /// dokładnie to, po co się na mapę patrzy.
  static const darkStyleAsset = 'assets/style/moto-basic-dark.json';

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
  static Future<MapStyle> load(String source, {AssetBundle? bundle}) => _load(
        source,
        bundle: bundle,
        asset: styleAsset,
        darkAsset: darkStyleAsset,
        sourceName: sourceName,
      );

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
    String? darkAsset,
  }) async {
    final theme = await loadTheme(bundle: bundle, asset: asset);
    // Nakładka bez własnego ciemnego stylu jedzie na dziennym: jaskrawe
    // pasma krętości czyta się na obu tłach, a brak pliku nie może
    // oznaczać braku nakładki po zmierzchu.
    final darkTheme = darkAsset == null
        ? theme
        : await loadTheme(bundle: bundle, asset: darkAsset);
    final provider = await PmTilesVectorTileProvider.fromSource(source);
    final archive = provider.archive;
    return MapStyle(
      theme: theme,
      darkTheme: darkTheme,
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
    CurvyBand('krete-mocno', CurvyLevel.high, 0xFFD4145A),
    CurvyBand('krete-srednio', CurvyLevel.medium, 0xFFF26B0F),
    CurvyBand('krete-lekko', CurvyLevel.low, 0xFFF2B705),
  ];

  /// Tło mapy w obu wariantach — kolor warstwy `tlo` ze stylu.
  ///
  /// Powtórzone tutaj, bo podgląd palety w ustawieniach rysuje trasę na
  /// tle mapy, zanim jakikolwiek kafel się wczyta. Zgodność ze stylem
  /// pilnuje test — podgląd kłamiący o tle jest gorszy niż jego brak.
  static const backgroundLight = Color(0xFFF2EFE9);
  static const backgroundDark = Color(0xFF171A1F);

  static Color background(Brightness brightness) =>
      brightness == Brightness.dark ? backgroundDark : backgroundLight;

  /// Warstwa kafli w wariancie odpowiadającym [brightness].
  ///
  /// Klucz z identyfikatora stylu jest tu istotny: bez niego zmiana
  /// jasności podmienia theme w żywej warstwie, a ta trzyma już
  /// zrasteryzowane kafle w starych kolorach.
  VectorTileLayer layer(Brightness brightness) {
    final theme = themeFor(brightness);
    return VectorTileLayer(
        key: ValueKey(theme.id),
        theme: theme,
        tileProviders: providers,
        // Kafle są budowane do z14, a jeździmy z14-17. Bez tego
        // powiększenie ponad z14 pokazuje pustkę zamiast rozciągniętej mapy.
        maximumZoom: 18,
        tileOffset: TileOffset.DEFAULT,
        cacheFolder: MapTileCache.folder,
      );
  }

  /// Theme dla danej jasności. Osobno, bo ekran jazdy bierze jasność
  /// z pory doby (`SolarClock`), a planer z motywu aplikacji.
  vtr.Theme themeFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkTheme : theme;
}

/// Pasmo legendy „mapy krętości”.
class CurvyBand {
  const CurvyBand(this.layerId, this.level, this.color);

  /// Identyfikator warstwy w [MapStyle.curvyStyleAsset].
  final String layerId;

  /// Stopień krętości — podpis w legendzie składa UI, w języku użytkownika.
  final CurvyLevel level;

  /// ARGB, ten sam co `line-color` warstwy o [layerId].
  final int color;
}

/// Stopień krętości pasma legendy.
enum CurvyLevel { high, medium, low }
