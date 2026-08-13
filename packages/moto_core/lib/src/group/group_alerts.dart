import '../geo.dart';

import 'group_rider.dart';

/// Co się dzieje z kimś w grupie.
enum GroupAlertKind {
  /// Odpadł: jest dalej niż próg i nadal się oddala.
  dropped,

  /// Stoi dłużej niż próg. Awaria, tankowanie albo gorzej.
  stopped,

  /// Milczy: ostatnia pozycja jest za stara, żeby cokolwiek z niej wynikało.
  silent,
}

/// Zdarzenie warte pokazania kierowcy w kasku.
class GroupAlert {
  const GroupAlert({
    required this.kind,
    required this.riderId,
    this.label,
    this.distanceM,
    this.forS,
  });

  final GroupAlertKind kind;
  final String riderId;
  final String? label;

  /// Odległość do uczestnika w linii prostej — przy [GroupAlertKind.dropped].
  final double? distanceM;

  /// Jak długo trwa stan — przy [GroupAlertKind.stopped] i
  /// [GroupAlertKind.silent].
  final int? forS;

  String get who => label ?? riderId;

  /// Zdanie po polsku. Rdzeń pisze komunikaty tak samo jak nawigacja
  /// (`ManeuverText`): UI ma je pokazać, a nie układać drugi raz po swojemu.
  String get message => switch (kind) {
        GroupAlertKind.dropped =>
          '$who odpadł od grupy — ${_km(distanceM)} za tobą',
        GroupAlertKind.stopped => '$who stoi od ${_min(forS)}',
        GroupAlertKind.silent => '$who nie daje znaku życia od ${_min(forS)}',
      };

  static String _km(double? m) {
    if (m == null) return 'daleko';
    if (m < 1000) return '${(m / 100).round() * 100} m';
    return '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  static String _min(int? s) {
    if (s == null) return 'dłuższej chwili';
    final minutes = s ~/ 60;
    if (minutes < 1) return 'chwili';
    // Polska odmiana: 1 minuty, 2-4 minut... kolokwialnie "od 2 minut".
    return minutes == 1 ? 'minuty' : '$minutes minut';
  }
}

/// Zamienia stan grupy w alerty — z potwierdzeniami, nie z pojedynczego
/// odczytu.
///
/// Ta sama zasada, co zjazd z trasy w [NavigationSession]: pojedynczy skok
/// GPS-u albo jedna zgubiona wiadomość w tunelu nie ma prawa ogłosić, że
/// ktoś odpadł. Alert wchodzi po [confirmations] kolejnych potwierdzeniach
/// i **gaśnie z histerezą** — przy progu bez zapasu zwyczajny zjazd z górki
/// dawałby alert co kilkanaście sekund.
class GroupAlertDetector {
  GroupAlertDetector({
    this.dropDistanceM = 3000,
    this.clearFactor = 0.8,
    this.confirmations = 3,
    this.stoppedForS = 180,
    this.stoppedSpeedMps = 1.0,
    this.stoppedRadiusM = 50,
    this.silentAfterS = 180,
  });

  /// Od ilu metrów uznajemy, że ktoś odpadł od kolumny.
  final double dropDistanceM;

  /// Alert gaśnie dopiero po zejściu poniżej `dropDistanceM * clearFactor`.
  final double clearFactor;

  final int confirmations;

  final int stoppedForS;
  final double stoppedSpeedMps;

  /// Ile metrów wolno się przesunąć, żeby to nadal był postój. GPS na
  /// postoju potrafi spacerować po kilkadziesiąt metrów.
  final double stoppedRadiusM;

  final int silentAfterS;

  final Map<String, int> _dropStreak = {};
  final Set<String> _dropped = {};
  final Map<String, ({DateTime since, LatLng where})> _standing = {};

  /// Alerty dla bieżącego stanu grupy. Wołane przy każdej aktualizacji —
  /// klasa sama pilnuje, żeby nie powtarzać tego samego zdania w kółko.
  List<GroupAlert> update(List<GroupRider> riders, DateTime now) {
    final alerts = <GroupAlert>[];
    final seen = <String>{};

    for (final rider in riders) {
      seen.add(rider.riderId);

      // Milczenie sprawdzamy pierwsze: o kimś, kogo pozycja jest sprzed
      // pięciu minut, nie wiemy ani że odpadł, ani że stoi.
      if (rider.ageS >= silentAfterS) {
        _dropStreak.remove(rider.riderId);
        _standing.remove(rider.riderId);
        alerts.add(GroupAlert(
          kind: GroupAlertKind.silent,
          riderId: rider.riderId,
          label: rider.label,
          forS: rider.ageS,
        ));
        continue;
      }

      final dropped = _updateDrop(rider);
      if (dropped) {
        alerts.add(GroupAlert(
          kind: GroupAlertKind.dropped,
          riderId: rider.riderId,
          label: rider.label,
          distanceM: rider.distanceM,
        ));
      }

      final standing = _updateStanding(rider, now);
      if (standing != null) {
        alerts.add(GroupAlert(
          kind: GroupAlertKind.stopped,
          riderId: rider.riderId,
          label: rider.label,
          forS: standing,
        ));
      }
    }

    // Kto wyszedł z grupy, ten nie zostawia po sobie licznika.
    _dropStreak.removeWhere((id, _) => !seen.contains(id));
    _dropped.removeWhere((id) => !seen.contains(id));
    _standing.removeWhere((id, _) => !seen.contains(id));

    return alerts;
  }

  bool _updateDrop(GroupRider rider) {
    final id = rider.riderId;
    if (rider.distanceM >= dropDistanceM) {
      final streak = (_dropStreak[id] ?? 0) + 1;
      _dropStreak[id] = streak;
      if (streak >= confirmations) return _dropped.add(id);
      return false;
    }

    _dropStreak[id] = 0;
    if (rider.distanceM <= dropDistanceM * clearFactor) _dropped.remove(id);
    return false;
  }

  /// Zwraca długość postoju w sekundach, ale **tylko raz** — w chwili
  /// przekroczenia progu. Kolega tankujący kwadrans nie ma alarmować
  /// co dziesięć sekund.
  int? _updateStanding(GroupRider rider, DateTime now) {
    final id = rider.riderId;
    final moving = (rider.speedMps ?? 0) > stoppedSpeedMps;
    final previous = _standing[id];

    if (moving ||
        (previous != null &&
            haversine(previous.where, rider.position) > stoppedRadiusM)) {
      _standing[id] = (since: rider.at, where: rider.position);
      return null;
    }

    if (previous == null) {
      _standing[id] = (since: rider.at, where: rider.position);
      return null;
    }

    final forS = now.difference(previous.since).inSeconds;
    if (forS < stoppedForS) return null;

    // Przesuwamy początek postoju o pełny próg, więc kolejny alert o tym
    // samym postoju padnie dopiero po następnych trzech minutach.
    _standing[id] = (
      since: previous.since.add(Duration(seconds: stoppedForS)),
      where: previous.where,
    );
    return forS;
  }
}
