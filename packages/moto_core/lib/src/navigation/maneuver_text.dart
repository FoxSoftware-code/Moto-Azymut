import '../models.dart';

/// Zamiana manewru na zdanie po polsku.
///
/// GraphHopper potrafi zwracać teksty w `locale=pl`, ale są tłumaczone
/// dosłownie i brzmią jak instrukcja obsługi pralki. Do czytania na głos
/// przy 90 km/h potrzeba czegoś krótszego i z właściwą odmianą.
class ManeuverText {
  const ManeuverText();

  /// Kody znaków wg GraphHoppera.
  static const signSharpLeft = -3;
  static const signLeft = -2;
  static const signSlightLeft = -1;
  static const signContinue = 0;
  static const signSlightRight = 1;
  static const signRight = 2;
  static const signSharpRight = 3;
  static const signFinish = 4;
  static const signVia = 5;
  static const signRoundabout = 6;
  static const signKeepLeft = -7;
  static const signKeepRight = 7;
  static const signUturn = -98;

  /// Sam manewr, bez odległości: „w prawo w Kwiatową”.
  String maneuver(Instruction instruction) {
    final street = instruction.streetName;
    final hasStreet = street != null && street.trim().isNotEmpty;

    final base = switch (instruction.sign) {
      signSharpLeft => 'ostro w lewo',
      signLeft => 'w lewo',
      signSlightLeft => 'lekko w lewo',
      signContinue => 'prosto',
      signSlightRight => 'lekko w prawo',
      signRight => 'w prawo',
      signSharpRight => 'ostro w prawo',
      signKeepLeft => 'trzymaj się lewej',
      signKeepRight => 'trzymaj się prawej',
      signUturn => 'zawróć',
      signFinish => 'jesteś na miejscu',
      signVia => 'punkt pośredni',
      signRoundabout => _roundabout(instruction.exitNumber),
      _ => instruction.text.isEmpty ? 'jedź dalej' : instruction.text,
    };

    // Nazwa ulicy przy skręcie pomaga, przy „jesteś na miejscu” przeszkadza.
    if (!hasStreet || instruction.sign == signFinish || instruction.sign == signVia) {
      return base;
    }
    if (instruction.sign == signContinue) return '$base drogą $street';
    if (instruction.sign == signRoundabout) return '$base, w $street';
    return '$base w $street';
  }

  String _roundabout(int? exit) {
    if (exit == null || exit <= 0) return 'na rondzie zjedź';
    return 'na rondzie $exit. zjazd';
  }

  /// Pełna zapowiedź: „za 300 metrów w prawo w Kwiatową”.
  /// Przy zerowym dystansie zostaje samo „teraz …”.
  String announcement(Instruction instruction, double distanceM) {
    final what = maneuver(instruction);
    if (distanceM < 30) {
      return instruction.sign == signFinish ? what : 'teraz $what';
    }
    return 'za ${distance(distanceM)} $what';
  }

  /// Odległość zaokrąglona tak, jak mówi człowiek, z polską odmianą.
  ///
  /// Kierowca i tak nie odróżni 280 od 300 metrów, a „za dwieście
  /// osiemdziesiąt siedem metrów” brzmi jak nawigacja z 2008 roku.
  String distance(double meters) {
    if (meters >= 1000) {
      final km = meters / 1000;
      if (km >= 10) return '${km.round()} ${_plural(km.round(), 'kilometr', 'kilometry', 'kilometrów')}';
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
  static String _plural(int n, String one, String few, String many) {
    final abs = n.abs();
    if (abs == 1) return one;
    final last = abs % 10;
    final lastTwo = abs % 100;
    if (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14)) return few;
    return many;
  }
}
