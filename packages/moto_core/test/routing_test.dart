import 'dart:convert';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Transport podstawiany w testach — żadnych prawdziwych żądań.
class FakeTransport implements HttpTransport {
  FakeTransport(this.handler);

  final HttpReply Function(Uri url, String body) handler;
  final List<Map<String, Object?>> requests = [];
  Uri? lastUrl;

  @override
  Future<HttpReply> post(Uri url, String body, {Map<String, String>? headers}) async {
    lastUrl = url;
    requests.add(jsonDecode(body) as Map<String, Object?>);
    return handler(url, body);
  }

  @override
  Future<HttpReply> get(Uri url, {Map<String, String>? headers}) async {
    lastUrl = url;
    return handler(url, '');
  }
}

String _okResponse() => jsonEncode({
      'paths': [
        {
          'distance': 12345.6,
          'time': 1800000,
          'ascend': 210.0,
          'descend': 190.0,
          'points': Polyline.encode([
            const LatLng(49.6000, 20.1000),
            const LatLng(49.6100, 20.1100),
            const LatLng(49.6200, 20.1000),
          ]),
          'instructions': [
            {
              'sign': 0,
              'text': 'Jedź prosto',
              'distance': 500.0,
              'time': 60000,
              'interval': [0, 1],
              'street_name': 'Droga wojewódzka 969',
            },
            {'sign': 4, 'text': 'Cel', 'distance': 0.0, 'time': 0, 'interval': [2, 2]},
          ],
        }
      ],
    });

RouteProfile _profile() => RouteProfile.fromJsonString('curvy', jsonEncode({
      '_comment': 'test',
      'distance_influence': 15,
      'priority': [
        {'if': 'curvature >= 0.95', 'multiply_by': '0.05'},
        {'if': 'road_class == MOTORWAY', 'multiply_by': '0.01'},
      ],
    }));

void main() {
  final points = [
    const Waypoint(LatLng(49.60, 20.10), kind: WaypointKind.start),
    const Waypoint(LatLng(49.62, 20.10), kind: WaypointKind.finish),
  ];

  group('RemoteGraphHopper — żądanie', () {
    test('wyłącza CH, bo inaczej custom model jest ignorowany', () async {
      final t = FakeTransport((_, __) => HttpReply(200, _okResponse()));
      await RemoteGraphHopper(baseUrl: Uri.parse('http://host:8080'), transport: t, elevation: false)
          .route(points, _profile());
      expect(t.requests.single['ch.disable'], isTrue);
      expect(t.requests.single['custom_model'], isA<Map<String, Object?>>());
    });

    test('flaga wysokości steruje i żądaniem, i dekodowaniem', () async {
      final t = FakeTransport((_, __) => HttpReply(200, _okResponse()));
      await RemoteGraphHopper(
              baseUrl: Uri.parse('http://h'), transport: t, elevation: false)
          .route(points, _profile());
      expect(t.requests.single['elevation'], isFalse);
    });

    test('geometria dłuższa niż glob jest odrzucana, nie rysowana', () async {
      // Skrajny objaw rozjazdu 2D/3D: kontrola sensowności ma go zatrzymać.
      // Łagodnych przypadków wykryć się nie da — stąd jawna flaga.
      final t = FakeTransport((_, __) => HttpReply(
          200,
          jsonEncode({
            'paths': [
              {'distance': 1.0, 'time': 1000, 'points': '_p~iF~ps|U_ulLnnqC_mqNvxq`@'}
            ]
          })));
      await expectLater(
        RemoteGraphHopper(baseUrl: Uri.parse('http://h'), transport: t)
            .route(points, _profile()),
        throwsA(isA<RoutingException>()
            .having((e) => e.kind, 'kind', RoutingErrorKind.server)),
      );
    });

    test('prosi o road_class do oceny pętli', () async {
      final t = FakeTransport((_, __) => HttpReply(200, _okResponse()));
      await RemoteGraphHopper(baseUrl: Uri.parse('http://host:8080'), transport: t, elevation: false)
          .route(points, _profile());
      expect(t.requests.single['details'], contains('road_class'));
    });

    test('punkty idą w kolejności lon, lat', () async {
      final t = FakeTransport((_, __) => HttpReply(200, _okResponse()));
      await RemoteGraphHopper(baseUrl: Uri.parse('http://host:8080'), transport: t, elevation: false)
          .route(points, _profile());
      final sent = (t.requests.single['points'] as List).first as List;
      expect(sent[0], 20.10);
      expect(sent[1], 49.60);
    });

    test('adres instancji z podkatalogiem nie gubi ścieżki', () async {
      final t = FakeTransport((_, __) => HttpReply(200, _okResponse()));
      await RemoteGraphHopper(
              baseUrl: Uri.parse('https://example.org/moto'), transport: t, elevation: false)
          .route(points, _profile());
      expect(t.lastUrl.toString(), 'https://example.org/moto/route');
    });

    test('mniej niż dwa punkty to błąd, nie żądanie', () async {
      final t = FakeTransport((_, __) => HttpReply(200, _okResponse()));
      expect(
        () => RemoteGraphHopper(baseUrl: Uri.parse('http://h'), transport: t, elevation: false)
            .route([points.first], _profile()),
        throwsA(isA<RoutingException>()),
      );
      expect(t.requests, isEmpty);
    });
  });

  group('RemoteGraphHopper — odpowiedź', () {
    test('parsuje geometrię, dystans, czas i manewry', () async {
      final t = FakeTransport((_, __) => HttpReply(200, _okResponse()));
      final route = await RemoteGraphHopper(
              baseUrl: Uri.parse('http://host:8080'), transport: t, elevation: false)
          .route(points, _profile());
      expect(route.points.length, 3);
      expect(route.distanceM, closeTo(12345.6, 0.1));
      expect(route.durationS, 1800);
      expect(route.ascendM, 210);
      expect(route.instructions.length, 2);
      expect(route.instructions.first.streetName, 'Droga wojewódzka 969');
      expect(route.profileId, 'curvy');
    });

    test('liczy udział dróg głównych wagą długości', () async {
      final geometry = [
        const LatLng(50.000, 20.000),
        const LatLng(50.000, 20.010), // ~715 m
        const LatLng(50.000, 20.020), // ~715 m
      ];
      final body = jsonEncode({
        'paths': [
          {
            'distance': 1430.0,
            'time': 60000,
            'points': Polyline.encode(geometry),
            'details': {
              'road_class': [
                [0, 1, 'primary'],
                [1, 2, 'tertiary'],
              ],
            },
          }
        ],
      });
      final t = FakeTransport((_, __) => HttpReply(200, body));
      final route = await RemoteGraphHopper(
              baseUrl: Uri.parse('http://h'), transport: t, elevation: false)
          .route(points, _profile());
      expect(route.majorRoadShare, closeTo(0.5, 0.02));
    });
  });

  group('RemoteGraphHopper — błędy mówią po ludzku', () {
    Future<RoutingException> failWith(Object body, {int status = 400}) async {
      final t = FakeTransport((_, __) => HttpReply(status, jsonEncode(body)));
      try {
        await RemoteGraphHopper(baseUrl: Uri.parse('http://h'), transport: t, elevation: false)
            .route(points, _profile());
      } on RoutingException catch (e) {
        return e;
      }
      fail('oczekiwano RoutingException');
    }

    test('punkt poza regionem', () async {
      final e = await failWith({
        'message': 'Point 1 is out of bounds',
        'hints': [
          {'details': 'com.graphhopper.util.exceptions.PointOutOfBoundsException', 'point_index': 1}
        ],
      });
      expect(e.kind, RoutingErrorKind.pointOutOfBounds);
      // Numer punktu musi przeżyć: bez niego komunikat nie wskazuje, który
      // punkt przesunąć. `point_index` z `hints` jest liczony od zera.
      expect(e.reason, isA<PointOutOfRegion>());
      expect((e.reason as PointOutOfRegion).pointIndex, 1);
    });

    test('punkt bez drogi w pobliżu', () async {
      final e = await failWith({
        'message': 'Cannot find point',
        'hints': [
          {'details': 'com.graphhopper.util.exceptions.PointNotFoundException', 'point_index': 0}
        ],
      });
      expect(e.kind, RoutingErrorKind.pointNotFound);
    });

    test('brak połączenia sugeruje poluzowanie profilu', () async {
      final e = await failWith({
        'message': 'ConnectionNotFound',
        'hints': [
          {'details': 'com.graphhopper.util.exceptions.ConnectionNotFoundException'}
        ],
      });
      expect(e.kind, RoutingErrorKind.noConnection);
      expect(e.reason, isA<NoConnectionForProfile>());
    });

    test('odpowiedź, która nie jest JSON-em, to błąd serwera, nie crash', () async {
      final t = FakeTransport((_, __) => HttpReply(502, '<html>Bad Gateway</html>'));
      expect(
        () => RemoteGraphHopper(baseUrl: Uri.parse('http://h'), transport: t, elevation: false)
            .route(points, _profile()),
        throwsA(isA<RoutingException>()
            .having((e) => e.kind, 'kind', RoutingErrorKind.server)),
      );
    });

    test('padnięta sieć to kind.network', () async {
      final t = FakeTransport((_, __) => throw const SocketExceptionStub());
      expect(
        () => RemoteGraphHopper(baseUrl: Uri.parse('http://h'), transport: t, elevation: false)
            .route(points, _profile()),
        throwsA(isA<RoutingException>()
            .having((e) => e.kind, 'kind', RoutingErrorKind.network)),
      );
    });
  });

  group('round trip', () {
    test('używa wbudowanego algorytmu jako fallbacku', () async {
      final t = FakeTransport((_, __) => HttpReply(200, _okResponse()));
      final routes = await RemoteGraphHopper(
              baseUrl: Uri.parse('http://h'), transport: t, elevation: false)
          .roundTrip(const LatLng(49.6, 20.1), 200000, _profile(), seed: 42);
      expect(routes, hasLength(1));
      expect(t.requests.single['algorithm'], 'round_trip');
      expect(t.requests.single['round_trip.distance'], 200000);
      expect(t.requests.single['round_trip.seed'], 42);
    });
  });
}

class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
}
