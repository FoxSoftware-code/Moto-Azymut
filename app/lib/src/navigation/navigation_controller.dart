import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moto_core/moto_core.dart';

import '../text/phrases.dart';
import '../text/pl_phrases.dart';
import 'position_source.dart';

/// Co robi warstwa mowy. Interfejs, a nie `flutter_tts` wprost, bo
/// syntezator w testach ma być zwykłą listą wypowiedzianych zdań.
abstract class Speaker {
  Future<void> say(String phrase);

  Future<void> stop();
}

class SilentSpeaker implements Speaker {
  const SilentSpeaker();

  @override
  Future<void> say(String phrase) async {}

  @override
  Future<void> stop() async {}
}

/// Spina pozycję, sesję nawigacji i głos.
///
/// Cała logika „co i kiedy powiedzieć” siedzi w [NavigationSession]
/// w rdzeniu — tutaj zostaje wyłącznie wodociąg.
class NavigationController extends ChangeNotifier {
  NavigationController({
    required Route route,
    required this.positions,
    List<Waypoint>? waypoints,
    this.speaker = const SilentSpeaker(),
    this.phrases = plPhrases,
    this.onReroute,
    this.hazards = const [],
    NavigationSession? session,
  })  : _route = route,
        _remainingWaypoints = _initialRemaining(waypoints, route),
        _session = session ?? NavigationSession(route: route, hazards: hazards);

  /// Warstwa ostrzeżeń dla całego przejazdu. Trzymana tutaj, a nie tylko
  /// w sesji, bo przeliczenie trasy buduje sesję od nowa — bez tego po
  /// pierwszym zjeździe z trasy fotoradary milkłyby do końca jazdy.
  final List<Hazard> hazards;

  final PositionSource positions;
  final Speaker speaker;

  /// Zdania w języku użytkownika. Sesja w rdzeniu oddaje [Announcement],
  /// czyli sam powód odezwania się — bez tego kontroler nie miałby czego
  /// podać syntezatorowi. Zmienne, bo język da się przełączyć w trakcie
  /// jazdy — ekran podmienia je przy przebudowie.
  Phrases phrases;

  /// Wołane przy zjeździe z trasy albo po pominięciu punktu pośredniego.
  /// Przeliczenie jest decyzją wyżej — kontroler nie zna silnika routingu.
  final Future<Route?> Function(
    LatLng from,
    List<Waypoint> remaining,
  )? onReroute;

  Route _route;
  NavigationSession _session;
  StreamSubscription<DevicePosition>? _sub;

  /// Punkty jeszcze do odwiedzenia (po starcie): via…, meta.
  List<Waypoint> _remainingWaypoints;

  Route get route => _route;

  List<Waypoint> get remainingWaypoints =>
      List.unmodifiable(_remainingWaypoints);

  /// Czy można pominąć najbliższy punkt pośredni.
  bool get canSkipVia =>
      _remainingWaypoints.any((w) => w.kind == WaypointKind.via);

  /// Ostrzeżenia przypięte do aktualnej trasy — te same, o których mówi
  /// sesja. Ekran rysuje je z tego, zamiast liczyć przypięcie drugi raz.
  List<HazardOnRoute> get hazardsAhead => _session.hazards;

  NavigationState? _state;
  NavigationState? get state => _state;

  DevicePosition? _last;
  DevicePosition? get lastPosition => _last;

  bool _muted = false;
  bool get muted => _muted;

  bool _rerouting = false;
  bool get rerouting => _rerouting;

  /// Błąd jako przepis na zdanie, a nie gotowe zdanie: zmiana języka
  /// w trakcie jazdy ma przełożyć także komunikat, który już wisi.
  String Function(Phrases)? _error;
  String? get error => _error?.call(phrases);

  static List<Waypoint> _initialRemaining(
    List<Waypoint>? waypoints,
    Route route,
  ) {
    if (waypoints != null && waypoints.length >= 2) {
      return List.of(waypoints.sublist(1));
    }
    if (route.points.length >= 2) {
      return [Waypoint(route.points.last, kind: WaypointKind.finish)];
    }
    return const [];
  }

  Future<bool> start() async {
    // Platforma bez zaimplementowanego kanalu rzuca stad wyjatkiem. Bez
    // tego catch leci on jako nieobsluzony blad asynchroniczny, a ekran
    // jazdy zostaje na „Czekam na sygnal…" i nigdy nie tlumaczy dlaczego.
    final bool granted;
    try {
      granted = await positions.ensurePermission();
    } on Object catch (e) {
      _error = (p) => p.messages.positionUnavailable(e);
      notifyListeners();
      return false;
    }
    if (!granted) {
      _error = (p) => p.messages.positionDenied;
      notifyListeners();
      return false;
    }
    _error = null;
    _sub = positions.positions().listen(
          _onPosition,
          onError: (Object e) {
            _error = (p) => p.messages.positionLost;
            notifyListeners();
          },
        );
    return true;
  }

  void toggleMute() {
    _muted = !_muted;
    if (_muted) unawaited(speaker.stop());
    notifyListeners();
  }

  /// Pomija najbliższy punkt pośredni i przelicza trasę do kolejnych celów.
  Future<void> skipNextVia() async {
    final idx =
        _remainingWaypoints.indexWhere((w) => w.kind == WaypointKind.via);
    if (idx < 0) return;
    _remainingWaypoints = [
      ..._remainingWaypoints.sublist(0, idx),
      ..._remainingWaypoints.sublist(idx + 1),
    ];
    notifyListeners();
    final pos = _last?.position ?? _route.points.first;
    await _reroute(pos);
  }

  Future<void> _onPosition(DevicePosition device) async {
    _last = device;
    final state = _session.update(device.position);
    _state = state;
    notifyListeners();

    // Rdzeń mówi CO ogłosić, zdanie powstaje tutaj.
    final what = state.announcement;
    if (what != null && !_muted) {
      unawaited(speaker.say(phrases.announcement(what)));
    }
    if (state.offRoute && !_rerouting) {
      await _reroute(device.position);
    }
  }

  Future<void> _reroute(LatLng from) async {
    final handler = onReroute;
    if (handler == null) return;
    _rerouting = true;
    notifyListeners();
    try {
      final fresh = await handler(from, _remainingWaypoints);
      if (fresh != null && fresh.points.length >= 2) {
        _route = fresh;
        // Nowa trasa to nowa historia zapowiedzi — inaczej pierwszy manewr
        // po przeliczeniu zostałby przemilczany.
        _session = NavigationSession(route: fresh, hazards: hazards);
        _state = _session.update(from);
      }
    } on RoutingException catch (e) {
      _error = (p) => p.messages.routing(e.reason);
    } finally {
      _rerouting = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(speaker.stop());
    super.dispose();
  }
}
