import '../geo.dart';
import '../models.dart';
import '../routing/valhalla/offline_profile.dart';
import 'corridor_source.dart';

/// Miejsce w zapytaniu do silnika: punkt użytkownika albo dorzucony korytarz.
class ShapedLocation {
  const ShapedLocation(this.position, {required this.through, this.name});

  final LatLng position;

  /// `true` = przejazd bez zatrzymania (Valhalla: `type: "through"`).
  ///
  /// Rozróżnienie nie jest kosmetyczne. Punkt użytkownika to przystanek:
  /// silnik ma prawo tam zawrócić i podzielić trasę na etapy. Korytarz
  /// dorzucony przez [CorridorRouteShaper] ma być tylko przewleczeniem
  /// trasy przez kręty odcinek — z „break” w środku nawigacja ogłaszałaby
  /// przyjazd do miejsca, o które nikt nie prosił.
  final bool through;

  /// Nazwa korytarza, jeśli to on. Trafia do zdania „przez: …” w UI.
  final String? name;
}

/// Wynik kształtowania trasy.
class ShapedRoute {
  const ShapedRoute({
    required this.locations,
    required this.corridorNames,
    required this.injected,
  });

  final List<ShapedLocation> locations;

  /// Nazwy korytarzy, przez które przewleczono trasę — do UI.
  final List<String> corridorNames;

  /// Ile punktów dorzucono. Zero przy włączonych korytarzach znaczy, że
  /// baza nic nie znalazła — i UI ma o tym powiedzieć, bo trasa będzie
  /// wyraźnie prostsza, niż profil obiecuje.
  final int injected;
}

/// Przewleka trasę przez kręte korytarze.
///
/// To jest odpowiedź na dziurę, której nie da się załatać w silniku:
/// Valhalla nie ma encoded value `curvature` ani języka kosztów, więc na
/// telefonie **nie ma czym** premiować zakrętów. Ale baza korytarzy i tak
/// jedzie na urządzenie (jest osobnym rodzajem pliku regionu), a to
/// dokładnie ten sygnał, którego silnikowi brakuje. Zamiast prosić silnik
/// o krętość, podajemy mu ją jako punkty pośrednie.
///
/// Ta sama operacja, którą [LoopPlanner] robi po okręgu — tylko wzdłuż
/// odcinka. Dlatego siedzi w rdzeniu, obok niego, i testuje się bez
/// Fluttera i bez bazy.
class CorridorRouteShaper {
  const CorridorRouteShaper({required this.source, this.lookupLimit = 20});

  final CorridorSource source;

  /// Ile korytarzy brać pod uwagę na jedną próbkę. Odsiew po nawierzchni
  /// i po już użytych idzie po stronie klienta, więc materiału musi być
  /// więcej niż jeden.
  final int lookupLimit;

  /// Margines postępu wzdłuż odcinka, w częściach jego długości.
  ///
  /// Bez tego dwa korytarze o niemal tym samym rzucie na odcinek dałyby
  /// trasę, która zawraca — a Valhalla z punktem `through` posłusznie to
  /// policzy i nikt nie zrozumie, skąd na mapie wzięła się pętelka.
  static const _minProgress = 0.02;

  /// Jak blisko punktu użytkownika korytarz przestaje być korytarzem.
  ///
  /// Pętla z [LoopPlanner] przychodzi tu z kotwicami, które **same są**
  /// środkami korytarzy. Shaper nie zna ich identyfikatorów (dostaje gołe
  /// współrzędne), więc bez tego progu wstrzyknąłby ten sam punkt drugi
  /// raz — raz jako przystanek użytkownika, raz jako `through`. W trasie
  /// widać wtedy zdublowany punkt i mikropętelkę wokół niego.
  static const _anchorGapM = 300.0;

  Future<ShapedRoute> shape(
    List<Waypoint> points,
    CorridorShaping config,
  ) async {
    final locations = <ShapedLocation>[];
    final names = <String>[];
    final used = <int>{};
    final anchors = [for (final w in points) w.position];
    var budget = config.maxVia;

    if (points.isNotEmpty) {
      locations.add(ShapedLocation(points.first.position, through: false));
    }

    for (var i = 1; i < points.length; i++) {
      final from = points[i - 1].position;
      final to = points[i].position;

      if (config.enabled && budget > 0) {
        final injected = await _shapeSegment(
          from: from,
          to: to,
          config: config,
          used: used,
          anchors: anchors,
          budget: budget,
        );
        for (final corridor in injected) {
          budget--;
          locations.add(ShapedLocation(
            corridor.mid,
            through: true,
            name: corridor.name,
          ));
          final name = corridor.name;
          if (name != null && name.isNotEmpty && !names.contains(name)) {
            names.add(name);
          }
        }
      }

      locations.add(ShapedLocation(to, through: false));
    }

    return ShapedRoute(
      locations: locations,
      corridorNames: names,
      injected: locations.where((l) => l.through).length,
    );
  }

  /// Korytarze do przewleczenia między dwoma punktami użytkownika.
  Future<List<Corridor>> _shapeSegment({
    required LatLng from,
    required LatLng to,
    required CorridorShaping config,
    required Set<int> used,
    required List<LatLng> anchors,
    required int budget,
  }) async {
    final length = haversine(from, to);
    // Krótki odcinek nie ma gdzie kluczyć — a wstrzyknięcie korytarza
    // oddalonego o promień szukania zrobiłoby z 5 km trasy 35 km.
    if (length < config.spacingM || config.spacingM <= 0) return const [];

    final samples = (length / config.spacingM).floor();
    if (samples < 1) return const [];

    final course = bearing(from, to);
    final step = length / (samples + 1);
    final out = <Corridor>[];
    var progress = 0.0;

    for (var i = 1; i <= samples && out.length < budget; i++) {
      final sample = destination(from, step * i, course);
      // Awaria jednej próbki jest cicha, jak w HttpCorridorSource: na jedną
      // trasę idzie kilkanaście pytań, więc wyjątek z jednego kosztowałby
      // całe planowanie. Bez korytarzy trasa nadal powstaje, tylko prostsza
      // — i UI mówi o tym wprost.
      List<Corridor> hits;
      try {
        hits = await source.near(
          sample,
          config.radiusM,
          limit: lookupLimit,
          maxCurvature: config.maxCurvature,
        );
      } on Object catch (_) {
        continue;
      }

      for (final corridor in hits) {
        if (used.contains(corridor.id)) continue;
        if (!_surfaceAllowed(corridor, config)) continue;
        if (_onAnchor(corridor.mid, anchors)) continue;

        // Postęp wzdłuż odcinka liczony rzutem środka korytarza. Musi
        // rosnąć, inaczej trasa cofa się po własnych śladach.
        final projected = closestOnSegment(corridor.mid, from, to);
        final t = haversine(from, projected) / length;
        if (t <= progress + _minProgress || t >= 1) continue;

        progress = t;
        used.add(corridor.id);
        out.add(corridor);
        break;
      }
    }
    return out;
  }

  /// Czy korytarz to w praktyce jeden z punktów użytkownika.
  static bool _onAnchor(LatLng mid, List<LatLng> anchors) {
    for (final anchor in anchors) {
      if (haversine(mid, anchor) < _anchorGapM) return true;
    }
    return false;
  }

  /// Filtr nawierzchni po stronie klienta, a nie nowy parametr
  /// w [CorridorSource.near]: argument w metodzie abstrakcyjnej wymusiłby
  /// zmianę w trzech implementacjach, w `scripts/corridor_server.py`
  /// i w każdej atrapie w testach — za drogo jak na jeden profil (`gravel`).
  static bool _surfaceAllowed(Corridor corridor, CorridorShaping config) {
    final allowed = config.surfaces;
    if (allowed == null || allowed.isEmpty) return true;
    final surface = corridor.surface;
    return surface != null && allowed.contains(surface);
  }
}
