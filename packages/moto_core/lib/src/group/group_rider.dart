import '../geo.dart';

/// Uczestnik grupy tak, jak go widzi ekran: ostatnia pozycja plus to, co
/// z niej wynika po upływie czasu.
class GroupRider {
  const GroupRider({
    required this.riderId,
    required this.position,
    required this.at,
    required this.ageS,
    required this.distanceM,
    this.label,
    this.speedMps,
    this.headingDeg,
    this.batteryPct,
    this.progressM,
    this.stale = false,
  });

  final String riderId;
  final String? label;
  final LatLng position;

  /// Moment **pomiaru** u nadawcy, nie odbioru u nas.
  final DateTime at;

  /// Wiek ostatniej pozycji. To on decyduje, czy znacznik na mapie jest
  /// informacją, czy wspomnieniem.
  final int ageS;

  /// Odległość do mnie w linii prostej. Świadomie nie „po trasie”: kolega
  /// może jechać zupełnie inaczej, a wtedy dystans po mojej trasie byłby
  /// liczbą o niczym.
  final double distanceM;

  /// Postęp wzdłuż **mojej** trasy — tylko gdy trasa jest wczytana. Służy
  /// wyłącznie ustawieniu kolumny w kolejności, nie pokazywaniu dystansu.
  final double? progressM;

  final double? speedMps;
  final double? headingDeg;
  final int? batteryPct;

  /// Pozycja jest za stara, żeby coś znaczyła. Znacznik zostaje na mapie,
  /// ale wyszarzony — zniknięcie kolegi z ekranu w zasięgu 1 kreski byłoby
  /// gorszą informacją niż „ostatnio widziany tutaj”.
  final bool stale;

  String get name => label ?? riderId;
}
