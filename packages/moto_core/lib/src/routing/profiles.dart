import 'dart:convert';
import 'dart:math' as math;

/// Profil trasy = plik z `profiles/` + dwa suwaki z UI.
///
/// Pliki JSON są jedynym źródłem prawdy (ten sam katalog czyta serwer
/// i walidator w CI). Aplikacja ich nie kopiuje — wczytuje jako asset
/// i modyfikuje w locie zgodnie z ustawieniem suwaków.
class RouteProfile {
  RouteProfile({
    required this.id,
    required this.label,
    required this.baseModel,
    this.warning,
  });

  /// Parsuje zawartość pliku `profiles/<id>.json`.
  factory RouteProfile.fromJsonString(String id, String source, {String? label}) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, Object?>) {
      throw FormatException('profil $id: oczekiwano obiektu JSON');
    }
    return RouteProfile(
      id: id,
      label: label ?? _defaultLabels[id] ?? id,
      baseModel: decoded,
      warning: _warnings[id],
    );
  }

  final String id;
  final String label;

  /// Surowy custom model z pliku, razem z `_comment`.
  final Map<String, Object?> baseModel;

  /// Ostrzeżenie pokazywane przed użyciem (szutry nie są dla każdej maszyny).
  final String? warning;

  static const _defaultLabels = {
    'direct': 'Szybki dojazd',
    'backroads': 'Boczne drogi',
    'curvy': 'Maksimum zakrętów',
    'curvy_hills': 'Serpentyny górskie',
    'gravel': 'Szutry',
  };

  static const _warnings = {
    'gravel': 'Trasa poprowadzi po nawierzchni nieutwardzonej. '
        'Nie każdy motocykl i nie każda opona to udźwignie.',
  };

  String get comment => (baseModel['_comment'] as String?) ?? '';

  double get baseDistanceInfluence =>
      (baseModel['distance_influence'] as num?)?.toDouble() ?? 40;

  /// Custom model gotowy do wysłania do GraphHoppera.
  ///
  /// `_comment` wylatuje — GraphHopper odrzuca nieznane klucze najwyższego
  /// poziomu i cała trasa kończy się błędem 400.
  Map<String, Object?> customModel(ProfileTuning tuning) {
    final out = <String, Object?>{};
    for (final entry in baseModel.entries) {
      if (entry.key == '_comment') continue;
      out[entry.key] = entry.value;
    }
    out['distance_influence'] = tuning.distanceInfluenceFor(baseDistanceInfluence);

    final priority = baseModel['priority'];
    if (priority is List) {
      out['priority'] = [
        for (final st in priority)
          if (st is Map<String, Object?>) tuning.applyToStatement(st) else st,
      ];
    }
    return out;
  }
}

/// Pozycje dwóch suwaków z UI. Oba w zakresie 0..1, 0.5 = ustawienie
/// autorskie profilu (czyli dokładnie to, co jest w pliku JSON).
class ProfileTuning {
  const ProfileTuning({this.curviness = 0.5, this.detourTolerance = 0.5})
      : assert(curviness >= 0 && curviness <= 1),
        assert(detourTolerance >= 0 && detourTolerance <= 1);

  static const neutral = ProfileTuning();

  /// „Agresywność krętości”. Wyżej = mocniej karze drogi proste.
  final double curviness;

  /// „Akceptowane nadłożenie”. Wyżej = zgoda na dłuższą trasę.
  final double detourTolerance;

  /// Suwak nadłożenia steruje `distance_influence` wykładniczo, żeby
  /// krańce skali dawały wyraźnie inną trasę, a środek nie ruszał profilu.
  ///
  /// t=0.5 → wartość z pliku, t=0 → ×2.5 (skróty), t=1 → ×0.4 (objazdy).
  double distanceInfluenceFor(double base) {
    final factor = math.pow(2.5, (0.5 - detourTolerance) * 2).toDouble();
    return (base * factor).clamp(1.0, 200.0);
  }

  /// Reguły dotyczące krętości podnosimy do potęgi: mnożniki są w (0,1],
  /// więc gamma > 1 pogłębia karę za prostą drogę, a gamma < 1 ją łagodzi.
  /// Reguł niezwiązanych z krętością nie ruszamy — zakaz autostrady ma
  /// zostać zakazem niezależnie od pozycji suwaka.
  Map<String, Object?> applyToStatement(Map<String, Object?> statement) {
    final condition = (statement['if'] ?? statement['else_if']) as String?;
    if (condition == null || !condition.contains('curvature')) return statement;

    final raw = statement['multiply_by'];
    final value = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (value == null || value <= 0 || value >= 1) return statement;

    final gamma = math.pow(2.0, (curviness - 0.5) * 2).toDouble();
    final scaled = math.pow(value, gamma).toDouble().clamp(0.001, 1.0);
    return {
      ...statement,
      'multiply_by': scaled.toStringAsFixed(4),
    };
  }
}
