import '../geo.dart';
import 'recorded_track.dart';

/// Bufor nagrywania śladu — filtr odległości i uproszczenie przy zapisie.
class TrackRecorder {
  TrackRecorder({
    this.minDistanceM = 15,
    this.simplifyToleranceM = 8,
    this.maxDisplayPoints = 500,
  });

  final double minDistanceM;
  final double simplifyToleranceM;
  final int maxDisplayPoints;

  final List<TrackPoint> _points = [];
  DateTime? _startedAt;
  bool _paused = false;

  bool get isRecording => _startedAt != null && !_paused;
  bool get isActive => _startedAt != null;

  List<TrackPoint> get points => List.unmodifiable(_points);

  /// Rozpoczyna nagranie od [position].
  void start(LatLng position, {DateTime? when}) {
    _points.clear();
    _paused = false;
    _startedAt = (when ?? DateTime.now()).toUtc();
    _points.add(TrackPoint(position: position, time: _startedAt));
  }

  /// Kolejna próbka — ignorowana, gdy za blisko poprzedniej.
  bool addSample(LatLng position, {DateTime? when}) {
    if (!isRecording) return false;
    if (_points.isNotEmpty) {
      final last = _points.last.position;
      if (haversine(last, position) < minDistanceM) return false;
    }
    _points.add(TrackPoint(position: position, time: (when ?? DateTime.now()).toUtc()));
    return true;
  }

  void pause() {
    if (!isActive) return;
    _paused = true;
  }

  void resume(LatLng position, {DateTime? when}) {
    if (!isActive || !_paused) return;
    _paused = false;
    addSample(position, when: when);
  }

  /// Kończy nagranie i zwraca ślad z uproszczoną geometrią.
  RecordedTrack? finish({
    required String id,
    String? name,
    DateTime? endedAt,
  }) {
    if (!isActive || _points.length < 2) {
      _reset();
      return null;
    }
    final started = _startedAt ?? _points.first.time ?? DateTime.now().toUtc();
    final ended = (endedAt ?? DateTime.now()).toUtc();
    final simplified = _simplify([for (final p in _points) p.position]);
    final out = RecordedTrack(
      id: id,
      name: name ?? _defaultName(started),
      startedAt: started,
      endedAt: ended,
      points: _rebuildTimes(simplified),
    );
    _reset();
    return out;
  }

  void cancel() => _reset();

  void _reset() {
    _points.clear();
    _startedAt = null;
    _paused = false;
  }

  String _defaultName(DateTime started) {
    final d = started.toLocal();
    return 'Przejazd ${d.day.toString().padLeft(2, '0')}.'
        '${d.month.toString().padLeft(2, '0')}.${d.year}';
  }

  List<TrackPoint> _rebuildTimes(List<LatLng> simplified) {
    if (_points.isEmpty) {
      return [for (final p in simplified) TrackPoint(position: p)];
    }
    final src = 0;
    return [
      for (final p in simplified)
        TrackPoint(
          position: p,
          time: _nearestTime(p, src),
        ),
    ];
  }

  DateTime? _nearestTime(LatLng p, int startIdx) {
    var best = startIdx;
    var bestD = double.infinity;
    for (var i = startIdx; i < _points.length; i++) {
      final d = haversine(p, _points[i].position);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return _points[best].time;
  }

  /// Douglas–Peucker w metrach (przybliżenie płaskie).
  List<LatLng> _simplify(List<LatLng> points) {
    if (points.length <= 2) return List.of(points);
    final keep = List<bool>.filled(points.length, false)
      ..[0] = true
      ..[points.length - 1] = true;
    _dp(points, 0, points.length - 1, simplifyToleranceM, keep);
    final out = [for (var i = 0; i < points.length; i++) if (keep[i]) points[i]];
    return _limitPoints(out);
  }

  void _dp(List<LatLng> pts, int start, int end, double tol, List<bool> keep) {
    if (end <= start + 1) return;
    var maxD = 0.0;
    var idx = start;
    final a = pts[start];
    final b = pts[end];
    for (var i = start + 1; i < end; i++) {
      final d = _perpDistanceM(pts[i], a, b);
      if (d > maxD) {
        maxD = d;
        idx = i;
      }
    }
    if (maxD > tol) {
      keep[idx] = true;
      _dp(pts, start, idx, tol, keep);
      _dp(pts, idx, end, tol, keep);
    }
  }

  double _perpDistanceM(LatLng p, LatLng a, LatLng b) {
    final hit = closestOnSegment(p, a, b);
    return haversine(p, hit);
  }

  List<LatLng> _limitPoints(List<LatLng> points) {
    if (points.length <= maxDisplayPoints) return points;
    final step = points.length / maxDisplayPoints;
    final out = <LatLng>[];
    for (var i = 0; i < maxDisplayPoints; i++) {
      out.add(points[(i * step).floor().clamp(0, points.length - 1)]);
    }
    if (out.last != points.last) out.add(points.last);
    return out;
  }

  /// Uproszczenie istniejącego śladu do rysowania na mapie.
  List<LatLng> simplifyForDisplay(List<LatLng> points) =>
      _limitPoints(_simplify(points));
}
