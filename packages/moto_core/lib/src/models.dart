import 'geo.dart';

/// Punkt trasy wskazany przez użytkownika.
class Waypoint {
  const Waypoint(this.position, {this.name, this.kind = WaypointKind.via});

  final LatLng position;
  final String? name;
  final WaypointKind kind;

  Waypoint copyWith({LatLng? position, String? name, WaypointKind? kind}) =>
      Waypoint(position ?? this.position,
          name: name ?? this.name, kind: kind ?? this.kind);
}

enum WaypointKind { start, via, finish }

/// Manewr turn-by-turn. Pola odpowiadają temu, co zwraca GraphHopper
/// w `instructions`; tłumaczenie na polski robi warstwa UI, nie silnik.
class Instruction {
  const Instruction({
    required this.sign,
    required this.text,
    required this.distanceM,
    required this.durationS,
    required this.pointIndex,
    this.streetName,
    this.exitNumber,
  });

  /// Kod manewru wg GraphHoppera (-3..6, 4 = cel, 5 = punkt pośredni).
  final int sign;
  final String text;
  final double distanceM;
  final int durationS;

  /// Indeks w geometrii trasy, od którego manewr się zaczyna.
  final int pointIndex;
  final String? streetName;
  final int? exitNumber;
}

/// Policzona trasa. Geometria pochodzi wyłącznie z silnika routingu —
/// nic w aplikacji nie dorysowuje odcinków „na oko”.
/// Skąd wzięła się trasa.
///
/// Trasa policzona na telefonie **różni się** od tej z instancji i nie da
/// się tego schować: silnik offline nie zna krętości dróg ani nachyleń,
/// a zakręty biorą się z bazy korytarzy. Użytkownik ma prawo wiedzieć,
/// którą wersję ogląda — cicha degradacja jest gorsza od gorszej trasy.
class RouteSource {
  const RouteSource({
    required this.engine,
    required this.offline,
    this.corridorNames = const [],
    this.degradedFrom,
    this.note,
  });

  /// `graphhopper` albo `valhalla`.
  final String engine;

  /// Czy policzono bez sieci.
  final bool offline;

  /// Kręte korytarze, przez które przewleczono trasę — do zdania
  /// „przez: Przełęcz Salomona, …”. Puste przy włączonych korytarzach
  /// znaczy, że baza nic nie znalazła i trasa jest prostsza, niż profil
  /// obiecuje.
  final List<String> corridorNames;

  /// Profil, o który poprosił użytkownik, gdy offline musiał zejść do
  /// innego (`curvy_hills` → `curvy`). `null`, gdy policzono żądanym.
  final String? degradedFrom;

  /// Zdanie do UI o okolicznościach, np. „instancja nieosiągalna”.
  final String? note;

  bool get usedCorridors => corridorNames.isNotEmpty;
}

class Route {
  Route({
    required this.points,
    required this.distanceM,
    required this.durationS,
    this.instructions = const [],
    this.ascendM,
    this.descendM,
    this.profileId,
    this.description,
    this.majorRoadShare,
    this.source,
  });

  final List<LatLng> points;
  final double distanceM;
  final int durationS;
  final List<Instruction> instructions;
  final double? ascendM;
  final double? descendM;
  final String? profileId;

  /// Opis wygenerowany przez [AiProvider] — zawsze na podstawie policzonej
  /// trasy, nigdy zamiast niej.
  final String? description;

  /// Udział długości po autostradach, ekspresówkach i drogach krajowych
  /// (0..1). Liczony z `details.road_class`, gdy silnik je zwrócił —
  /// bez tego generator pętli nie odróżni serpentyn od objazdu DK-ą.
  final double? majorRoadShare;

  /// Czym i w jakich warunkach policzono tę trasę. `null` u starszych
  /// wywołań — pole jest opcjonalne, żeby nie ruszać istniejących
  /// konstruktorów ani testów.
  ///
  /// To jedyny kanał, którym „liczył to telefon, nie instancja” dociera do
  /// UI. Bez niego trasa offline byłaby nieodróżnialna od tej z instancji,
  /// a nie jest — patrz [RouteSource].
  final RouteSource? source;

  BBox get bounds => BBox.of(points);

  /// Krętość całej trasy w tej samej skali co profile: niżej = kręciej.
  double get curvatureRatio => curvature(points);

  RouteSummary get summary => RouteSummary(
        distanceM: distanceM,
        durationS: durationS,
        curvature: curvatureRatio,
        ascendM: ascendM,
        profileId: profileId,
        start: points.isEmpty ? null : points.first,
        end: points.isEmpty ? null : points.last,
      );
}

/// To — i tylko to — dostaje model językowy, kiedy ma opisać trasę.
class RouteSummary {
  const RouteSummary({
    required this.distanceM,
    required this.durationS,
    required this.curvature,
    this.ascendM,
    this.profileId,
    this.start,
    this.end,
    this.viaNames = const [],
  });

  final double distanceM;
  final int durationS;
  final double curvature;
  final double? ascendM;
  final String? profileId;
  final LatLng? start;
  final LatLng? end;
  final List<String> viaNames;

  Map<String, Object?> toJson() => {
        'distance_km': (distanceM / 1000).toStringAsFixed(1),
        'duration_min': (durationS / 60).round(),
        'curvature': curvature.toStringAsFixed(3),
        if (ascendM != null) 'ascend_m': ascendM!.round(),
        if (profileId != null) 'profile': profileId,
        if (viaNames.isNotEmpty) 'via': viaNames,
      };
}

/// Wynik parsowania promptu przez model. Uwaga: **nie ma tu współrzędnych
/// innych niż start** — reszta powstaje z zapytań do OSM.
class TripIntent {
  const TripIntent({
    this.start,
    this.startQuery,
    this.maxKm,
    this.days = 1,
    this.poiTags = const [],
    this.avoid = const [],
    this.profileId,
    this.roundTrip = false,
  });

  final LatLng? start;

  /// Miejsce startu **nazwane słowami**, dokładnie tak, jak w zdaniu
  /// użytkownika. Na współrzędne zamienia je geokoder — model językowy
  /// nie ma jak podać pozycji, bo nie ma na nią pola w schemacie.
  final String? startQuery;
  final int? maxKm;
  final int days;
  final List<String> poiTags;
  final List<String> avoid;
  final String? profileId;
  final bool roundTrip;

  static TripIntent fromJson(Map<String, Object?> json) => TripIntent(
        startQuery: (json['start_place'] as String?)?.trim().isEmpty ?? true
            ? null
            : (json['start_place'] as String).trim(),
        maxKm: (json['max_km'] as num?)?.round(),
        days: (json['days'] as num?)?.round() ?? 1,
        poiTags: (json['poi_tags'] as List?)?.cast<String>() ?? const [],
        avoid: (json['avoid'] as List?)?.cast<String>() ?? const [],
        profileId: json['profile'] as String?,
        roundTrip: json['round_trip'] as bool? ?? false,
      );
}

/// Błędy, które UI musi umieć pokazać po ludzku. Cichy null jest zakazany —
/// „trasa przecina granicę regionu” to komunikat, nie brak wyniku.
class RoutingException implements Exception {
  RoutingException(this.kind, this.message, {this.details});

  final RoutingErrorKind kind;
  final String message;
  final Object? details;

  @override
  String toString() => 'RoutingException(${kind.name}): $message';
}

enum RoutingErrorKind {
  /// Punkt poza pobranym regionem — trzeba dociągnąć sąsiedni.
  pointOutOfBounds,

  /// Punktu nie da się przypiąć do żadnej drogi (środek jeziora, teren zamknięty).
  pointNotFound,

  /// Silnik nie znalazł połączenia (wyspa, most zamknięty profilem).
  noConnection,
  network,
  server,
  cancelled,
  unknown,
}
