import 'dart:convert';
import 'dart:math' as math;

import '../profiles.dart';

/// Profil dla silnika działającego **na telefonie** — odpowiednik pliku
/// z `profiles/`, ale dla Valhalli.
///
/// To nie jest tłumaczenie, tylko przybliżenie, i tak trzeba je czytać.
/// Valhalla nie ma encoded value `curvature` ani języka kosztów: costing
/// `motorcycle` daje kilka pokręteł i tyle. Krętość — czyli to, po co ta
/// aplikacja istnieje — bierze się gdzie indziej: z bazy korytarzy,
/// wstrzykiwanej jako punkty pośrednie (patrz `CorridorRouteShaper`).
///
/// Dlatego [corridors] jest tu równie ważne co [costingOptions], a każdy
/// profil musi powiedzieć w [difference], czym jego trasa różni się od tej
/// z instancji.
class OfflineProfile {
  const OfflineProfile({
    required this.id,
    required this.costing,
    required this.baseCostingOptions,
    required this.baseCorridors,
    required this.difference,
    this.degradedTo,
  });

  factory OfflineProfile.fromJsonString(String id, String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, Object?>) {
      throw FormatException('Profil offline $id nie jest obiektem JSON.');
    }
    final options = decoded['costing_options'];
    final corridors = decoded['corridors'];
    return OfflineProfile(
      id: id,
      costing: decoded['costing'] as String? ?? 'motorcycle',
      baseCostingOptions: {
        if (options is Map)
          for (final e in options.entries)
            '${e.key}': (e.value as num).toDouble(),
      },
      baseCorridors: CorridorShaping.fromJson(corridors),
      difference: decoded['difference'] as String? ?? '',
      degradedTo: decoded['degraded_to'] as String?,
    );
  }

  /// Ten sam identyfikator co profil z `profiles/` — walidator w CI pilnuje,
  /// żeby każdy miał parę w obie strony.
  final String id;

  /// Model kosztu Valhalli. Dziś zawsze `motorcycle`.
  final String costing;

  /// Pokrętła prosto z pliku, przed ruszeniem suwakami.
  final Map<String, double> baseCostingOptions;

  /// Ustawienia wstrzykiwania korytarzy, przed ruszeniem suwakami.
  final CorridorShaping baseCorridors;

  /// Zdanie do UI: czym trasa z telefonu różni się od tej z instancji.
  /// Puste nie przejdzie przez `scripts/validate_offline_profiles.py`.
  final String difference;

  /// Profil, którego używamy zamiast tego, gdy offline nie ma czym go
  /// obsłużyć. Dziś jedyny przypadek to `curvy_hills` → `curvy`: Valhalla
  /// nie zna nachyleń, a korytarze nie mają wysokości.
  final String? degradedTo;

  bool get isDegraded => degradedTo != null;

  /// Pokrętła po uwzględnieniu suwaków z UI.
  ///
  /// Valhalla **nie ma odpowiednika `distance_influence`**, więc suwaki
  /// działają inaczej niż online i trzeba to wiedzieć, czytając kalibrację:
  ///
  /// - „agresywność krętości” podnosi pokrętła do potęgi gamma — tą samą
  ///   sztuczką co [ProfileTuning.applyToStatement], żeby krańce skali
  ///   dawały wyraźnie inną trasę, a środek nie ruszał profilu. Właściwym
  ///   nośnikiem krętości są jednak korytarze, patrz [corridors];
  /// - „akceptowane nadłożenie” poniżej 0.15 włącza `shortest` — to jedyne,
  ///   czym Valhalla potrafi odpowiedzieć na „chcę najkrótszą sensowną”.
  Map<String, Object?> costingOptions(ProfileTuning tuning) {
    final gamma = _gamma(tuning.curviness);
    final out = <String, Object?>{};
    for (final entry in baseCostingOptions.entries) {
      out[entry.key] = switch (entry.key) {
        // Wyżej = mocniej uciekaj od dróg głównych.
        'use_highways' => _pow(entry.value, gamma),
        // Wyżej = chętniej w boczne i gruntowe.
        'use_trails' => _pow(entry.value, 1 / gamma),
        // Reszta (opłaty, nawierzchnia, sufit prędkości) to decyzje
        // niezwiązane z krętością — suwak nie ma prawa ich ruszać.
        _ => entry.value,
      };
    }
    if (wantsShortest(tuning)) out['shortest'] = true;
    return out;
  }

  /// Czy suwak nadłożenia stoi tak nisko, że użytkownik prosi wprost
  /// o najkrótszą trasę. Wtedy korytarzy nie wstrzykujemy w ogóle —
  /// nadkładanie drogi za zakrętami byłoby dokładnie tym, czego odmówił.
  static bool wantsShortest(ProfileTuning tuning) =>
      tuning.detourTolerance < 0.15;

  /// Ustawienia korytarzy po uwzględnieniu suwaków.
  ///
  /// To jest **właściwy nośnik krętości offline**: gęstsze próbkowanie
  /// i ostrzejszy próg krzywizny dają więcej zakrętów, bo pokrętła Valhalli
  /// nie mają czym.
  CorridorShaping corridors(ProfileTuning tuning) {
    if (!baseCorridors.enabled || wantsShortest(tuning)) {
      return baseCorridors.disabled();
    }
    final gamma = _gamma(tuning.curviness);
    return baseCorridors.copyWith(
      // Wyższa krętość = gęściej po korytarzach.
      spacingM: (baseCorridors.spacingM / gamma).clamp(1000.0, 200000.0),
      // Wyższa krętość = tylko naprawdę kręte korytarze.
      maxCurvature: _lerp(0.95, 0.84, tuning.curviness),
      // Większe nadłożenie = szukamy dalej od linii prostej.
      radiusM: (baseCorridors.radiusM *
              math.pow(2.0, (tuning.detourTolerance - 0.5) * 2))
          .clamp(1000.0, _maxRadiusM),
    );
  }

  /// Sufit promienia z `scripts/corridor_server.py`. Ta sama liczba po obu
  /// stronach, żeby to samo zapytanie dawało to samo.
  static const _maxRadiusM = 50000.0;

  /// t=0.5 → 1.0 (wartość z pliku), t=0 → 0.5, t=1 → 2.0.
  static double _gamma(double curviness) =>
      math.pow(2.0, (curviness - 0.5) * 2).toDouble();

  static double _pow(double value, double gamma) {
    if (value <= 0) return 0;
    if (value >= 1) return 1;
    return math.pow(value, gamma).toDouble().clamp(0.0, 1.0);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

/// Jak gęsto i jak daleko szukać krętych korytarzy między punktami trasy.
class CorridorShaping {
  const CorridorShaping({
    required this.enabled,
    required this.spacingM,
    required this.radiusM,
    required this.maxCurvature,
    required this.maxVia,
    this.surfaces,
  });

  factory CorridorShaping.fromJson(Object? raw) {
    if (raw is! Map) return const CorridorShaping.off();
    final surfaces = raw['surfaces'];
    return CorridorShaping(
      enabled: raw['enabled'] == true,
      spacingM: (raw['spacing_m'] as num?)?.toDouble() ?? 0,
      radiusM: (raw['radius_m'] as num?)?.toDouble() ?? 0,
      maxCurvature: (raw['max_curvature'] as num?)?.toDouble() ?? 0.92,
      maxVia: (raw['max_via'] as num?)?.toInt() ?? 0,
      surfaces: surfaces is List
          ? {for (final s in surfaces) '$s'}
          : null,
    );
  }

  const CorridorShaping.off()
      : enabled = false,
        spacingM = 0,
        radiusM = 0,
        maxCurvature = 0.92,
        maxVia = 0,
        surfaces = null;

  /// `false` dla profili, które z założenia nie kluczą (`direct`).
  final bool enabled;

  /// Co ile metrów odcinka szukać korytarza.
  final double spacingM;

  /// Promień szukania wokół próbki.
  final double radiusM;

  /// Próg krzywizny; niżej = tylko naprawdę kręte.
  final double maxCurvature;

  /// Sufit wstrzykniętych punktów na całe zapytanie.
  final int maxVia;

  /// Dopuszczalne nawierzchnie; `null` = dowolna.
  final Set<String>? surfaces;

  CorridorShaping disabled() => CorridorShaping(
        enabled: false,
        spacingM: spacingM,
        radiusM: radiusM,
        maxCurvature: maxCurvature,
        maxVia: 0,
        surfaces: surfaces,
      );

  CorridorShaping copyWith({
    bool? enabled,
    double? spacingM,
    double? radiusM,
    double? maxCurvature,
    int? maxVia,
  }) =>
      CorridorShaping(
        enabled: enabled ?? this.enabled,
        spacingM: spacingM ?? this.spacingM,
        radiusM: radiusM ?? this.radiusM,
        maxCurvature: maxCurvature ?? this.maxCurvature,
        maxVia: maxVia ?? this.maxVia,
        surfaces: surfaces,
      );
}
