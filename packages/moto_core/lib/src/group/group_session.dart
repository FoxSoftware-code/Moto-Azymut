import '../geo.dart';
import 'group_alerts.dart';
import 'group_message.dart';
import 'group_rider.dart';

/// Stan grupy po jednej aktualizacji.
class GroupState {
  const GroupState({
    required this.riders,
    required this.alerts,
    this.last,
    this.distanceToLastM,
  });

  /// Wszyscy poza mną, w kolejności kolumny: najdalej z przodu na początku.
  final List<GroupRider> riders;

  final List<GroupAlert> alerts;

  /// Ostatni w kolumnie. To o niego pyta prowadzący, zanim skręci.
  final GroupRider? last;

  /// Odległość do ostatniego — w linii prostej, jak każdy dystans w grupie.
  final double? distanceToLastM;

  bool get isEmpty => riders.isEmpty;
}

/// Sesja jazdy w grupie.
///
/// Czysta funkcja stanu, tak jak `NavigationSession`: wchodzą własne pozycje
/// i cudze wiadomości, wychodzi [GroupState]. Nie zna MQTT, nie zna GPS-u,
/// nie zna ekranu — całość (kadencja publikacji, wygaszanie, alerty) testuje
/// się bez brokera i bez telefonu.
///
/// Kadencję publikacji ustala **sesja**, nie warstwa transportu, i to jest
/// celowe: pakiet co dziesięć sekund przy 512 bajtach to jedyny stały koszt
/// tej funkcji, a decyzja „ruszam / stoję” wynika z pozycji, którą widzi
/// właśnie ta klasa.
class GroupSession {
  GroupSession({
    required this.riderId,
    this.label,
    this.moveIntervalS = 12,
    this.heartbeatS = 60,
    this.movedM = 30,
    this.stoppedSpeedMps = 1.0,
    this.staleAfterS = 90,
    this.forgetAfterS = 900,
    GroupAlertDetector? detector,
  }) : _detector = detector ?? GroupAlertDetector();

  /// Mój identyfikator w temacie. Wiadomości z nim wracają do mnie z brokera
  /// i muszą wypaść — inaczej widziałbym siebie jako drugiego uczestnika.
  final String riderId;
  final String? label;

  /// Co ile publikować w ruchu i co ile na postoju. Dwie liczby zamiast
  /// jednej: na światłach nikt nie potrzebuje mojej pozycji co dziesięć
  /// sekund, ale całkowita cisza znaczy „zniknął”.
  final int moveIntervalS;
  final int heartbeatS;

  /// Ile metrów od ostatniej publikacji uznajemy już za ruch — prędkość
  /// z GPS-u bywa zerowa mimo jazdy, gdy odbiornik dopiero łapie fix.
  final double movedM;

  final double stoppedSpeedMps;

  /// Po ilu sekundach znacznik jest wyszarzany.
  final int staleAfterS;

  /// Po ilu sekundach uczestnik znika z listy. Kwadrans, bo tyle trwa
  /// przerwa na kawę — a wyrzucenie kogoś po dwóch minutach ciszy znaczyłoby
  /// „zgubiłem go”, gdy on tylko zjechał w dolinę bez zasięgu.
  final int forgetAfterS;

  final GroupAlertDetector _detector;

  final Map<String, GroupMessage> _others = {};

  LatLng? _myPosition;
  LatLng? _lastPublished;
  DateTime? _lastPublishAt;

  List<LatLng>? _route;

  /// Trasa, wzdłuż której ustawiamy kolumnę. `null` znaczy „bez trasy” —
  /// wtedy kolejność bierze się z odległości ode mnie.
  void attachRoute(List<LatLng>? points) =>
      _route = (points != null && points.length >= 2) ? points : null;

  /// Moja pozycja. Zwraca wiadomość **do wysłania** albo `null`, gdy jeszcze
  /// nie czas — decyzja o publikacji jest tu, a nie w transporcie.
  GroupMessage? own(
    LatLng position,
    DateTime at, {
    double? speedMps,
    double? headingDeg,
    int? batteryPct,
  }) {
    _myPosition = position;

    final last = _lastPublishAt;
    final since = last == null ? null : at.difference(last).inSeconds;
    if (since != null && since < 0) return null;

    final moving = (speedMps ?? 0) > stoppedSpeedMps ||
        (_lastPublished != null && haversine(_lastPublished!, position) > movedM);

    final due = since == null || since >= (moving ? moveIntervalS : heartbeatS);
    if (!due) return null;

    _lastPublished = position;
    _lastPublishAt = at;

    return GroupMessage(
      riderId: riderId,
      position: position,
      at: at,
      label: label,
      speedMps: speedMps,
      headingDeg: headingDeg,
      batteryPct: batteryPct,
    );
  }

  /// Wiadomość z brokera. Własną odrzucamy, starszą od już posiadanej też —
  /// MQTT nie obiecuje kolejności, a cofnięty znacznik wygląda jak zawracanie.
  void receive(GroupMessage message) {
    if (message.riderId == riderId) return;
    final previous = _others[message.riderId];
    if (previous != null && !message.at.isAfter(previous.at)) return;
    _others[message.riderId] = message;
  }

  /// Uczestnik opuścił grupę (wiadomość pożegnalna albo wyjście z sesji).
  void remove(String riderId) => _others.remove(riderId);

  GroupState state(DateTime now) {
    _others.removeWhere(
      (_, m) => now.difference(m.at).inSeconds >= forgetAfterS,
    );

    final me = _myPosition;
    final riders = <GroupRider>[
      for (final message in _others.values)
        GroupRider(
          riderId: message.riderId,
          label: message.label,
          position: message.position,
          at: message.at,
          ageS: now.difference(message.at).inSeconds,
          distanceM: me == null ? 0 : haversine(me, message.position),
          progressM: _progress(message.position),
          speedMps: message.speedMps,
          headingDeg: message.headingDeg,
          batteryPct: message.batteryPct,
          stale: now.difference(message.at).inSeconds >= staleAfterS,
        ),
    ];

    _sortColumn(riders);

    // Ostatni w kolumnie to ostatni z tych, o których cokolwiek wiemy.
    // Wyszarzony uczestnik nie może nim być: jego pozycja sprzed dwóch minut
    // powiedziałaby prowadzącemu, że wszyscy są bliżej, niż są.
    GroupRider? last;
    for (final rider in riders.reversed) {
      if (!rider.stale) {
        last = rider;
        break;
      }
    }

    return GroupState(
      riders: List.unmodifiable(riders),
      alerts: _detector.update(riders, now),
      last: last,
      distanceToLastM: last?.distanceM,
    );
  }

  /// Postęp wzdłuż mojej trasy — rzut pozycji na łamaną. Bez trasy `null`.
  double? _progress(LatLng position) {
    final route = _route;
    if (route == null) return null;
    final hit = closestOnPath(position, route);
    var sum = 0.0;
    for (var i = 1; i <= hit.segmentIndex && i < route.length; i++) {
      sum += haversine(route[i - 1], route[i]);
    }
    return sum + haversine(route[hit.segmentIndex], hit.point);
  }

  /// Kolejność kolumny: wzdłuż trasy, gdy ją znamy, inaczej po odległości
  /// ode mnie. Sortowanie po samej odległości bez trasy jest przybliżeniem
  /// i tak ma być opisane w UI — nie wiemy, czy ktoś jest z przodu, czy z tyłu.
  void _sortColumn(List<GroupRider> riders) {
    final withRoute = _route != null;
    riders.sort((a, b) {
      if (withRoute && a.progressM != null && b.progressM != null) {
        return b.progressM!.compareTo(a.progressM!);
      }
      return a.distanceM.compareTo(b.distanceM);
    });
  }
}
