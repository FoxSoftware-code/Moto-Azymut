import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Odpowiedź `scripts/corridor_server.py` przycięta do pól, których używamy.
const _body = '''
{"corridors":[
 {"id":1,"curvature":0.68,"length_m":1840.0,"lat":50.91,"lon":20.63,
  "name":"Przełęcz Salomona","road_class":"tertiary","surface":"asphalt"},
 {"id":2,"curvature":0.9,"length_m":400.0,"lat":50.861,"lon":20.631,
  "name":null,"road_class":"residential","surface":null}
]}
''';

class _Transport implements HttpTransport {
  Uri? lastUrl;
  int calls = 0;
  int status = 200;
  String body = _body;
  bool boom = false;

  @override
  Future<HttpReply> get(Uri url, {Map<String, String> headers = const {}}) async {
    calls++;
    lastUrl = url;
    if (boom) throw StateError('sieć padła');
    return HttpReply(status, body);
  }

  @override
  Future<HttpReply> post(Uri url, String body,
          {Map<String, String> headers = const {}}) async =>
      throw UnimplementedError();
}

void main() {
  late _Transport transport;
  late HttpCorridorSource corridors;

  setUp(() {
    transport = _Transport();
    corridors = HttpCorridorSource(
      endpoint: Uri.parse('http://instancja.test/corridors'),
      transport: transport,
    );
  });

  test('pyta o okolicę punktu, a nie o całą bazę', () async {
    await corridors.near(const LatLng(50.86, 20.63), 15000,
        limit: 5, maxCurvature: 0.92);

    final q = transport.lastUrl!.queryParameters;
    expect(q['lat'], '50.86');
    expect(q['lon'], '20.63');
    expect(q['r'], '15000', reason: 'promień w metrach, całkowity');
    expect(q['limit'], '5');
    expect(q['max_curvature'], '0.92');
  });

  test('bez progu krętości nie wysyła parametru', () async {
    await corridors.near(const LatLng(50.86, 20.63), 15000);
    expect(transport.lastUrl!.queryParameters.containsKey('max_curvature'), isFalse);
  });

  test('parsuje rekordy tak, jak oczekuje ich generator pętli', () async {
    final hits = await corridors.near(const LatLng(50.86, 20.63), 15000);

    expect(hits.length, 2);
    expect(hits.first.id, 1);
    expect(hits.first.curvature, 0.68);
    expect(hits.first.lengthM, 1840.0);
    expect(hits.first.mid.lat, 50.91);
    expect(hits.first.name, 'Przełęcz Salomona');
    expect(hits.first.roadClass, 'tertiary');
    expect(hits.last.name, isNull, reason: 'droga bez nazwy to normalka');
  });

  test('rekord bez środka albo bez krętości wypada, a reszta zostaje', () async {
    transport.body = '''
{"corridors":[
 {"id":1,"lat":50.9,"length_m":100},
 {"id":2,"curvature":0.7,"lon":20.6},
 {"id":3,"curvature":0.7,"lat":50.9,"lon":20.6}
]}''';

    final hits = await corridors.near(const LatLng(50.86, 20.63), 15000);
    expect(hits.map((c) => c.id), [3]);
  });

  group('awaria instancji nie wywraca planowania', () {
    // Generator robi kilkadziesiąt zapytań na jedną pętlę. Wyjątek z jednego
    // z nich kosztowałby całe planowanie — a bez korytarzy pętla nadal
    // powstaje, tylko gorsza. Stąd cicha pustka zamiast rzucania.
    test('błąd HTTP daje pustą listę', () async {
      transport.status = 500;
      expect(await corridors.near(const LatLng(50.86, 20.63), 15000), isEmpty);
    });

    test('zerwana sieć daje pustą listę', () async {
      transport.boom = true;
      expect(await corridors.near(const LatLng(50.86, 20.63), 15000), isEmpty);
    });

    test('śmieci zamiast JSON-a dają pustą listę', () async {
      transport.body = '<html>502 Bad Gateway</html>';
      expect(await corridors.near(const LatLng(50.86, 20.63), 15000), isEmpty);
    });

    test('pusta odpowiedź daje pustą listę', () async {
      transport.body = '{"corridors":[]}';
      expect(await corridors.near(const LatLng(50.86, 20.63), 15000), isEmpty);
    });
  });

  test('pętla ze źródłem HTTP snapuje do korytarzy z instancji', () async {
    // Test integracyjny w miniaturze: LoopPlanner nie zna HTTP, ale to
    // przez ten kontrakt dostaje kotwice inne niż surowy okrąg.
    final planner = LoopPlanner(
      routing: _StraightRouting(),
      corridors: corridors,
      candidateCount: 2,
      resultCount: 1,
    );

    final result = await planner.plan(
      start: const LatLng(50.86, 20.63),
      distanceM: 100000,
      profile: RouteProfile.fromJsonString(
          'curvy', '{"distance_influence":15,"priority":[]}'),
      seed: 1,
    );

    expect(transport.calls, greaterThan(0));
    expect(result.single.corridorNames, contains('Przełęcz Salomona'));
    expect(result.single.anchors, everyElement(isA<LatLng>()));
  });
}

/// Silnik, który po prostu łączy punkty. Wystarczy, żeby sprawdzić, skąd
/// wzięły się kotwice.
class _StraightRouting with DefaultRouteAlternatives implements RoutingProvider {
  @override
  bool get isOffline => true;

  @override
  bool get supportsRoundTrip => false;

  @override
  Future<Route> route(List<Waypoint> points, RouteProfile profile,
      {ProfileTuning tuning = ProfileTuning.neutral, List<BlockedArea> blockedAreas = const []}) async {
    final pts = [for (final w in points) w.position];
    return Route(
      points: pts,
      distanceM: pathLength(pts),
      durationS: 3600,
      profileId: profile.id,
    );
  }

  @override
  Future<List<Route>> roundTrip(LatLng start, int distanceM, RouteProfile profile,
          {ProfileTuning tuning = ProfileTuning.neutral, int? seed}) async =>
      throw UnimplementedError();
}
