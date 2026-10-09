import 'dart:convert';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Transport z odpowiedziami z półki. Rejestruje żądania, bo połowa
/// kontraktu warstwy AI to **czego modelowi nie wysyłamy**.
class FakeTransport implements HttpTransport {
  FakeTransport(this.reply);

  HttpReply Function(Uri url, String body) reply;
  final List<(Uri, String)> posts = [];

  @override
  Future<HttpReply> post(Uri url, String body,
      {Map<String, String> headers = const {}}) async {
    posts.add((url, body));
    this.headers = headers;
    return reply(url, body);
  }

  Map<String, String> headers = const {};

  @override
  Future<HttpReply> get(Uri url, {Map<String, String> headers = const {}}) async =>
      throw UnimplementedError();
}

HttpReply _completion(String content) => HttpReply(
      200,
      jsonEncode({
        'choices': [
          {
            'message': {'role': 'assistant', 'content': content}
          }
        ]
      }),
    );

const _intentJson = '{"start_place":"Kielce","max_km":250,"days":1,'
    '"poi_tags":["zamek","widok"],"avoid":["motorways"],'
    '"profile":"curvy","round_trip":true}';

RouteProfile _profile(String id) => RouteProfile.fromJsonString(
    id, '{"_comment":"x","distance_influence":20,"priority":[]}');

class _StubRouting with DefaultRouteAlternatives implements RoutingProvider {
  List<Waypoint>? seen;

  @override
  bool get isOffline => false;

  @override
  bool get supportsRoundTrip => false;

  @override
  Future<Route> route(List<Waypoint> points, RouteProfile profile,
      {ProfileTuning tuning = ProfileTuning.neutral, List<BlockedArea> blockedAreas = const []}) async {
    seen = points;
    return Route(
      points: [for (final p in points) p.position],
      distanceM: 210000,
      durationS: 12600,
      profileId: profile.id,
    );
  }

  @override
  Future<List<Route>> roundTrip(LatLng start, int distanceM, RouteProfile profile,
          {ProfileTuning tuning = ProfileTuning.neutral, int? seed}) async =>
      throw UnimplementedError();
}

class _StubAi implements AiProvider {
  _StubAi({this.intent = const TripIntent(), this.description = 'Opis.'});

  final TripIntent intent;
  final String? description;
  RouteSummary? described;

  @override
  bool get isEnabled => true;

  @override
  Future<TripIntent> parseIntent(String prompt) async => intent;

  @override
  Future<String> describeRoute(RouteSummary summary) async {
    described = summary;
    if (description == null) throw AiException(const NoDescription());
    return description!;
  }
}

Poi _poi(int id, String category, String name, double lat, double lon) =>
    Poi(id: id, category: category, name: name, position: LatLng(lat, lon));

void main() {
  group('OpenAiCompatibleProvider', () {
    test('schemat nie ma pola na współrzędne — model nie ma gdzie ich wpisać',
        () {
      final props = (OpenAiCompatibleProvider.intentSchema['properties']
          as Map<String, Object?>);
      expect(props.keys, isNot(contains('lat')));
      expect(props.keys, isNot(contains('lon')));
      expect(props.keys, isNot(contains('coordinates')));
      expect(props.keys, contains('start_place'));
    });

    test('intencja wraca z pól, nie z prozy', () async {
      final transport = FakeTransport((_, __) => _completion(_intentJson));
      final ai = OpenAiCompatibleProvider(
        baseUrl: Uri.parse('https://instancja.test/ai'),
        transport: transport,
        model: 'lokalny',
      );

      final intent = await ai.parseIntent('Kręta pętla z Kielc na dziś, zamki');

      expect(intent.startQuery, 'Kielce');
      expect(intent.maxKm, 250);
      expect(intent.poiTags, ['zamek', 'widok']);
      expect(intent.avoid, ['motorways']);
      expect(intent.roundTrip, isTrue);
      expect(intent.profileId, 'curvy');
      expect(intent.start, isNull, reason: 'współrzędne nie pochodzą z modelu');
    });

    test('żądanie idzie na /chat/completions z wymuszonym schematem', () async {
      final transport = FakeTransport((_, __) => _completion(_intentJson));
      await OpenAiCompatibleProvider(
        baseUrl: Uri.parse('https://instancja.test/ai'),
        transport: transport,
        apiKey: 'sekret',
      ).parseIntent('cokolwiek');

      final (url, body) = transport.posts.single;
      expect(url.path, '/ai/chat/completions');
      final sent = jsonDecode(body) as Map<String, Object?>;
      expect(sent['temperature'], 0);
      expect((sent['response_format'] as Map)['type'], 'json_schema');
      expect(transport.headers['Authorization'], 'Bearer sekret');
    });

    test('adres z ukośnikiem na końcu nie robi podwójnego', () async {
      final transport = FakeTransport((_, __) => _completion(_intentJson));
      await OpenAiCompatibleProvider(
        baseUrl: Uri.parse('http://192.168.1.7:11434/v1/'),
        transport: transport,
      ).parseIntent('cokolwiek');

      expect(transport.posts.single.$1.path, '/v1/chat/completions');
    });

    test('bez klucza nie ma nagłówka z pustym kluczem', () async {
      final transport = FakeTransport((_, __) => _completion(_intentJson));
      await OpenAiCompatibleProvider(
        baseUrl: Uri.parse('http://ollama.lan/v1'),
        transport: transport,
      ).parseIntent('cokolwiek');

      expect(transport.headers.containsKey('Authorization'), isFalse);
    });

    test('profil spoza tej instancji jest odrzucany, nie podstawiany',
        () async {
      final transport = FakeTransport((_, __) => _completion(
          '{"start_place":null,"max_km":100,"days":1,"poi_tags":[],'
          '"avoid":[],"profile":"enduro_2030","round_trip":false}'));
      final intent = await OpenAiCompatibleProvider(
        baseUrl: Uri.parse('https://instancja.test/ai'),
        transport: transport,
        knownProfiles: const ['curvy', 'gravel'],
      ).parseIntent('cokolwiek');

      expect(intent.profileId, isNull);
      expect(intent.maxKm, 100, reason: 'reszta pól zostaje');
    });

    test('JSON owinięty w ``` też się czyta', () async {
      final transport =
          FakeTransport((_, __) => _completion('```json\n$_intentJson\n```'));
      final intent = await OpenAiCompatibleProvider(
        baseUrl: Uri.parse('https://instancja.test/ai'),
        transport: transport,
      ).parseIntent('cokolwiek');

      expect(intent.maxKm, 250);
    });

    test('opis dostaje wyłącznie liczby policzonej trasy', () async {
      final transport = FakeTransport((_, __) => _completion('Kręta i górska.'));
      final ai = OpenAiCompatibleProvider(
        baseUrl: Uri.parse('https://instancja.test/ai'),
        transport: transport,
      );

      final text = await ai.describeRoute(const RouteSummary(
        distanceM: 210000,
        durationS: 12600,
        curvature: 0.71,
        profileId: 'curvy',
      ));

      expect(text, 'Kręta i górska.');
      final sent = jsonDecode(transport.posts.single.$2) as Map<String, Object?>;
      final user = (sent['messages'] as List).last as Map;
      expect(user['content'], contains('210.0'));
      // Prompt użytkownika nie leci do opisu — model nie ma czego dopisać
      // ponad to, co policzył silnik.
      expect('${user['content']}', isNot(contains('zamki')));
    });

    test('język opisu idzie parametrem do promptu systemowego', () async {
      final transport = FakeTransport((_, __) => _completion('Curvy.'));
      await OpenAiCompatibleProvider(
        baseUrl: Uri.parse('https://instancja.test/ai'),
        transport: transport,
        language: 'English',
      ).describeRoute(const RouteSummary(
        distanceM: 100000,
        durationS: 7200,
        curvature: 0.8,
        profileId: 'curvy',
      ));

      final sent = jsonDecode(transport.posts.single.$2) as Map<String, Object?>;
      final system = (sent['messages'] as List).first as Map;
      expect('${system['content']}', contains('English'));
    });

    test('błąd dostawcy wraca komunikatem, nie kodem', () async {
      final transport = FakeTransport((_, __) => HttpReply(
          401, jsonEncode({'error': {'message': 'Invalid API key'}})));
      expect(
        () => OpenAiCompatibleProvider(
          baseUrl: Uri.parse('https://instancja.test/ai'),
          transport: transport,
        ).parseIntent('cokolwiek'),
        // Komunikat dostawcy przechodzi nietknięty — bywa jedyną informacją
        // o tym, co jest nie tak (zły model, brak klucza, wyczerpany limit).
        throwsA(isA<AiException>().having(
            (e) => (e.reason as AiProviderMessage).text,
            'reason.text',
            contains('Invalid API key'))),
      );
    });

    test('proza zamiast JSON-a to błąd warstwy AI, nie wywrotka', () async {
      final transport =
          FakeTransport((_, __) => _completion('Jasne! Polecam Bieszczady.'));
      expect(
        () => OpenAiCompatibleProvider(
          baseUrl: Uri.parse('https://instancja.test/ai'),
          transport: transport,
        ).parseIntent('cokolwiek'),
        throwsA(isA<AiException>()),
      );
    });
  });

  group('Tour', () {
    test('kolejność skraca trasę względem kolejności z bazy', () {
      const start = LatLng(50.0, 20.0);
      // Celowo zygzak: baza oddaje POI po odległości od startu, nie po drodze.
      final stops = [
        _poi(1, 'zamek', 'A', 50.0, 20.5),
        _poi(2, 'zamek', 'B', 50.0, 20.1),
        _poi(3, 'zamek', 'C', 50.0, 20.4),
        _poi(4, 'zamek', 'D', 50.0, 20.2),
      ];

      final ordered = Tour.order(start, stops, roundTrip: true);

      expect(
        Tour.length(start, ordered, roundTrip: true),
        lessThan(Tour.length(start, stops, roundTrip: true)),
      );
      expect(ordered.map((p) => p.name), ['B', 'D', 'C', 'A']);
    });

    test('pętla wraca do startu, więc liczy się też droga powrotna', () {
      const start = LatLng(50.0, 20.0);
      final stops = [
        _poi(1, 'widok', 'blisko', 50.0, 20.1),
        _poi(2, 'widok', 'daleko', 50.0, 20.6),
      ];

      expect(
        Tour.length(start, stops, roundTrip: true),
        greaterThan(Tour.length(start, stops)),
      );
    });

    test('jeden przystanek nie ma czego optymalizować', () {
      final one = [_poi(1, 'widok', 'A', 50.0, 20.1)];
      expect(Tour.order(const LatLng(50, 20), one), one);
    });
  });

  group('TripPlanner', () {
    final profiles = [_profile('curvy'), _profile('gravel')];

    TripPlanner planner({
      required _StubRouting routing,
      required _StubAi ai,
      List<Poi> poi = const [],
      Geocoder? geocoder,
    }) =>
        TripPlanner(
          ai: ai,
          poi: InMemoryPoiSource(poi),
          routing: routing,
          profiles: profiles,
          geocoder: geocoder,
        );

    test('trasa idzie przez POI z bazy, w kolejności z geometrii', () async {
      final routing = _StubRouting();
      final ai = _StubAi(
        intent: const TripIntent(
          maxKm: 200,
          poiTags: ['zamek'],
          roundTrip: true,
          profileId: 'curvy',
        ),
      );
      final plan = await planner(
        routing: routing,
        ai: ai,
        poi: [
          _poi(1, 'zamek', 'Daleki', 50.0, 20.35),
          _poi(2, 'zamek', 'Bliski', 50.0, 20.1),
          _poi(3, 'widok', 'Nie ten', 50.0, 20.2),
        ],
      ).plan('zamki', near: const LatLng(50.0, 20.0));

      expect(plan.stops.map((s) => s.name), ['Bliski', 'Daleki']);
      // Pętla: meta = start, i to dosłownie ten sam punkt.
      expect(routing.seen!.first.position.lat, 50.0);
      expect(routing.seen!.last.position, routing.seen!.first.position);
      expect(plan.route.description, 'Opis.');
    });

    test('opis powstaje z policzonej trasy, nie z zamiaru', () async {
      final ai = _StubAi(intent: const TripIntent(maxKm: 200, poiTags: ['zamek']));
      await planner(
        routing: _StubRouting(),
        ai: ai,
        poi: [_poi(1, 'zamek', 'Chęciny', 50.1, 20.1)],
      ).plan('cokolwiek', near: const LatLng(50.0, 20.0));

      expect(ai.described!.distanceM, 210000,
          reason: 'to liczba z silnika, nie z promptu');
      expect(ai.described!.viaNames, ['Chęciny']);
    });

    test('padnięty opis nie kasuje policzonej trasy', () async {
      final plan = await planner(
        routing: _StubRouting(),
        ai: _StubAi(
          intent: const TripIntent(maxKm: 200, poiTags: ['zamek']),
          description: null,
        ),
        poi: [_poi(1, 'zamek', 'Chęciny', 50.1, 20.1)],
      ).plan('cokolwiek', near: const LatLng(50.0, 20.0));

      expect(plan.route.distanceM, 210000);
      expect(plan.route.description, isNull);
      expect(plan.notes.single, isA<DescriptionUnavailable>());
    });

    test('brak zamówionej kategorii mówi wprost, zamiast podmieniać po cichu',
        () async {
      final plan = await planner(
        routing: _StubRouting(),
        ai: _StubAi(intent: const TripIntent(maxKm: 200, poiTags: ['wodospad'])),
        poi: [_poi(1, 'zamek', 'Chęciny', 50.1, 20.1)],
      ).plan('wodospady', near: const LatLng(50.0, 20.0));

            // Kategoria wraca w danych — zdanie („W tej okolicy nie ma nic
      // z kategorii: wodospad”) składa aplikacja.
      expect(plan.notes.first, isA<NoPoiOfKind>());
      expect((plan.notes.first as NoPoiOfKind).tags, contains('wodospad'));
      expect(plan.stops, isNotEmpty, reason: 'trasa i tak powstaje');
    });

    test('pusta okolica to komunikat, nie trasa donikąd', () async {
      expect(
        () => planner(
          routing: _StubRouting(),
          ai: _StubAi(intent: const TripIntent(maxKm: 200)),
        ).plan('cokolwiek', near: const LatLng(50.0, 20.0)),
        throwsA(isA<AiException>()),
      );
    });

    test('dwa POI obok siebie to jeden przystanek', () async {
      final plan = await planner(
        routing: _StubRouting(),
        ai: _StubAi(intent: const TripIntent(maxKm: 200, roundTrip: true)),
        poi: [
          _poi(1, 'zamek', 'Rynek', 50.100, 20.100),
          _poi(2, 'zamek', 'Rynek 2', 50.1005, 20.1005),
          _poi(3, 'zamek', 'Drugi koniec', 50.2, 20.2),
        ],
      ).plan('cokolwiek', near: const LatLng(50.0, 20.0));

      expect(plan.stops.map((s) => s.name), isNot(contains('Rynek 2')));
      expect(plan.stops, hasLength(2));
    });

    test('POI za horyzontem zamówionego dystansu nie wchodzi do trasy',
        () async {
      // Pętla 200 km mieści się w kole o promieniu ~32 km. Zamek 80 km stąd
      // nie jest „po drodze" i doklejenie go rozwaliłoby zamówiony dystans.
      final plan = await planner(
        routing: _StubRouting(),
        ai: _StubAi(intent: const TripIntent(maxKm: 200, roundTrip: true)),
        poi: [
          _poi(1, 'zamek', 'Po drodze', 50.1, 20.1),
          _poi(2, 'zamek', 'Za horyzontem', 50.7, 20.7),
        ],
      ).plan('cokolwiek', near: const LatLng(50.0, 20.0));

      expect(plan.stops.map((s) => s.name), ['Po drodze']);
    });

    test('bez geokodera „z Kielc" mówi, że startuje skądinąd', () async {
      final plan = await planner(
        routing: _StubRouting(),
        ai: _StubAi(
          intent: const TripIntent(startQuery: 'Kielce', maxKm: 200),
        ),
        poi: [_poi(1, 'zamek', 'Chęciny', 50.1, 20.1)],
      ).plan('z Kielc', near: const LatLng(50.0, 20.0));

      expect(plan.start, const LatLng(50.0, 20.0));
            expect(plan.notes.whereType<NoGeocoderForStart>().single.query,
          contains('Kielce'));
    });
  });

  group('HttpPoiSource', () {
    test('parsuje odpowiedź instancji', () {
      final items = HttpPoiSource.parse(jsonEncode({
        'poi': [
          {
            'id': 7,
            'category': 'zamek',
            'name': 'Chęciny',
            'lat': 50.8,
            'lon': 20.46,
            'distance_m': 21400.0,
            'tags': {'wikipedia': 'pl:Zamek'},
          },
          {'id': 8, 'category': 'widok'},
        ],
      }));

      expect(items, hasLength(1), reason: 'rekord bez pozycji leci precz');
      expect(items.single.name, 'Chęciny');
      expect(items.single.position.lat, 50.8);
      expect(items.single.tags['wikipedia'], 'pl:Zamek');
    });
  });
}
