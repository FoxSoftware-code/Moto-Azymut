import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moto_core/moto_core.dart';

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
    this.speaker = const SilentSpeaker(),
    this.onReroute,
    this.hazards = const [],
    NavigationSession? session,
  })  : _route = route,
        _session = session ?? NavigationSession(route: route, hazards: hazards);

  /// Warstwa ostrzeżeń dla całego przejazdu. Trzymana tutaj, a nie tylko
  /// w sesji, bo przeliczenie trasy buduje sesję od nowa — bez tego po
  /// pierwszym zjeździe z trasy fotoradary milkłyby do końca jazdy.
  final List<Hazard> hazards;

  final PositionSource positions;
  final Speaker speaker;

  /// Wołane raz na potwierdzony zjazd z trasy. Przeliczenie jest decyzją
  /// wyżej — kontroler nie zna silnika routingu.
  final Future<Route?> Function(LatLng from)? onReroute;

  Route _route;
  NavigationSession _session;
  StreamSubscription<DevicePosition>? _sub;

  Route get route => _route;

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

  String? _error;
  String? get error => _error;

  Future<bool> start() async {
    // Platforma bez zaimplementowanego kanalu rzuca stad wyjatkiem. Bez
    // tego catch leci on jako nieobsluzony blad asynchroniczny, a ekran
    // jazdy zostaje na „Czekam na sygnal…" i nigdy nie tlumaczy dlaczego.
    final bool granted;
    try {
      granted = await positions.ensurePermission();
    } on Object catch (e) {
      _error = 'To urządzenie nie udostępnia pozycji nawigacji ($e).';
      notifyListeners();
      return false;
    }
    if (!granted) {
      _error = 'Bez dostępu do lokalizacji nawigacja nie ruszy.';
      notifyListeners();
      return false;
    }
    _error = null;
    _sub = positions.positions().listen(
          _onPosition,
          onError: (Object e) {
            _error = 'Utracono sygnał lokalizacji.';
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

  Future<void> _onPosition(DevicePosition device) async {
    _last = device;
    final state = _session.update(device.position);
    _state = state;
    notifyListeners();

    final phrase = state.announcement;
    if (phrase != null && !_muted) {
      unawaited(speaker.say(phrase));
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
      final fresh = await handler(from);
      if (fresh != null && fresh.points.length >= 2) {
        _route = fresh;
        // Nowa trasa to nowa historia zapowiedzi — inaczej pierwszy manewr
        // po przeliczeniu zostałby przemilczany.
        _session = NavigationSession(route: fresh, hazards: hazards);
        _state = _session.update(from);
      }
    } on RoutingException catch (e) {
      _error = e.message;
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
