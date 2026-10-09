import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moto_core/moto_core.dart';

import '../text/phrases.dart';
import '../text/pl_phrases.dart';

import '../navigation/navigation_controller.dart' show Speaker, SilentSpeaker;
import '../navigation/position_source.dart';
import 'mqtt_group_transport.dart';

/// Alert grupy z chwilą, w której padł. Ekran pokazuje świeże, a nie
/// wszystko od początku wyjazdu.
class TimedGroupAlert {
  const TimedGroupAlert(this.alert, this.at);

  final GroupAlert alert;
  final DateTime at;
}

/// Spina pozycję, transport i sesję grupy.
///
/// Ten sam podział, co w [NavigationController]: cała logika — kadencja
/// publikacji, kolejność kolumny, wygaszanie, alerty — siedzi w
/// [GroupSession] w rdzeniu, a tutaj zostaje wyłącznie wodociąg.
class GroupController extends ChangeNotifier {
  GroupController({
    required this.transport,
    required this.positions,
    required this.invite,
    required this.riderId,
    this.label,
    this.speaker = const SilentSpeaker(),
    this.phrases = plPhrases,
    bool spoken = true,
    Stream<String>? departures,
    Stream<GroupLinkState>? status,
    Future<void> Function(bool active)? onBackground,
    GroupSession? session,
    this.tick = const Duration(seconds: 5),
  })  : _spoken = spoken,
        _departures = departures,
        _status = status,
        _onBackground = onBackground,
        _clientId = groupClientId(riderId),
        _session = session ?? GroupSession(riderId: riderId, label: label);

  final GroupTransport transport;
  final PositionSource positions;
  final GroupInvite invite;
  final String riderId;
  final String? label;
  final Speaker speaker;

  /// Język alertów mówionych. Zmienne — przełączenie języka nie rozwiązuje
  /// grupy.
  Phrases phrases;

  /// Co ile przeliczamy stan bez nowych danych.
  ///
  /// To jedyna realna różnica wobec nawigacji: tam wszystko dzieje się na
  /// przyjściu pozycji, a tutaj wygaszenie znacznika i alert „nie daje znaku
  /// życia od trzech minut" muszą tyknąć **właśnie wtedy**, gdy nic nie
  /// przychodzi — bo to cisza jest zdarzeniem.
  final Duration tick;

  final GroupSession _session;

  /// Identyfikator klienta MQTT losowany **raz na dołączenie**, nie na próbę
  /// połączenia — inaczej po każdym tunelu broker widziałby nowego klienta.
  final String _clientId;
  final Stream<String>? _departures;
  final Stream<GroupLinkState>? _status;

  /// Włącznik pozycji przy zgaszonym ekranie. Wstrzykiwany, bo to kontrakt
  /// kanału platformowego — testy nie mają startować usługi systemowej.
  final Future<void> Function(bool active)? _onBackground;

  StreamSubscription<DevicePosition>? _positionSub;
  StreamSubscription<GroupMessage>? _messageSub;
  StreamSubscription<String>? _departureSub;
  StreamSubscription<GroupLinkState>? _statusSub;
  Timer? _timer;

  GroupState? _state;
  GroupState? get state => _state;

  bool _spoken;
  bool get spoken => _spoken;

  /// Błąd jako przepis na zdanie — w języku, który obowiązuje przy rysowaniu.
  String Function(Phrases)? _error;
  String? get error => _error?.call(phrases);

  /// Zdanie o stanie połączenia albo `null`, gdy wszystko stoi.
  GroupLinkProblem? _link;
  GroupLinkProblem? get linkProblem => _link;
  String? get linkMessage =>
      _link == null ? null : phrases.status.groupLink(_link!);

  bool get connected => transport.connected;

  final List<TimedGroupAlert> _alerts = [];
  List<TimedGroupAlert> get recentAlerts => List.unmodifiable(_alerts);

  /// Ostatnia opublikowana pozycja. Trzymana, żeby po powrocie zasięgu
  /// wysłać ją od razu — bez tego koledzy czekaliby na nas do najbliższego
  /// heartbeatu, czyli do minuty po wyjechaniu z tunelu.
  GroupMessage? _lastPublished;

  int get riderCount => _state?.riders.length ?? 0;

  Future<bool> join() async {
    // Platforma bez zaimplementowanego kanału rzuca stąd wyjątkiem. Bez tego
    // catch leci on jako nieobsłużony błąd asynchroniczny, a ekran grupy
    // zostaje na „łączę…" i nigdy nie tłumaczy dlaczego. Ta sama pułapka,
    // co w NavigationController.start().
    final bool granted;
    try {
      granted = await positions.ensurePermission();
    } on Object catch (e) {
      _error = (p) => p.status.groupPositionUnavailable(e);
      notifyListeners();
      return false;
    }
    if (!granted) {
      _error = (p) => p.status.groupPositionDenied;
      notifyListeners();
      return false;
    }
    _error = null;

    _messageSub = transport.messages().listen(_onMessage);
    _departureSub = _departures?.listen(_onDeparture);
    _statusSub = _status?.listen(_onStatus);

    try {
      await transport.connect(
        broker: invite.broker,
        clientId: _clientId,
        topicFilter: invite.topicFilter,
      );
    } on GroupTransportException catch (e) {
      // Nie kończymy sesji: transport ponawia w tle, a ekran pokazuje baner.
      // Punkty na mapie kolegów są warte więcej niż komunikat o zerwanej sieci.
      _link = e.problem;
    }

    _positionSub = positions.positions().listen(_onPosition);
    _timer = Timer.periodic(tick, (_) => _refresh());
    await _onBackground?.call(true);
    notifyListeners();
    return true;
  }

  /// Trasa, wzdłuż której ustawiamy kolumnę. Bez niej kolejność bierze się
  /// z odległości ode mnie i jest tylko przybliżeniem — ekran ma o tym mówić.
  void attachRoute(List<LatLng>? points) {
    _session.attachRoute(points);
    _refresh();
  }

  void setSpoken(bool value) {
    _spoken = value;
    if (!value) unawaited(speaker.stop());
    notifyListeners();
  }

  Future<void> leave() async {
    // Pożegnanie **przed** rozłączeniem, i to zwykłą publikacją: inaczej
    // wisimy kolegom na mapie do `forgetAfterS`, czyli kwadrans po tym, jak
    // zjechaliśmy do domu. Ta sama droga co pozycja, więc rdzeń nadal nie
    // musi wiedzieć, że pod spodem jest MQTT z „ostatnią wolą".
    await transport.publish(invite.topicFor(riderId), farewellPayload());
    await _onBackground?.call(false);
    await transport.disconnect();
    await _stopStreams();
    notifyListeners();
  }

  Future<void> _onPosition(DevicePosition device) async {
    final message = _session.own(
      device.position,
      DateTime.now(),
      speedMps: device.speedMps,
      headingDeg: device.headingDeg,
    );
    _refresh();
    if (message == null) return;
    _lastPublished = message;
    await transport.publish(invite.topicFor(riderId), message.encode());
  }

  void _onMessage(GroupMessage message) {
    _session.receive(message);
    _refresh();
  }

  void _onDeparture(String riderId) {
    _session.remove(riderId);
    _refresh();
  }

  bool _wasConnected = false;

  void _onStatus(GroupLinkState status) {
    final wasDown = !_wasConnected;
    _wasConnected = status.connected;
    _link = status.problem;
    if (status.connected && wasDown) unawaited(_republish());
    notifyListeners();
  }

  Future<void> _republish() async {
    final last = _lastPublished;
    if (last == null) return;
    // Z oryginalnym czasem pomiaru: pozycja jest sprzed chwili w tunelu,
    // a nie sprzed sekundy. Wiek znacznika ma mówić prawdę.
    await transport.publish(invite.topicFor(riderId), last.encode());
  }

  void _refresh() {
    final now = DateTime.now();
    final state = _session.state(now);
    _state = state;
    for (final alert in state.alerts) {
      _alerts.insert(0, TimedGroupAlert(alert, now));
      if (_spoken) unawaited(speaker.say(phrases.status.groupAlert(alert)));
    }
    // Powtórzeń pilnuje GroupAlertDetector w rdzeniu - tutaj przycinamy
    // wyłącznie długość listy na ekranie.
    if (_alerts.length > 10) _alerts.removeRange(10, _alerts.length);
    notifyListeners();
  }

  Future<void> _stopStreams() async {
    _timer?.cancel();
    _timer = null;
    await _positionSub?.cancel();
    await _messageSub?.cancel();
    await _departureSub?.cancel();
    await _statusSub?.cancel();
    _positionSub = null;
    _messageSub = null;
    _departureSub = null;
    _statusSub = null;
  }

  @override
  void dispose() {
    unawaited(_stopStreams());
    unawaited(speaker.stop());
    super.dispose();
  }
}
