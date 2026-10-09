import 'dart:convert';

import '../geo.dart';
import '../models.dart';
import '../polyline.dart';
import '../routing/profiles.dart';

/// Trasa podana dalej linkiem.
///
/// Link przenosi **plan, nie geometrię**: punkty, profil, pozycje suwaków
/// i zakazy. Odbiorca przelicza go na swojej instancji i swoim grafie —
/// dzięki temu link waży kilkaset bajtów zamiast kilkudziesięciu kilobajtów
/// i nie starzeje się razem z danymi, po których trasa biegła.
///
/// Ładunek siedzi we **fragmencie** (`#`), a nie w zapytaniu. Fragment
/// nigdy nie wychodzi poza przeglądarkę: nie trafia do logów serwera, na
/// który link wskazuje, ani do nagłówka `Referer`. Projekt bez kont
/// i bez telemetrii nie powinien mieć czyjejś trasy w cudzym access logu.
class SharedPlan {
  const SharedPlan({
    required this.waypoints,
    this.profileId,
    this.tuning = ProfileTuning.neutral,
    this.avoid = const [],
    this.name,
    this.loopDistanceM,
  });

  /// Punkty w kolejności jazdy. Dla pętli: start, kotwice, meta.
  final List<LatLng> waypoints;
  final String? profileId;
  final ProfileTuning tuning;

  /// Tokeny zakazów (`motorways`, `main_roads`, `unpaved`, `ferries`).
  /// Świadomie napisy, a nie typ z UI — rdzeń nie zna panelu „Unikaj”.
  final List<String> avoid;
  final String? name;

  /// Zadany dystans pętli. Obecny wtedy i tylko wtedy, gdy plan powstał
  /// z generatora pętli — odbiorca ma wiedzieć, że to pętla, a nie trasa
  /// z A do B, która przypadkiem wraca w to samo miejsce.
  final int? loopDistanceM;

  bool get isLoop => loopDistanceM != null;

  static const scheme = 'motoazymut';
  static const _version = 1;

  /// Domyślny adres: własny schemat aplikacji. Działa bez sieci i bez
  /// jakiegokolwiek serwera — link można podać przez Bluetooth w garażu.
  static final Uri appUri = Uri(scheme: scheme, host: 'plan');

  /// Buduje link. [base] pozwala wskazać instancję (`https://…/plan`),
  /// żeby link otworzył się też u kogoś, kto aplikacji jeszcze nie ma.
  Uri toUri({Uri? base}) =>
      (base ?? appUri).replace(fragment: encodePayload());

  String encodePayload() {
    final fields = <String>[
      '$_version',
      profileId ?? '',
      '${(tuning.curviness * 100).round()}',
      '${(tuning.detourTolerance * 100).round()}',
      avoid.join(','),
      loopDistanceM?.toString() ?? '',
      Uri.encodeComponent(name ?? ''),
      Polyline.encode(waypoints),
    ];
    return base64Url.encode(utf8.encode(fields.join(';'))).replaceAll('=', '');
  }

  /// [text] może być samym linkiem, ładunkiem albo zdaniem, w którym link
  /// siedzi — komunikatory lubią dokleić „Zobacz trasę:”.
  static SharedPlan? tryParse(String text) {
    try {
      return parse(text);
    } on FormatException {
      return null;
    }
  }

  static SharedPlan parse(String text) {
    final payload = _extractPayload(text);
    if (payload == null) {
      throw const FormatException('To nie jest link z trasą.');
    }

    final String decoded;
    try {
      decoded = utf8.decode(base64Url.decode(_pad(payload)));
    } on Object catch (_) {
      throw const FormatException('Link jest uszkodzony — brakuje w nim znaków.');
    }

    final fields = decoded.split(';');
    if (fields.length < 8) {
      throw const FormatException('Link jest niekompletny.');
    }
    final version = int.tryParse(fields[0]);
    if (version == null) {
      throw const FormatException('Link jest uszkodzony.');
    }
    if (version > _version) {
      throw FormatException(
        'Link pochodzi z nowszej wersji aplikacji (format $version).',
      );
    }

    final points = _points(fields[7]);
    if (points.length < 2) {
      throw const FormatException('W linku nie ma pełnej trasy.');
    }

    return SharedPlan(
      waypoints: points,
      profileId: fields[1].isEmpty ? null : fields[1],
      tuning: ProfileTuning(
        curviness: _slider(fields[2]),
        detourTolerance: _slider(fields[3]),
      ),
      avoid: fields[4].isEmpty ? const [] : fields[4].split(','),
      loopDistanceM: int.tryParse(fields[5]),
      name: fields[6].isEmpty ? null : _decodeName(fields[6]),
    );
  }

  /// Punkty trasy gotowe dla planera: pierwszy to start, ostatni meta.
  List<Waypoint> toWaypoints() => [
        for (var i = 0; i < waypoints.length; i++)
          Waypoint(
            waypoints[i],
            kind: i == 0
                ? WaypointKind.start
                : (i == waypoints.length - 1
                    ? WaypointKind.finish
                    : WaypointKind.via),
          ),
      ];

  static String? _extractPayload(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final match = RegExp(r'[A-Za-z][A-Za-z0-9+.\-]*://\S*#(\S+)').firstMatch(trimmed);
    if (match != null) return match.group(1);

    // Sam ładunek, wklejony bez adresu.
    if (RegExp(r'^[A-Za-z0-9_\-]+$').hasMatch(trimmed)) return trimmed;
    return null;
  }

  static String _pad(String value) {
    final rest = value.length % 4;
    return rest == 0 ? value : value + '=' * (4 - rest);
  }

  static double _slider(String raw) =>
      ((int.tryParse(raw) ?? 50) / 100).clamp(0.0, 1.0);

  static String _decodeName(String raw) {
    try {
      return Uri.decodeComponent(raw);
    } on Object catch (_) {
      return raw;
    }
  }

  /// Punkty kodujemy tą samą polilinią, co geometria trasy — 5 miejsc po
  /// przecinku to ~1 m, czyli dokładniej niż da się wskazać palcem.
  /// Uszkodzony ciąg leci [FormatException] z dekodera i wraca do UI jako
  /// „link jest uszkodzony”, a nie jako trasa z brakującym punktem.
  static List<LatLng> _points(String encoded) => Polyline.decode(encoded);
}
