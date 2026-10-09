import 'dart:async';

import 'package:flutter/material.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as fm;
import 'package:moto_core/moto_core.dart' as core;

import '../data/track_store.dart';

/// Warstwa Odkrywcy: linie śladów i mgła na nieodwiedzonych polach siatki.
class ExplorerLayerController extends ChangeNotifier {
  ExplorerLayerController({required this.store});

  final TrackStore store;

  final core.TrackRecorder _displaySimplifier =
      core.TrackRecorder(maxDisplayPoints: 500);
  List<core.RecordedTrack> _tracks = const [];
  core.VisitedGrid? _grid;
  List<List<fm.LatLng>> _fogCells = const [];
  List<List<fm.LatLng>> _trackLines = const [];
  double _lastZoom = 0;
  List<List<fm.LatLng>> get trackLines => _trackLines;
  List<List<fm.LatLng>> get fogCells => _fogCells;
  bool get showFog => _lastZoom >= 8;
  bool get hasTracks => _tracks.isNotEmpty;

  Future<void> reload() async {
    _tracks = await store.loadAll();
    _grid = await store.visitedGrid();
    _rebuildLines();
    notifyListeners();
  }

  void onStoreChanged() {
    unawaited(reload());
  }

  void updateViewport(MapCamera camera, {int marginCells = 1}) {
    _lastZoom = camera.zoom;
    final grid = _grid;
    if (grid == null || grid.isEmpty) {
      _fogCells = const [];
      notifyListeners();
      return;
    }
    if (!showFog) {
      if (_fogCells.isNotEmpty) {
        _fogCells = const [];
        notifyListeners();
      }
      return;
    }
    final bounds = camera.visibleBounds;
    final viewport = core.BBox(
      bounds.south,
      bounds.west,
      bounds.north,
      bounds.east,
    ).padded(grid.cellSizeM * marginCells);
    final cells = grid.cellsIn(viewport, visitedOnly: false);
    _fogCells = [for (final cell in cells) _cellRing(cell)];
    notifyListeners();
  }

  void _rebuildLines() {
    _trackLines = [
      for (final track in _tracks)
        [
          for (final p in _displaySimplifier.simplifyForDisplay(track.positions))
            fm.LatLng(p.lat, p.lon),
        ],
    ];
  }

  List<fm.LatLng> _cellRing(core.BBox cell) => [
        fm.LatLng(cell.minLat, cell.minLon),
        fm.LatLng(cell.minLat, cell.maxLon),
        fm.LatLng(cell.maxLat, cell.maxLon),
        fm.LatLng(cell.maxLat, cell.minLon),
        fm.LatLng(cell.minLat, cell.minLon),
      ];
}

/// Mgła na nieodwiedzonych komórkach siatki.
class ExplorerFogLayer extends StatelessWidget {
  const ExplorerFogLayer({
    super.key,
    required this.cells,
    required this.visible,
  });

  final List<List<fm.LatLng>> cells;
  final bool visible;

  static const _fogColor = Color(0x33000000);

  @override
  Widget build(BuildContext context) {
    if (!visible || cells.isEmpty) return const SizedBox.shrink();
    return PolygonLayer(
      polygons: [
        for (final ring in cells)
          Polygon(
            points: ring,
            pattern: const StrokePattern.solid(),
            color: _fogColor,
            borderColor: Colors.transparent,
          ),
      ],
    );
  }
}

/// Wszystkie nagrane ślady jako półprzezroczyste linie.
class ExplorerTracksLayer extends StatelessWidget {
  const ExplorerTracksLayer({
    super.key,
    required this.lines,
    required this.visible,
  });

  final List<List<fm.LatLng>> lines;
  final bool visible;

  static const _trackColor = Color(0x664A90D9);

  @override
  Widget build(BuildContext context) {
    if (!visible || lines.isEmpty) return const SizedBox.shrink();
    return PolylineLayer(
      polylines: [
        for (final line in lines)
          if (line.length >= 2)
            Polyline(
              points: line,
              strokeWidth: 3,
              color: _trackColor,
            ),
      ],
    );
  }
}

/// Legenda mapy Odkrywcy — jak krętość, zwijana.
class ExplorerLegend extends StatefulWidget {
  const ExplorerLegend({super.key, this.showFogHint = true});

  final bool showFogHint;

  @override
  State<ExplorerLegend> createState() => _ExplorerLegendState();
}

class _ExplorerLegendState extends State<ExplorerLegend> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: _expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _row(const Color(0x664A90D9), AppLocalizations.of(context).explorerRidden),
                    const SizedBox(height: 4),
                    _row(const Color(0x33000000), AppLocalizations.of(context).explorerNotYet),
                    if (widget.showFogHint) ...[
                      const SizedBox(height: 4),
                      Text(
                        AppLocalizations.of(context).explorerZoomHint,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _swatch(const Color(0x664A90D9)),
                    const SizedBox(width: 6),
                    _swatch(const Color(0x33000000)),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _row(Color color, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _swatch(color),
          const SizedBox(width: 8),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      );

  Widget _swatch(Color color) => Container(
        width: 18,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
          border: Border.all(color: Colors.black26),
        ),
      );
}
