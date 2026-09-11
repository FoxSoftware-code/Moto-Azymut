import '../geo.dart';
import 'place_source.dart';

/// Krótka etykieta miejsca w pobliżu punktu — do chipów trasy zamiast
/// surowych współrzędnych.
String formatNearPlaceLabel(LatLng position, RankedPlace hit) {
  final distance = haversine(position, hit.position).round();
  if (distance < 500) return hit.name;
  return 'k. ${hit.name}';
}
