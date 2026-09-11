import 'models.dart';

/// Etykieta punktu trasy do listy i chipów. Bez nazwy — rola, nie współrzędne.
String waypointDisplayLabel(Waypoint waypoint, int oneBasedIndex) {
  if (waypoint.name != null && waypoint.name!.trim().isNotEmpty) {
    return waypoint.name!;
  }
  return switch (waypoint.kind) {
    WaypointKind.start => 'Start',
    WaypointKind.finish => 'Meta',
    WaypointKind.via => 'Punkt $oneBasedIndex',
  };
}
