import 'dart:convert';

import '../models.dart';
import 'ai_reason.dart';
import '../routing/routing_provider.dart';
import 'ai_provider.dart';

/// Awaria warstwy językowej. Osobny typ, bo UI ma ją pokazać inaczej niż
/// błąd routingu: trasa bez opisu jest nadal trasą, a prompt, którego model
/// nie zrozumiał, to nie jest zerwana sieć.
class AiException implements Exception {
  AiException(this.reason, {this.details});

  final AiReason reason;
  final Object? details;

  /// **Techniczne, do logu.** Zdanie dla użytkownika składa aplikacja
  /// z [reason] — nazwa typu nim nie jest.
  @override
  String toString() => 'AiException: ${reason.runtimeType}';
}

/// Klient dowolnego endpointu zgodnego z OpenAI (`/chat/completions`).
///
/// Konfigurowalny w całości: adres, model, opcjonalny klucz. Domyślnie
/// warstwa jest wyłączona. Instancja może wystawiać własne proxy
/// (`/ai` → litellm), a użytkownik może wskazać cokolwiek zgodnego —
/// łącznie z Ollamą we własnym LAN-ie.
///
/// Kontrakt jest wąski **strukturalnie**, nie promptem:
///
/// - [parseIntent] dostaje zdanie i oddaje pola. Nie ma w schemacie miejsca
///   na współrzędne, więc model nie ma jak ich wymyślić;
/// - [describeRoute] dostaje wyłącznie [RouteSummary] policzonej trasy.
///   Nie widzi promptu i nie ma czego zmyślić o trasie, której nie ma.
class OpenAiCompatibleProvider implements AiProvider {
  const OpenAiCompatibleProvider({
    required this.baseUrl,
    required this.transport,
    this.model = 'gpt-4o-mini',
    this.apiKey,
    this.knownProfiles = const ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel'],
    this.knownCategories = const [],
    this.language = 'polski',
  });

  /// Adres bazowy, np. `https://instancja/ai` albo `http://192.168.1.7:11434/v1`.
  final Uri baseUrl;
  final HttpTransport transport;
  final String model;

  /// Klucz. Opcjonalny — proxy instancji trzyma swój po swojej stronie,
  /// a Ollama w LAN-ie nie ma żadnego.
  final String? apiKey;

  /// Profile tej instancji. Model wybiera **z listy**, nie wymyśla nazwy.
  final List<String> knownProfiles;

  /// Kategorie POI, które ta instancja faktycznie ma (`/poi/categories`).
  /// Pusta lista = bez podpowiedzi; model poda swoje, a baza odsieje.
  final List<String> knownCategories;

  /// Język opisu trasy — nazwa języka tak, jak rozumie ją model (`polski`,
  /// `English`). Parametr, a nie tłumaczenie promptu: prompt jest
  /// instrukcją dla modelu, nie tekstem interfejsu, i dobrze działa
  /// w jednym brzmieniu niezależnie od tego, w czym model ma odpowiedzieć.
  final String language;

  @override
  bool get isEnabled => true;

  @override
  Future<TripIntent> parseIntent(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      throw AiException(const EmptyPrompt());
    }

    final content = await _chat(
      system: _intentSystemPrompt(),
      user: trimmed,
      schema: intentSchema,
      maxTokens: 400,
    );

    final decoded = _decodeJson(content);
    final intent = TripIntent.fromJson(decoded);
    // Profil spoza tej instancji jest gorszy niż jego brak: „gravel"
    // z cudzej listy wysłałby kogoś w pole.
    if (intent.profileId != null && !knownProfiles.contains(intent.profileId)) {
      return TripIntent(
        startQuery: intent.startQuery,
        maxKm: intent.maxKm,
        days: intent.days,
        poiTags: intent.poiTags,
        avoid: intent.avoid,
        roundTrip: intent.roundTrip,
      );
    }
    return intent;
  }

  @override
  Future<String> describeRoute(RouteSummary summary) async {
    final content = await _chat(
      system: 'Jesteś motocyklistą opisującym trasę koledze. Piszesz '
          'w języku: $language. Dwa–trzy zdania, bez marketingu i bez '
          'wykrzykników. '
          'Masz WYŁĄCZNIE dane policzonej trasy w JSON-ie. Nie dopisuj '
          'nazw miejsc, dróg ani atrakcji, których w nich nie ma — '
          'jeżeli czegoś nie wiesz, po prostu o tym nie pisz. '
          'Krętość: niższa liczba = więcej zakrętów.',
      user: jsonEncode(summary.toJson()),
      maxTokens: 300,
    );
    final text = content.trim();
    if (text.isEmpty) throw AiException(const NoDescription());
    return text;
  }

  String _intentSystemPrompt() => [
        'Zamieniasz opis wycieczki motocyklowej na pola formularza.',
        'NIE podajesz współrzędnych — od tego jest baza OpenStreetMap.',
        'Miejsce startu przepisz tak, jak je nazwał użytkownik (`start_place`).',
        'Profil wybierz z listy: ${knownProfiles.join(', ')}.',
        if (knownCategories.isNotEmpty)
          'Kategorie miejsc wybieraj z listy: ${knownCategories.join(', ')}.',
        'Czego nie ma w zdaniu, tego nie zgaduj — zostaw puste.',
      ].join(' ');

  /// Schemat odpowiedzi. Celowo **bez pola na współrzędne**: halucynacje
  /// eliminujemy tym, że model nie ma gdzie ich wpisać.
  static const Map<String, Object?> intentSchema = {
    'type': 'object',
    'additionalProperties': false,
    'properties': {
      'start_place': {
        'type': ['string', 'null'],
        'description': 'Nazwa miejsca startu, dosłownie ze zdania.',
      },
      'max_km': {'type': ['integer', 'null'], 'minimum': 10, 'maximum': 2000},
      'days': {'type': 'integer', 'minimum': 1, 'maximum': 14},
      'poi_tags': {
        'type': 'array',
        'items': {'type': 'string'},
      },
      'avoid': {
        'type': 'array',
        'items': {
          'type': 'string',
          'enum': ['motorways', 'main_roads', 'unpaved', 'ferries'],
        },
      },
      'profile': {'type': ['string', 'null']},
      'round_trip': {'type': 'boolean'},
    },
    'required': ['start_place', 'max_km', 'days', 'poi_tags', 'avoid', 'profile', 'round_trip'],
  };

  Future<String> _chat({
    required String system,
    required String user,
    Map<String, Object?>? schema,
    int maxTokens = 400,
  }) async {
    final body = <String, Object?>{
      'model': model,
      // Zero, bo to nie jest zadanie twórcze: to samo zdanie ma dawać ten
      // sam formularz, a opis trasy ma trzymać się liczb.
      'temperature': 0,
      'max_tokens': maxTokens,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
      if (schema != null)
        'response_format': {
          'type': 'json_schema',
          'json_schema': {
            'name': 'trip_intent',
            'strict': true,
            'schema': schema,
          },
        },
    };

    final HttpReply reply;
    try {
      reply = await transport.post(
        _endpoint,
        jsonEncode(body),
        headers: {
          'Content-Type': 'application/json',
          if (apiKey != null && apiKey!.isNotEmpty)
            'Authorization': 'Bearer $apiKey',
        },
      );
    } on Object catch (e) {
      throw AiException(const AiUnreachable(), details: e);
    }

    if (!reply.ok) {
      throw AiException(
        _reasonFor(reply),
        details: reply.body,
      );
    }

    final decoded = jsonDecode(reply.body);
    if (decoded is! Map) throw AiException(const MalformedAiResponse());
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      throw AiException(const MalformedAiResponse());
    }
    final message = (choices.first as Map)['message'];
    final content = message is Map ? message['content'] : null;
    if (content is! String) {
      throw AiException(const MalformedAiResponse());
    }
    return content;
  }

  /// `/chat/completions` doklejamy do adresu bazowego. Użytkownik podaje
  /// to, co ma na kartce od dostawcy (`…/v1`), a nie pełną ścieżkę.
  Uri get _endpoint {
    final path = baseUrl.path.endsWith('/')
        ? '${baseUrl.path}chat/completions'
        : '${baseUrl.path}/chat/completions';
    return baseUrl.replace(path: path);
  }

  static AiReason _reasonFor(HttpReply reply) {
    // Komunikat dostawcy bywa jedyną informacją, co jest nie tak
    // (zły model, brak klucza, wyczerpany limit) — szkoda go tracić.
    try {
      final decoded = jsonDecode(reply.body);
      final error = decoded is Map ? decoded['error'] : null;
      final message = error is Map ? error['message'] : error;
      if (message is String && message.trim().isNotEmpty) {
        return AiProviderMessage(message.trim());
      }
    } on Object catch (_) {
      // Ciało nie było JSON-em — zostaje sam kod.
    }
    return switch (reply.statusCode) {
      401 || 403 => const AiKeyRejected(),
      404 => const AiEndpointNotFound(),
      429 => const AiRateLimited(),
      _ => AiHttpError(reply.statusCode),
    };
  }

  /// Model bywa uczynny i owija JSON w ```json … ```. Strict schema tego
  /// zabrania, ale nie każdy dostawca go implementuje.
  static Map<String, Object?> _decodeJson(String content) {
    var text = content.trim();
    if (text.startsWith('```')) {
      text = text.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '');
      final end = text.lastIndexOf('```');
      if (end >= 0) text = text.substring(0, end);
    }
    try {
      final decoded = jsonDecode(text.trim());
      if (decoded is Map<String, Object?>) return decoded;
      if (decoded is Map) return decoded.cast<String, Object?>();
    } on FormatException catch (e) {
      throw AiException(const MalformedAiResponse(), details: e);
    }
    throw AiException(const MalformedAiResponse());
  }
}
