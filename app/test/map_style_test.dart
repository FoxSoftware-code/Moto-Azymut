import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_router/src/map/map_style.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

/// Styl mapy jest zwykłym plikiem JSON, więc łatwo go zepsuć niezauważenie.
/// Test przepuszcza go przez **ten sam parser**, którego używa aplikacja.
void main() {
  final raw = File('assets/style/moto-basic.json').readAsStringSync();
  final json = jsonDecode(raw) as Map<String, dynamic>;

  test('styl parsuje się rendererem używanym w aplikacji', () {
    final theme = vtr.ThemeReader().read(json);
    expect(theme.layers, isNotEmpty);
  });

  test('wszystkie warstwy wskazują na źródło zgodne ze stylem', () {
    final sources = (json['sources'] as Map).keys.toSet();
    expect(sources, contains('openmaptiles'));
    for (final layer in json['layers'] as List) {
      final map = layer as Map<String, dynamic>;
      final source = map['source'];
      if (source != null) {
        expect(sources, contains(source), reason: 'warstwa ${map['id']}');
      }
    }
  });

  test('drogi są narysowane — bez nich mapa jest bezużyteczna', () {
    final theme = vtr.ThemeReader().read(json);
    final ids = theme.layers.map((l) => l.id).toSet();
    for (final expected in ['autostrady', 'drogi-glowne', 'drogi-lokalne', 'drogi-male']) {
      expect(ids, contains(expected));
    }
  });

  test('styl działa w zakresie zoomu, w którym jeździmy', () {
    final theme = vtr.ThemeReader().read(json);
    for (final zoom in [8.0, 12.0, 14.0, 16.0]) {
      expect(theme.atZoom(zoom).layers, isNotEmpty, reason: 'zoom $zoom');
    }
  });

  group('mapa krętości', () {
    final rawCurvy =
        File('assets/style/curvy-overlay.json').readAsStringSync();
    final curvy = jsonDecode(rawCurvy) as Map<String, dynamic>;
    List<Map<String, dynamic>> layers() =>
        (curvy['layers'] as List).cast<Map<String, dynamic>>();

    test('styl parsuje się rendererem używanym w aplikacji', () {
      final theme = vtr.ThemeReader().read(curvy);
      expect(theme.layers, isNotEmpty);
      for (final zoom in [8.0, 12.0, 14.0]) {
        expect(theme.atZoom(zoom).layers, isNotEmpty, reason: 'zoom $zoom');
      }
    });

    test('źródło i warstwa zgadzają się z tym, co produkuje pipeline', () {
      // tippecanoe dostaje -l curvy (scripts/build-data.sh), a klient
      // rejestruje źródło pod tą samą nazwą. Rozjazd = pusta mapa.
      expect((curvy['sources'] as Map).keys, [MapStyle.curvySourceName]);
      for (final layer in layers()) {
        expect(layer['source'], MapStyle.curvySourceName);
        expect(layer['source-layer'], 'curvy');
      }
    });

    test('nakładka nie zamalowuje mapy pod spodem', () {
      // Warstwa 'background' zasłoniłaby drogi, po których się jedzie.
      expect(layers().map((l) => l['type']), everyElement('line'));
    });

    test('legenda mówi prawdę o kolorach warstwy', () {
      for (final band in MapStyle.curvyLegend) {
        final layer = layers().firstWhere((l) => l['id'] == band.layerId);
        final color = (layer['paint'] as Map)['line-color'] as String;
        expect(color.toUpperCase(),
            '#${band.color.toRadixString(16).substring(2).toUpperCase()}',
            reason: band.layerId);
      }
    });

    test('progi pasm pokrywają cały zakres krętości bez dziur', () {
      // Każdy odcinek w kaflach ma curvature <= progu z curvature_index.py,
      // ale styl musi obsłużyć całe (0, 1] — inaczej część korytarzy
      // po prostu nie zostanie narysowana.
      final thresholds = <double>[];
      for (final layer in layers()) {
        for (final clause in (layer['filter'] as List).skip(1)) {
          thresholds.add(((clause as List)[2] as num).toDouble());
        }
      }
      thresholds.sort();
      expect(thresholds, [0.7, 0.7, 0.82, 0.82],
          reason: 'każdy próg musi występować parami: koniec pasma '
              'i początek następnego');
    });
  });
}
