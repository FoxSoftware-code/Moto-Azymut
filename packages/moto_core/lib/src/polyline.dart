import 'dart:math' as math;

import 'geo.dart';

/// Kodowanie polilinii Google/GraphHopper.
///
/// GraphHopper zwraca geometrię w tym formacie domyślnie (`points_encoded`).
/// Wyłączanie go i proszenie o GeoJSON potrafi potroić wielkość odpowiedzi —
/// przy trasie 400 km po bocznych drogach to realna różnica w transferze,
/// a użytkownik bywa w zasięgu EDGE.
class Polyline {
  const Polyline._();

  /// Dekoduje ciąg do listy punktów.
  ///
  /// [is3d] gdy w odpowiedzi jest wysokość (GraphHopper dokłada ją, kiedy
  /// graf ma dane elevation).
  ///
  /// [precision] to liczba miejsc po przecinku, którą zakodowano wartości.
  /// GraphHopper używa 5 (domyślnie, jak Google), **Valhalla 6**. Odczytanie
  /// polilinii Valhalli piątką daje współrzędne dziesięciokrotnie za duże —
  /// czyli trasę gdzieś na oceanie, a nie oczywisty błąd formatu.
  static List<LatLng> decode(
    String encoded, {
    bool is3d = false,
    int precision = 5,
  }) {
    final scale = math.pow(10, precision).toDouble();
    final points = <LatLng>[];
    var index = 0, lat = 0, lon = 0, ele = 0;

    int readValue() {
      var shift = 0;
      var result = 0;
      int b;
      do {
        if (index >= encoded.length) {
          throw FormatException('urwany ciąg polilinii na pozycji $index');
        }
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      return (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
    }

    while (index < encoded.length) {
      lat += readValue();
      lon += readValue();
      if (is3d) ele += readValue();
      points.add(LatLng(lat / scale, lon / scale));
    }
    // `ele` czytamy, żeby przesunąć kursor; wysokość trafi do profilu
    // przewyższeń dopiero w fazie 2.
    assert(ele == ele);
    return points;
  }

  static String encode(List<LatLng> points) {
    final sb = StringBuffer();
    var prevLat = 0, prevLon = 0;

    void writeValue(int v) {
      var value = v < 0 ? ~(v << 1) : (v << 1);
      while (value >= 0x20) {
        sb.writeCharCode((0x20 | (value & 0x1f)) + 63);
        value >>= 5;
      }
      sb.writeCharCode(value + 63);
    }

    for (final p in points) {
      final lat = (p.lat * 1e5).round();
      final lon = (p.lon * 1e5).round();
      writeValue(lat - prevLat);
      writeValue(lon - prevLon);
      prevLat = lat;
      prevLon = lon;
    }
    return sb.toString();
  }
}
