import '../geo.dart';
import 'place_source.dart';

/// Czy punkt leży **w** miejscowości, a nie tylko w jej pobliżu — granica
/// 500 m od punktu miejscowości. Rdzeń oddaje sam fakt; etykietę
/// („Strawczyn” albo „k. Strawczyna”) składa aplikacja w języku użytkownika.
bool isAtPlace(LatLng position, RankedPlace hit) =>
    haversine(position, hit.position) < 500;
