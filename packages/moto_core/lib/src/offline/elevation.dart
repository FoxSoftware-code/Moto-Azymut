import 'dart:typed_data';

import '../geo.dart';

/// Źródło wysokości terenu. Abstrakcja, bo testy nie mają prawa
/// potrzebować pliku, a generator pętli — dysku.
abstract class ElevationSource {
  /// Wysokość nad poziomem morza w metrach albo `null`, gdy punkt leży
  /// poza danymi. `null`, a nie zero: zero to poziom morza, czyli
  /// konkretna informacja, której tu nie mamy.
  double? at(LatLng p);
}

/// Raster wysokości z paczki regionu (`scripts/elevation_index.py`).
///
/// Siatka 9 sekund kątowych (~280 m), czyli co trzeci post SRTM3. Wybór
/// jest kompromisem rozmiaru: ~5 MB na Polskę po gzipie wobec ~90 MB tara
/// Valhalli. Przewyższenia z tego rastra są **zgrubniejsze** niż te, które
/// liczy GraphHopper na instancji z pełnego SRTM — i to ma być powiedziane
/// w UI, a nie schowane.
///
/// Nie ma tu żadnego wejścia-wyjścia: klasa dostaje gotowe bajty. Dzięki
/// temu [at] jest synchroniczne, a generator pętli może próbkować setki
/// punktów bez czekania na dysk.
class RasterElevationSource implements ElevationSource {
  RasterElevationSource._({
    required this.minLat,
    required this.minLon,
    required this.maxLat,
    required this.maxLon,
    required this.width,
    required this.height,
    required ByteData samples,
  })  : _samples = samples,
        _stepLat = (maxLat - minLat) / (height - 1),
        _stepLon = (maxLon - minLon) / (width - 1);

  static const _magic = 'MOTOELEV';
  static const _version = 1;
  static const _headerLen = 40;

  /// Ta sama wartość, której SRTM używa na dziury (jeziora, cienie
  /// radarowe) — nie ma powodu wprowadzać drugiej.
  static const _nodata = -32768;

  final double minLat;
  final double minLon;
  final double maxLat;
  final double maxLon;
  final int width;
  final int height;

  final ByteData _samples;
  final double _stepLat;
  final double _stepLon;

  /// Czyta nagłówek i bierze próbki na własność. `null`, gdy plik nie jest
  /// tym, za co się podaje — wtedy aplikacja po prostu nie zna przewyższeń,
  /// zamiast wywalać się w środku planowania.
  ///
  /// Wystawione jako funkcja statyczna, wzorem `PhotonGeocoder.parse`:
  /// testy nie potrzebują pliku.
  static RasterElevationSource? parse(Uint8List bytes) {
    if (bytes.lengthInBytes < _headerLen) return null;
    for (var i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic.codeUnitAt(i)) return null;
    }
    final head = ByteData.sublistView(bytes, 0, _headerLen);
    if (head.getUint8(8) != _version) return null;

    // Nagłówek jest little-endian, próbki big-endian — patrz nagłówek
    // `elevation_index.py`. Rozjazd tych dwóch kolejności daje wysokości
    // rzędu dziesiątek tysięcy metrów, więc kontrola niżej go łapie.
    final minLat = head.getInt32(12, Endian.little) / 1e7;
    final minLon = head.getInt32(16, Endian.little) / 1e7;
    final maxLat = head.getInt32(20, Endian.little) / 1e7;
    final maxLon = head.getInt32(24, Endian.little) / 1e7;
    final width = head.getUint32(28, Endian.little);
    final height = head.getUint32(32, Endian.little);

    if (width < 2 || height < 2) return null;
    if (minLat >= maxLat || minLon >= maxLon) return null;
    if (bytes.lengthInBytes < _headerLen + width * height * 2) return null;

    return RasterElevationSource._(
      minLat: minLat,
      minLon: minLon,
      maxLat: maxLat,
      maxLon: maxLon,
      width: width,
      height: height,
      samples: ByteData.sublistView(bytes, _headerLen),
    );
  }

  /// Czy punkt w ogóle leży w prostokącie rastra. Tanie sprawdzenie przed
  /// pobraniem czterech próbek.
  bool covers(LatLng p) =>
      p.lat >= minLat && p.lat <= maxLat && p.lon >= minLon && p.lon <= maxLon;

  @override
  double? at(LatLng p) {
    if (!covers(p)) return null;

    // Wiersz 0 to północ — tak samo jak w .hgt, z którego to powstaje.
    final row = (maxLat - p.lat) / _stepLat;
    final col = (p.lon - minLon) / _stepLon;

    final r0 = row.floor().clamp(0, height - 1);
    final c0 = col.floor().clamp(0, width - 1);
    final r1 = (r0 + 1).clamp(0, height - 1);
    final c1 = (c0 + 1).clamp(0, width - 1);

    final v00 = _raw(r0, c0);
    final v01 = _raw(r0, c1);
    final v10 = _raw(r1, c0);
    final v11 = _raw(r1, c1);
    // Dziura w którymkolwiek z rogów zeruje cały odczyt. Interpolowanie
    // przez brzeg jeziora dawałoby wysokość zmyśloną z trzech sąsiadów.
    if (v00 == null || v01 == null || v10 == null || v11 == null) return null;

    final fr = row - r0;
    final fc = col - c0;
    final top = v00 + (v01 - v00) * fc;
    final bottom = v10 + (v11 - v10) * fc;
    return top + (bottom - top) * fr;
  }

  double? _raw(int row, int col) {
    final value = _samples.getInt16((row * width + col) * 2, Endian.big);
    return value == _nodata ? null : value.toDouble();
  }
}

/// Suma podjazdów i zjazdów wzdłuż trasy, w metrach.
const _noiseThresholdM = 4.0;

/// Ile próbek musi trafić w dane, żeby wynik w ogóle miał sens.
const _minCoverage = 0.8;

/// Przewyższenia policzone z geometrii trasy. `null`, gdy raster nie
/// pokrywa trasy na tyle, żeby liczba coś znaczyła.
///
/// Próg [_noiseThresholdM] jest tu **konieczny**, nie kosmetyczny: raster
/// 9-sekundowy ma szum pomiarowy rzędu metra, a trasa ma tysiące punktów.
/// Sumowanie każdej różnicy dałoby kilkaset metrów podjazdu na płaskim —
/// GraphHopper rozwiązuje to samo wygładzaniem (`edge_smoothing: ramer`
/// w konfiguracji instancji). Tutaj zamiast wygładzania jest histereza:
/// liczy się dopiero zmiana, która przekroczyła próg względem ostatniego
/// punktu zwrotnego.
({double ascend, double descend})? elevationGain(
  List<LatLng> points,
  ElevationSource source,
) {
  if (points.length < 2) return null;

  var seen = 0;
  double? reference;
  var ascend = 0.0;
  var descend = 0.0;

  for (final p in points) {
    final value = source.at(p);
    if (value == null) continue;
    seen++;
    if (reference == null) {
      reference = value;
      continue;
    }
    final delta = value - reference;
    if (delta >= _noiseThresholdM) {
      ascend += delta;
      reference = value;
    } else if (delta <= -_noiseThresholdM) {
      descend += -delta;
      reference = value;
    }
  }

  if (seen < 2 || seen < points.length * _minCoverage) return null;

  // Ogon poniżej progu przepada świadomie: doliczanie go tu wpuszczałoby
  // z powrotem dokładnie ten szum, który próg odsiewa.
  return (ascend: ascend, descend: descend);
}

/// Próbka profilu wysokości wzdłuż trasy.
class ElevationSample {
  const ElevationSample({required this.distanceM, required this.elevationM});

  final double distanceM;
  final double elevationM;
}

/// Profil wysokości co [stepM] metrów. `null`, gdy raster nie pokrywa trasy.
List<ElevationSample>? elevationSamples(
  List<LatLng> points,
  ElevationSource source, {
  double stepM = 500,
}) {
  if (points.length < 2) return null;

  final out = <ElevationSample>[];
  var along = 0.0;
  var nextSample = 0.0;
  var seen = 0;

  for (var i = 0; i < points.length; i++) {
    if (i > 0) along += haversine(points[i - 1], points[i]);
    final elev = source.at(points[i]);
    if (elev == null) continue;
    seen++;
    while (along >= nextSample) {
      out.add(ElevationSample(distanceM: nextSample, elevationM: elev));
      nextSample += stepM;
    }
  }

  if (seen < points.length * _minCoverage || out.length < 2) return null;
  return out;
}
