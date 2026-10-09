import 'dart:convert';

import 'group_message.dart';

/// Zaproszenie do grupy podane linkiem.
///
/// Ta sama konstrukcja, co [SharedPlan] w `share/route_link.dart`, i z tych
/// samych powodów: ładunek siedzi we **fragmencie** (`#`), więc nie trafia
/// ani do logu serwera, ani do nagłówka `Referer`. Kto zna link, ten jest
/// w grupie — nieodgadywalny temat jest **jedyną** kontrolą dostępu i to
/// jest świadomy kompromis: rejestracja zabiłaby sens funkcji.
///
/// Link niesie też **moment wygaśnięcia**. Sesja grupowa jest krótka z
/// założenia (broker stoi z `persistence false`), a zaproszenie sprzed
/// miesiąca w cudzym komunikatorze nie ma prawa nikogo wpuścić na czyjś
/// dzisiejszy wyjazd.
class GroupInvite {
  const GroupInvite({
    required this.broker,
    required this.topicId,
    required this.expiresAt,
    this.name,
  });

  /// Adres brokera po WebSockecie — u nas `/mqtt` na tej samej instancji,
  /// co reszta zasobów. Jeden adres w ustawieniach, nie cztery porty.
  final Uri broker;

  /// Losowy identyfikator tematu. Środkowy segment `grupa/{uuid}/{rider}`.
  final String topicId;

  final DateTime expiresAt;
  final String? name;

  bool expiredAt(DateTime now) => !now.isBefore(expiresAt);

  /// Temat, na który publikuje dany uczestnik.
  String topicFor(String riderId) =>
      '${GroupMessage.topicRoot}/$topicId/${sanitizeRiderId(riderId)}';

  /// Temat do subskrypcji: wszyscy w tej grupie.
  String get topicFilter => '${GroupMessage.topicRoot}/$topicId/+';

  static const scheme = 'motoazymut';
  static const host = 'grupa';
  static const _version = 1;

  static final Uri appUri = Uri(scheme: scheme, host: host);

  Uri toUri({Uri? base}) => (base ?? appUri).replace(fragment: encodePayload());

  String encodePayload() {
    final fields = <String>[
      '$_version',
      topicId,
      broker.toString(),
      '${expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000}',
      Uri.encodeComponent(name ?? ''),
    ];
    return base64Url.encode(utf8.encode(fields.join(';'))).replaceAll('=', '');
  }

  static GroupInvite? tryParse(String text) {
    try {
      return parse(text);
    } on FormatException {
      return null;
    }
  }

  static GroupInvite parse(String text) {
    final payload = _extractPayload(text);
    if (payload == null) {
      throw const FormatException('To nie jest zaproszenie do grupy.');
    }

    final String decoded;
    try {
      decoded = utf8.decode(base64Url.decode(_pad(payload)));
    } on Object catch (_) {
      throw const FormatException(
        'Zaproszenie jest uszkodzone — brakuje w nim znaków.',
      );
    }

    final fields = decoded.split(';');
    if (fields.length < 5) {
      throw const FormatException('Zaproszenie jest niekompletne.');
    }
    final version = int.tryParse(fields[0]);
    if (version == null) {
      throw const FormatException('Zaproszenie jest uszkodzone.');
    }
    if (version > _version) {
      throw FormatException(
        'Zaproszenie pochodzi z nowszej wersji aplikacji (format $version).',
      );
    }

    final topicId = fields[1];
    if (topicId.isEmpty || topicId.contains('/')) {
      throw const FormatException('Zaproszenie nie wskazuje grupy.');
    }

    final broker = Uri.tryParse(fields[2]);
    if (broker == null || !broker.hasScheme) {
      throw const FormatException('Zaproszenie nie wskazuje brokera.');
    }
    // Cudzy link nie ma prawa wskazać aplikacji dowolnego adresu do gadania:
    // pozycja jest jedyną rzeczą, którą ta funkcja wysyła, i ma iść tam,
    // gdzie widać po adresie, że idzie.
    if (broker.scheme != 'ws' && broker.scheme != 'wss') {
      throw const FormatException(
        'Zaproszenie wskazuje brokera po innym protokole niż WebSocket.',
      );
    }

    final tst = int.tryParse(fields[3]);
    if (tst == null) {
      throw const FormatException('Zaproszenie nie ma terminu ważności.');
    }

    return GroupInvite(
      broker: broker,
      topicId: topicId,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(tst * 1000, isUtc: true),
      name: fields[4].isEmpty ? null : _decodeName(fields[4]),
    );
  }

  /// Identyfikator uczestnika w temacie MQTT. Znaki spoza zestawu wypadają:
  /// `/` rozbiłby temat, `+` i `#` to wieloznaczniki filtra.
  static String sanitizeRiderId(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    return cleaned.isEmpty ? 'rider' : cleaned.substring(0, cleaned.length.clamp(0, 24));
  }

  static String? _extractPayload(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final match =
        RegExp(r'[A-Za-z][A-Za-z0-9+.\-]*://\S*#(\S+)').firstMatch(trimmed);
    if (match != null) return match.group(1);

    if (RegExp(r'^[A-Za-z0-9_\-]+$').hasMatch(trimmed)) return trimmed;
    return null;
  }

  static String _pad(String value) {
    final rest = value.length % 4;
    return rest == 0 ? value : value + '=' * (4 - rest);
  }

  static String _decodeName(String raw) {
    try {
      return Uri.decodeComponent(raw);
    } on Object catch (_) {
      return raw;
    }
  }
}
