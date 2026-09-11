import 'package:moto_core/moto_core.dart' as core;

import '../data/instance_config.dart';
import 'phrases.dart';

/// Polskie zapowiedzi nawigacji.
///
/// GraphHopper potrafi zwracać teksty w `locale=pl`, ale są tłumaczone
/// dosłownie i brzmią jak instrukcja obsługi pralki. Do czytania na głos
/// przy 90 km/h potrzeba czegoś krótszego i z właściwą odmianą.
class PlManeuverPhrases extends ManeuverPhrases {
  const PlManeuverPhrases();

  @override
  String get offRoute => 'Zjechałeś z trasy';

  @override
  String get arrived => 'Jesteś na miejscu';

  @override
  String maneuver(core.Instruction instruction) {
    final street = instruction.streetName;
    final hasStreet = street != null && street.trim().isNotEmpty;

    final base = switch (instruction.sign) {
      core.ManeuverSign.sharpLeft => 'ostro w lewo',
      core.ManeuverSign.left => 'w lewo',
      core.ManeuverSign.slightLeft => 'lekko w lewo',
      core.ManeuverSign.straight => 'prosto',
      core.ManeuverSign.slightRight => 'lekko w prawo',
      core.ManeuverSign.right => 'w prawo',
      core.ManeuverSign.sharpRight => 'ostro w prawo',
      core.ManeuverSign.keepLeft => 'trzymaj się lewej',
      core.ManeuverSign.keepRight => 'trzymaj się prawej',
      core.ManeuverSign.uturn => 'zawróć',
      core.ManeuverSign.finish => 'jesteś na miejscu',
      core.ManeuverSign.via => 'punkt pośredni',
      core.ManeuverSign.roundabout => _roundabout(instruction.exitNumber),
      _ => instruction.text.isEmpty ? 'jedź dalej' : instruction.text,
    };

    // Nazwa ulicy przy skręcie pomaga, przy „jesteś na miejscu” przeszkadza.
    if (!hasStreet ||
        instruction.sign == core.ManeuverSign.finish ||
        instruction.sign == core.ManeuverSign.via) {
      return base;
    }
    if (instruction.sign == core.ManeuverSign.straight) return '$base drogą $street';
    if (instruction.sign == core.ManeuverSign.roundabout) return '$base, w $street';
    return '$base w $street';
  }

  String _roundabout(int? exit) {
    if (exit == null || exit <= 0) return 'na rondzie zjedź';
    return 'na rondzie $exit. zjazd';
  }

  @override
  String maneuverAhead(core.Instruction instruction, double distanceM) {
    final what = maneuver(instruction);
    if (distanceM < 30) {
      return instruction.sign == core.ManeuverSign.finish ? what : 'teraz $what';
    }
    return 'za ${distance(distanceM)} $what';
  }

  /// Odległość zaokrąglona tak, jak mówi człowiek, z polską odmianą.
  ///
  /// Kierowca i tak nie odróżni 280 od 300 metrów, a „za dwieście
  /// osiemdziesiąt siedem metrów” brzmi jak nawigacja z 2008 roku.
  @override
  String distance(double meters) {
    if (meters >= 1000) {
      final km = meters / 1000;
      if (km >= 10) {
        return '${km.round()} ${_plural(km.round(), 'kilometr', 'kilometry', 'kilometrów')}';
      }
      final rounded = (km * 2).round() / 2; // co pół kilometra
      if (rounded == rounded.roundToDouble()) {
        final v = rounded.round();
        return '$v ${_plural(v, 'kilometr', 'kilometry', 'kilometrów')}';
      }
      return '${rounded.toStringAsFixed(1).replaceAll('.', ',')} kilometra';
    }
    final step = meters >= 300 ? 100.0 : (meters >= 100 ? 50.0 : 10.0);
    final v = (meters / step).round() * step;
    final rounded = v.round();
    return '$rounded ${_plural(rounded, 'metr', 'metry', 'metrów')}';
  }

  /// Polska odmiana przez liczbę: 1 metr, 2–4 metry, 5+ metrów,
  /// ale 12–14 metrów i 22 metry.
  ///
  /// To są kategorie CLDR `one` / `few` / `many`. ICU umie je samo, ale te
  /// zdania i tak nie mieszczą się w ARB przez rząd przyimka (patrz
  /// [ManeuverPhrases]), więc odmiana zostaje tutaj, obok reszty gramatyki.
  static String _plural(int n, String one, String few, String many) {
    final abs = n.abs();
    if (abs == 1) return one;
    final last = abs % 10;
    final lastTwo = abs % 100;
    if (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14)) return few;
    return many;
  }
}

/// Polskie nazwy i zapowiedzi ostrzeżeń.
class PlHazardPhrases extends HazardPhrases {
  const PlHazardPhrases();

  @override
  String label(core.HazardKind kind) => switch (kind) {
        core.HazardKind.speedCamera => 'Fotoradar',
        core.HazardKind.sectionControl => 'Odcinkowy pomiar prędkości',
        core.HazardKind.redLight => 'Kontrola czerwonego światła',
        core.HazardKind.levelCrossing => 'Przejazd kolejowy',
        core.HazardKind.sharpCurve => 'Ostry zakręt',
        core.HazardKind.dangerousJunction => 'Niebezpieczne skrzyżowanie',
        core.HazardKind.animalCrossing => 'Przejście dla zwierząt',
        core.HazardKind.looseGravel => 'Luźny żwir',
        core.HazardKind.slippery => 'Śliska nawierzchnia',
        core.HazardKind.unknown => 'Uwaga',
      };

  /// „Za 400 metrów fotoradar, ograniczenie 70”.
  ///
  /// Odległość idzie na początek, bo to ona decyduje, czy hamować teraz,
  /// czy dopiero za chwilę.
  @override
  String hazardAhead(core.Hazard hazard, double distanceM) {
    const maneuvers = PlManeuverPhrases();
    final base = 'Za ${maneuvers.distance(distanceM)} '
        '${label(hazard.kind).toLowerCase()}';
    if (hazard.kind == core.HazardKind.sectionControl && hazard.lengthM != null) {
      final km = (hazard.lengthM! / 1000).toStringAsFixed(1);
      return '$base, $km kilometra';
    }
    if (hazard.maxspeedKmh != null) {
      return '$base, ograniczenie ${hazard.maxspeedKmh}';
    }
    return base;
  }
}

/// Komplet polskich zdań.
const plPhrases = Phrases(
  maneuvers: PlManeuverPhrases(),
  hazards: PlHazardPhrases(),
);

/// Polskie zdania dla stanu grupy i pokrycia regionami.
///
/// Osobno od nawigacji, bo to teksty **na ekran**, nie do wypowiedzenia —
/// ale z tego samego powodu zostają w Darcie: „odpadł” niesie rodzaj
/// gramatyczny, którego ICU nie odmieni.
abstract final class PlStatusPhrases {
  /// „Ktoś odpadł od grupy — 1,2 km za tobą”.
  static String groupAlert(core.GroupAlert alert) => switch (alert.kind) {
        core.GroupAlertKind.dropped =>
          '${alert.who} odpadł od grupy — ${_km(alert.distanceM)} za tobą',
        core.GroupAlertKind.stopped => '${alert.who} stoi od ${_min(alert.forS)}',
        core.GroupAlertKind.silent =>
          '${alert.who} nie daje znaku życia od ${_min(alert.forS)}',
      };

  /// Ostrzeżenie o trasie wychodzącej poza pobrane regiony. `null`, gdy
  /// wszystko się mieści.
  static String? coverage(core.CoverageResult result) {
    if (result.covered) return null;
    if (result.usedRegions.isEmpty) {
      return 'Ta trasa leży poza pobranymi regionami. '
          'Pobierz region obejmujący ten obszar.';
    }
    final names = result.usedRegions.map((r) => r.name).join(', ');
    return 'Trasa wychodzi poza pobrane regiony ($names). '
        'Pobierz sąsiedni region, żeby jechać dalej bez zasięgu.';
  }

  static String _km(double? m) {
    if (m == null) return 'daleko';
    if (m < 1000) return '${(m / 100).round() * 100} m';
    return '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  static String _min(int? s) {
    if (s == null) return 'dłuższej chwili';
    final minutes = s ~/ 60;
    if (minutes < 1) return 'chwili';
    // Polska odmiana: 1 minuty, 2-4 minut... kolokwialnie „od 2 minut”.
    return minutes == 1 ? 'minuty' : '$minutes minut';
  }

  /// Copy pod tytułem ekranu grupy — referencyjny stos z repozytorium.
  static const groupPrivacyReference =
      'Pozycje są widoczne tylko przez czas wyjazdu. '
      'Nic nie jest nigdzie zapisywane, nie ma kont i nie ma historii.';

  /// Copy pod tytułem ekranu grupy — instancja wpisana z linku / publiczna.
  static const groupPrivacyOperator =
      'Pozycje są widoczne tylko przez czas wyjazdu. '
      'Ta instancja deklaruje, że nie przechowuje danych. '
      'Operator widzi Twoje zapytania i pozycję w trakcie jazdy. '
      'Nie ma kont ani historii.';

  static String groupPrivacySubtitle(PrivacyModel model) => switch (model) {
        PrivacyModel.referenceEphemeral => groupPrivacyReference,
        PrivacyModel.operatorEphemeral => groupPrivacyOperator,
      };

  static String privacyModelLabel(PrivacyModel model) => switch (model) {
        PrivacyModel.referenceEphemeral =>
          'referencyjna (stos z repozytorium)',
        PrivacyModel.operatorEphemeral => 'operatora (publiczna instancja)',
      };

  static String apiVersionLine(int? serverVersion, int clientVersion) {
    final server = serverVersion?.toString() ?? 'brak';
    return 'Wersja API: $server (aplikacja: $clientVersion)';
  }

  static const instanceOlderThanApp =
      'Ta instancja jest starsza niż aplikacja — planowanie zdaniem nie zadziała.';

  static const appOlderThanInstance =
      'Ta instancja wymaga nowszej aplikacji — zaktualizuj, żeby korzystać ze wszystkich funkcji.';
}
