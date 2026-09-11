import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

void main() {
  test('stamp oznacza komórki wzdłuż odcinka', () {
    final grid = VisitedGrid(cellSizeM: 2000, corridorM: 500);
    grid.stamp([
      const LatLng(50.0, 20.0),
      const LatLng(50.02, 20.02),
    ]);
    expect(grid.visitedKeys, isNotEmpty);
    expect(grid.isEmpty, isFalse);
  });

  test('cellsIn zwraca tylko komórki w viewporcie', () {
    final grid = VisitedGrid(cellSizeM: 2000);
    grid.stamp([const LatLng(50.05, 19.95)]);
    final viewport = BBox(50.0, 19.9, 50.1, 20.0);
    final fog = grid.cellsIn(viewport, visitedOnly: false);
    final visited = grid.cellsIn(viewport, visitedOnly: true);
    expect(fog.length + visited.length, greaterThan(0));
    for (final cell in fog) {
      expect(cell.minLat, greaterThanOrEqualTo(viewport.minLat - 0.05));
      expect(cell.maxLat, lessThanOrEqualTo(viewport.maxLat + 0.05));
    }
  });

  test('round-trip JSON list', () {
    final a = VisitedGrid(cellSizeM: 2000);
    a.stamp([const LatLng(49.8, 19.2), const LatLng(49.81, 19.21)]);
    final b = VisitedGrid(cellSizeM: 2000);
    b.loadJsonList(a.toJsonList());
    expect(b.visitedKeys, a.visitedKeys);
  });
}
