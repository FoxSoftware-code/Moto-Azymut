import 'dart:convert';
import 'dart:io';

import 'package:moto_core/moto_core.dart';
import 'package:path_provider/path_provider.dart';

/// Lokalny magazyn nagrań śladów. Osobno od biblioteki planowanych tras.
class TrackStore {
  TrackStore(this._dir);

  static const maxTracks = 200;
  static const maxBytes = 50 * 1024 * 1024;

  final Directory _dir;
  File get _indexFile => File('${_dir.path}/index.json');

  List<RecordedTrackMeta> _index = const [];
  bool _loaded = false;
  VisitedGrid? _visitedGrid;

  static Future<TrackStore> open() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/tracks');
    await dir.create(recursive: true);
    return TrackStore(dir);
  }

  Future<List<RecordedTrackMeta>> list() async {
    await _ensureLoaded();
    return List.unmodifiable(_index);
  }

  Future<RecordedTrack?> byId(String id) async {
    await _ensureLoaded();
    RecordedTrackMeta? meta;
    for (final t in _index) {
      if (t.id == id) {
        meta = t;
        break;
      }
    }
    if (meta == null) return null;
    final file = File('${_dir.path}/$id.json');
    if (!await file.exists()) return null;
    try {
      final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return RecordedTrack.fromParts(
        index: meta.toJson(),
        points: RecordedTrack.pointsFromJson(json),
      );
    } on Object catch (_) {
      return null;
    }
  }

  Future<List<RecordedTrack>> loadAll() async {
    await _ensureLoaded();
    final out = <RecordedTrack>[];
    for (final meta in _index) {
      final track = await byId(meta.id);
      if (track != null) out.add(track);
    }
    return out;
  }

  /// Zwraca wspólną siatkę odwiedzonych pól. Przebudowywana po zmianach.
  Future<VisitedGrid> visitedGrid() async {
    if (_visitedGrid != null) return _visitedGrid!;
    final grid = VisitedGrid();
    final tracks = await loadAll();
    for (final track in tracks) {
      grid.stamp(track.positions);
    }
    _visitedGrid = grid;
    return grid;
  }

  void invalidateGrid() => _visitedGrid = null;

  /// Zapisuje nagranie. Zwraca ostrzeżenie, gdy przekroczono limit.
  Future<TrackStoreWarning?> save(RecordedTrack track) async {
    await _ensureLoaded();
    final next = [..._index]..removeWhere((t) => t.id == track.id);
    next.insert(0, RecordedTrackMeta.fromTrack(track));
    _index = next;
    if (_index.length > maxTracks) {
      return TrackStoreWarning.tooMany;
    }
    await _persistIndex();
    await File('${_dir.path}/${track.id}.json').writeAsString(
      jsonEncode(track.toPointsJson()),
    );
    final size = await _totalBytes();
    invalidateGrid();
    if (size > maxBytes) {
      return TrackStoreWarning.tooLarge;
    }
    return null;
  }

  Future<void> delete(String id) async {
    await _ensureLoaded();
    _index = [..._index]..removeWhere((t) => t.id == id);
    await _persistIndex();
    final file = File('${_dir.path}/$id.json');
    if (await file.exists()) await file.delete();
    invalidateGrid();
  }

  Future<void> rename(String id, String name) async {
    await _ensureLoaded();
    final i = _index.indexWhere((t) => t.id == id);
    if (i < 0) return;
    final old = _index[i];
    final next = [..._index];
    next[i] = old.copyWith(name: name.trim().isEmpty ? old.name : name.trim());
    _index = next;
    await _persistIndex();
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    if (!await _indexFile.exists()) {
      _index = const [];
      return;
    }
    try {
      final raw = await _indexFile.readAsString();
      final json = jsonDecode(raw);
      if (json is! List) {
        _index = const [];
        return;
      }
      _index = [
        for (final item in json)
          if (item is Map<String, dynamic>) RecordedTrackMeta.fromJson(item),
      ];
    } on Object catch (_) {
      _index = const [];
    }
  }

  Future<void> _persistIndex() async {
    await _indexFile.writeAsString(
      jsonEncode([for (final t in _index) t.toJson()]),
    );
  }

  Future<int> _totalBytes() async {
    var total = 0;
    await for (final entity in _dir.list()) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }
}

/// Metadane nagrania w indeksie — bez pełnej geometrii.
class RecordedTrackMeta {
  const RecordedTrackMeta({
    required this.id,
    required this.name,
    required this.startedAt,
    required this.endedAt,
    required this.distanceM,
    required this.pointCount,
  });

  final String id;
  final String name;
  final DateTime startedAt;
  final DateTime endedAt;
  final int distanceM;
  final int pointCount;

  factory RecordedTrackMeta.fromTrack(RecordedTrack track) => RecordedTrackMeta(
        id: track.id,
        name: track.name,
        startedAt: track.startedAt,
        endedAt: track.endedAt,
        distanceM: track.computedDistanceM.round(),
        pointCount: track.points.length,
      );

  factory RecordedTrackMeta.fromJson(Map<String, dynamic> json) =>
      RecordedTrackMeta(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Przejazd',
        startedAt: DateTime.parse(json['startedAt'] as String).toUtc(),
        endedAt: DateTime.parse(json['endedAt'] as String).toUtc(),
        distanceM: (json['distanceM'] as num?)?.round() ?? 0,
        pointCount: (json['pointCount'] as num?)?.round() ?? 0,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'startedAt': startedAt.toUtc().toIso8601String(),
        'endedAt': endedAt.toUtc().toIso8601String(),
        'distanceM': distanceM,
        'pointCount': pointCount,
      };

  RecordedTrackMeta copyWith({String? name}) => RecordedTrackMeta(
        id: id,
        name: name ?? this.name,
        startedAt: startedAt,
        endedAt: endedAt,
        distanceM: distanceM,
        pointCount: pointCount,
      );
}

String newTrackId() {
  final ms = DateTime.now().millisecondsSinceEpoch;
  return 'trk_${ms.toRadixString(36)}';
}

/// Przekroczony limit nagrań: liczby ([TrackStore.maxTracks]) albo miejsca.
enum TrackStoreWarning { tooMany, tooLarge }
