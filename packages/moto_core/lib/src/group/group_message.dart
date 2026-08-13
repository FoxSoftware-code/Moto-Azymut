import 'dart:convert';

import '../geo.dart';

/// Pozycja jednego uczestnika grupy.
///
/// Format na drucie jest **zgodny z OwnTracks** i to nie jest ozdoba:
/// dzięki temu każdy klient OwnTracks (wolne, otwarte, na obu sklepach)
/// działa w naszej grupie jako klient zapasowy, a nasza aplikacja widzi
/// jego pozycję. Kolega z padniętą baterią w telefonie z inną aplikacją
/// nie znika wtedy z mapy.
///
/// Kogo dotyczy wiadomość, mówi **temat**, a nie ładunek: OwnTracks wozi
/// w `tid` dwa znaki etykiety, a nie tożsamość. Stąd [decode] wymaga tematu.
class GroupMessage {
  const GroupMessage({
    required this.riderId,
    required this.position,
    required this.at,
    this.label,
    this.speedMps,
    this.headingDeg,
    this.batteryPct,
  });

  /// Nadawca — ostatni segment tematu `grupa/{uuid}/{rider}`.
  final String riderId;

  final LatLng position;

  /// Moment pomiaru, nie moment odebrania. Wiadomość potrafi przyjść
  /// z opóźnieniem po powrocie zasięgu i wtedy jej wiek liczy się od `tst`.
  final DateTime at;

  /// Krótka etykieta z OwnTracks (`tid`), dwa znaki. Nazwę czytelną dla
  /// człowieka bierzemy z tematu — `tid` nie ma na nią miejsca.
  final String? label;

  final double? speedMps;
  final double? headingDeg;
  final int? batteryPct;

  /// Sufit z `server/mosquitto.conf` (`max_packet_size 512`). Broker odetnie
  /// większy pakiet, więc lepiej, żeby test wywalił się na biurku niż
  /// wiadomość zniknęła w trasie.
  static const maxPacketBytes = 512;

  bool get fitsPacket => utf8.encode(encode()).length <= maxPacketBytes;

  /// Ładunek OwnTracks. Współrzędne obcięte do pięciu miejsc (~1 m):
  /// pełna precyzja double'a to kilkanaście znaków na nic, przy limicie
  /// pakietu i pakiecie co kilkanaście sekund w LTE na krawędzi zasięgu.
  String encode() {
    final payload = <String, Object>{
      '_type': 'location',
      'lat': _round(position.lat),
      'lon': _round(position.lon),
      'tst': at.toUtc().millisecondsSinceEpoch ~/ 1000,
    };
    if (label != null && label!.isNotEmpty) payload['tid'] = label!;
    // OwnTracks wozi prędkość w km/h i kurs w stopniach, oba całkowite.
    if (speedMps != null) payload['vel'] = (speedMps! * 3.6).round();
    if (headingDeg != null) payload['cog'] = headingDeg!.round() % 360;
    final battery = batteryPct;
    if (battery != null) payload['batt'] = battery;
    return jsonEncode(payload);
  }

  /// Rozbiera wiadomość z brokera. Zwraca `null` na wszystko, co nie jest
  /// pozycją — **cicho**.
  ///
  /// Temat grupy jest publiczny dla każdego, kto ma link, więc śmieci na nim
  /// są normalnym stanem świata, a nie awarią. Wyjątek z parsera zabiłby
  /// strumień i z grupy zniknęliby wszyscy przez jedną wiadomość.
  static GroupMessage? decode({required String topic, required String payload}) {
    final riderId = riderFromTopic(topic);
    if (riderId == null) return null;

    final Object? parsed;
    try {
      parsed = jsonDecode(payload);
    } on FormatException {
      return null;
    }
    if (parsed is! Map) return null;

    // OwnTracks wysyła na ten sam temat także `_type: transition`, `waypoint`
    // czy `lwt` — to nie są pozycje i nie mają trafić na mapę.
    if (parsed['_type'] != 'location') return null;

    final lat = _num(parsed['lat']);
    final lon = _num(parsed['lon']);
    if (lat == null || lon == null) return null;
    if (lat.abs() > 90 || lon.abs() > 180) return null;

    final tst = _num(parsed['tst']);
    if (tst == null) return null;

    final vel = _num(parsed['vel']);
    final cog = _num(parsed['cog']);
    final batt = _num(parsed['batt']);

    return GroupMessage(
      riderId: riderId,
      position: LatLng(lat, lon),
      at: DateTime.fromMillisecondsSinceEpoch(tst.round() * 1000, isUtc: true),
      label: parsed['tid'] is String ? parsed['tid'] as String : null,
      speedMps: vel == null ? null : vel / 3.6,
      headingDeg: cog,
      batteryPct: batt?.round(),
    );
  }

  /// `grupa/{uuid}/{rider}` → `rider`. `null`, gdy temat jest nie nasz.
  static String? riderFromTopic(String topic) {
    final parts = topic.split('/');
    if (parts.length != 3) return null;
    if (parts[0] != topicRoot) return null;
    if (parts[1].isEmpty || parts[2].isEmpty) return null;
    return parts[2];
  }

  static const topicRoot = 'grupa';

  static double _round(double value) => double.parse(value.toStringAsFixed(5));

  static double? _num(Object? value) => switch (value) {
        final num n when n.isFinite => n.toDouble(),
        _ => null,
      };
}
