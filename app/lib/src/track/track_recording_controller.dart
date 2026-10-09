import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:moto_core/moto_core.dart';

import '../data/track_store.dart';
import '../navigation/position_source.dart';

enum TrackRecordingState { idle, recording, paused }

/// Nagrywanie przejazdu z pozycji GPS. Tylko lokalnie — bez serwera.
class TrackRecordingController extends ChangeNotifier {
  TrackRecordingController({
    required this.store,
    required this.positions,
    required this.backgroundLocation,
    this.keepBackgroundActive,
    this.onTrackSaved,
  });

  final TrackStore store;
  final PositionSource positions;
  final BackgroundLocation backgroundLocation;

  /// Gdy zwraca true, stop nie wyłącza lokalizacji w tle (nawigacja, grupa).
  final bool Function()? keepBackgroundActive;
  final VoidCallback? onTrackSaved;

  final TrackRecorder _recorder = TrackRecorder();
  StreamSubscription<DevicePosition>? _sub;
  TrackRecordingState _state = TrackRecordingState.idle;
  bool _backgroundEnabled = false;
  int _holdCount = 0;

  TrackRecordingState get state => _state;
  bool get isRecording => _state == TrackRecordingState.recording;
  bool get isActive =>
      _state == TrackRecordingState.recording ||
      _state == TrackRecordingState.paused;

  int get pointCount => _recorder.points.length;

  double get liveDistanceM {
    final pts = _recorder.points;
    if (pts.length < 2) return 0;
    return pathLength([for (final p in pts) p.position]);
  }

  /// Nawigacja trzyma tło włączone — nie gasimy go przy stopie nagrania.
  void holdBackground() => _holdCount++;

  void releaseBackground() {
    if (_holdCount > 0) _holdCount--;
  }

  Future<bool> start() async {
    if (isActive) return true;
    final ok = await positions.ensurePermission();
    if (!ok) return false;
    await backgroundLocation.setActive(true);
    _backgroundEnabled = true;
    _state = TrackRecordingState.recording;
    await _sub?.cancel();
    _sub = positions.positions().listen(_onPosition);
    notifyListeners();
    return true;
  }

  void pause() {
    if (_state != TrackRecordingState.recording) return;
    _recorder.pause();
    _state = TrackRecordingState.paused;
    notifyListeners();
  }

  void resume() {
    if (_state != TrackRecordingState.paused) return;
    _state = TrackRecordingState.recording;
    notifyListeners();
  }

  Future<RecordedTrack?> stop({bool keepBackground = false}) async {
    await _sub?.cancel();
    _sub = null;
    final track = _recorder.finish(id: newTrackId());
    _state = TrackRecordingState.idle;
    if (_backgroundEnabled &&
        !keepBackground &&
        _holdCount == 0 &&
        (keepBackgroundActive?.call() != true)) {
      await backgroundLocation.setActive(false);
      _backgroundEnabled = false;
    }
    TrackStoreWarning? warning;
    if (track != null) {
      warning = await store.save(track);
      onTrackSaved?.call();
    }
    notifyListeners();
    if (warning != null) {
      // Wywołujący może pokazać SnackBar — zwracamy ślad mimo ostrzeżenia.
    }
    return track;
  }

  Future<void> cancel() async {
    await _sub?.cancel();
    _sub = null;
    _recorder.cancel();
    _state = TrackRecordingState.idle;
    if (_backgroundEnabled &&
        _holdCount == 0 &&
        (keepBackgroundActive?.call() != true)) {
      await backgroundLocation.setActive(false);
      _backgroundEnabled = false;
    }
    notifyListeners();
  }

  void _onPosition(DevicePosition fix) {
    if (_state == TrackRecordingState.recording) {
      if (_recorder.points.isEmpty) {
        _recorder.start(fix.position, when: DateTime.now().toUtc());
      } else if (_recorder.isRecording) {
        _recorder.addSample(fix.position, when: DateTime.now().toUtc());
      } else {
        _recorder.resume(fix.position, when: DateTime.now().toUtc());
      }
      notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}
