import 'dart:convert';
import 'dart:io';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

OfflineProfile _profile(String id) => OfflineProfile.fromJsonString(
      id,
      File('../../profiles/offline/$id.json').readAsStringSync(),
    );

RouteProfile _onlineProfile(String id) => RouteProfile.fromJsonString(
      id,
      File('../../profiles/$id.json').readAsStringSync(),
    );

Map<String, Object?> _request(
  String json,
) =>
    jsonDecode(json) as Map<String, Object?>;

/// Odpowiedź w formacie `/route` Valhalli.
///
/// Polilinia z **sześcioma** miejscami po przecinku — tak koduje Valhalla.
/// `_shape6` niżej generuje ją z punktów, żeby fixture nie był magicznym
/// ciągiem znaków, którego nikt nie umie zmienić.
String _response({
  List<List<double>>? shape,
  List<Map<String, Object?>>? maneuvers,
  double lengthKm = 12.5,
  double timeS = 900,
}) =>
    jsonEncode({
      'trip': {
        'legs': [
          {
            'shape': _shape6(shape ??
                [
                  [50.0, 20.0],
                  [50.01, 20.01],
                  [50.02, 20.02],
                ]),
            'maneuvers': maneuvers ??
                [
                  {
                    'type': 1,
                    'instruction': 'Jedź na wschód.',
                    'length': 5.0,
                    'time': 400.0,
                    'begin_shape_index': 0,
                    'street_names': ['Kielecka'],
                  },
                  {
                    'type': 15,
                    'instruction': 'Skręć w lewo.',
                    'length': 7.5,
                    'time': 500.0,
                    'begin_shape_index': 1,
                  },
                ],
          },
        ],
        'summary': {'length': lengthKm, 'time': timeS},
        'status': 0,
      },
    });

/// Koduje punkty polilinią o precyzji 1e6 (format Valhalli).
String _shape6(List<List<double>> points) {
  final sb = StringBuffer();
  var prevLat = 0, prevLon = 0;

  void write(int v) {
    var value = v < 0 ? ~(v << 1) : (v << 1);
    while (value >= 0x20) {
      sb.writeCharCode((0x20 | (value & 0x1f)) + 63);
      value >>= 5;
    }
    sb.writeCharCode(value + 63);
  }

  for (final p in points) {
    final lat = (p[0] * 1e6).round();
    final lon = (p[1] * 1e6).round();
    write(lat - prevLat);
    write(lon - prevLon);
    prevLat = lat;
    prevLon = lon;
  }
  return sb.toString();
}

class _FakeActor implements ValhallaActor {
  _FakeActor(this.reply, {this.ready = true});

  String reply;
  String? lastRequest;
  @override
  bool ready;

  @override
  Future<String> route(String requestJson) async {
    lastRequest = requestJson;
    return reply;
  }
}

/// Stok o stalym nachyleniu: wysokosc rosnie z szerokoscia geograficzna.
/// Prosciej niz raster z pliku, a do sprawdzenia wpiecia wystarcza.
class _Slope implements ElevationSource {
  @override
  double? at(LatLng p) => (p.lat - 50.0) * 100000;
}

/// Raster, ktory nie zna zadnego punktu trasy.
class _NoData implements ElevationSource {
  @override
  double? at(LatLng p) => null;
}

class _DeadActor implements ValhallaActor {
  @override
  bool get ready => true;

  @override
  Future<String> route(String requestJson) async =>
      throw const ValhallaUnavailable('biblioteka nie odpowiada');
}

void main() {
  group('buildRouteRequest', () {
    test('punkty użytkownika to przystanki, korytarze to przejazdy', () {
      final json = _request(buildRouteRequest(
        locations: const [
          ShapedLocation(LatLng(50.0, 20.0), through: false),
          ShapedLocation(LatLng(50.1, 20.1), through: true, name: 'Przełęcz'),
          ShapedLocation(LatLng(50.2, 20.2), through: false),
        ],
        profile: _profile('curvy'),
      ));

      final locations = json['locations'] as List;
      // `break` w środku kazałby nawigacji ogłosić przyjazd do miejsca,
      // o które nikt nie prosił.
      expect([for (final l in locations) (l as Map)['type']],
          ['break', 'through', 'break']);
      expect((locations.first as Map)['lat'], 50.0);
      expect((locations.first as Map)['lon'], 20.0);
    });

    test('costing i pokrętła idą pod nazwą modelu kosztu', () {
      final json = _request(buildRouteRequest(
        locations: const [
          ShapedLocation(LatLng(50.0, 20.0), through: false),
          ShapedLocation(LatLng(50.2, 20.2), through: false),
        ],
        profile: _profile('curvy'),
      ));

      expect(json['costing'], 'motorcycle');
      final options = (json['costing_options'] as Map)['motorcycle'] as Map;
      expect(options['use_highways'], isNotNull);
      expect(json['directions_options'], {'units': 'kilometers', 'language': 'pl-PL'});
    });

    test('suwak nadłożenia na zerze prosi silnik o najkrótszą', () {
      final json = _request(buildRouteRequest(
        locations: const [
          ShapedLocation(LatLng(50.0, 20.0), through: false),
          ShapedLocation(LatLng(50.2, 20.2), through: false),
        ],
        profile: _profile('curvy'),
        tuning: const ProfileTuning(detourTolerance: 0.0),
      ));

      final options = (json['costing_options'] as Map)['motorcycle'] as Map;
      expect(options['shortest'], isTrue);
    });

    test('jeden punkt to nie trasa', () {
      expect(
        () => buildRouteRequest(
          locations: const [ShapedLocation(LatLng(50.0, 20.0), through: false)],
          profile: _profile('curvy'),
        ),
        throwsArgumentError,
      );
    });

    test('konfiguracja silnika wskazuje na kafle i przycina limity', () {
      final json = _request(buildEngineConfig(tileExtractPath: '/dane/graph.tar'));

      expect((json['mjolnir'] as Map)['tile_extract'], '/dane/graph.tar');
      final limits = (json['service_limits'] as Map)['motorcycle'] as Map;
      expect(limits['max_locations'], 24);
    });
  });

  group('parseRouteResponse', () {
    test('czyta geometrię z precyzją Valhalli, nie GraphHoppera', () {
      final route = parseRouteResponse(_response(), profileId: 'curvy');

      // Odczyt piątką dałby 500.0/200.0 — trasę poza kulą ziemską.
      expect(route.points.first.lat, closeTo(50.0, 1e-6));
      expect(route.points.first.lon, closeTo(20.0, 1e-6));
      expect(route.points.last.lat, closeTo(50.02, 1e-6));
      expect(route.points, hasLength(3));
    });

    test('dystans przelicza z kilometrów, czas bierze w sekundach', () {
      final route = parseRouteResponse(
        _response(lengthKm: 12.5, timeS: 900),
        profileId: 'curvy',
      );

      expect(route.distanceM, closeTo(12500, 1e-6));
      expect(route.durationS, 900);
    });

    test('manewry dostają znaki, których używa reszta aplikacji', () {
      final route = parseRouteResponse(_response(), profileId: 'curvy');

      expect(route.instructions, hasLength(2));
      expect(route.instructions.first.sign, ManeuverSign.straight);
      // typ 15 to kLeft — pomylenie go z kSlightLeft (16) kazałoby
      // lektorowi powiedzieć „lekko w lewo” przed zwykłym skrętem.
      expect(route.instructions.last.sign, ManeuverSign.left);
      expect(route.instructions.first.streetName, 'Kielecka');
      // Długość manewru też jest w kilometrach.
      expect(route.instructions.first.distanceM, closeTo(5000, 1e-6));
      expect(route.instructions.last.pointIndex, 1);
    });

    test('przewyższeń nie ma i nie udajemy, że są', () {
      final route = parseRouteResponse(_response(), profileId: 'curvy');

      // Zero znaczyłoby „płaska trasa”, a my po prostu nie wiemy.
      expect(route.ascendM, isNull);
      expect(route.descendM, isNull);
    });

    test('bez flagi highway udziału dróg głównych nie znamy', () {
      // Domyślny fixture nie ma klucza `highway` — starsze kafle albo inny
      // silnik. Zero znaczyłoby „ani metra po ekspresówce”, a my nie wiemy.
      final route = parseRouteResponse(_response(), profileId: 'curvy');

      expect(route.majorRoadShare, isNull);
    });

    test('udział dróg głównych liczy się z flagi highway, ważony długością', () {
      final route = parseRouteResponse(
        _response(maneuvers: [
          {
            'type': 1,
            'instruction': 'Jedź na wschód.',
            'length': 5.0,
            'time': 400.0,
            'begin_shape_index': 0,
            'highway': false,
          },
          {
            'type': 15,
            'instruction': 'Wjedź na ekspresówkę.',
            'length': 15.0,
            'time': 500.0,
            'begin_shape_index': 1,
            'highway': true,
          },
        ]),
        profileId: 'curvy',
      );

      // 15 z 20 km po ekspresówce. Liczy się długość manewru, nie ich liczba.
      expect(route.majorRoadShare, closeTo(0.75, 1e-9));
    });

    test('trasa bez ani jednego manewru highway ma udział zero, nie null', () {
      final route = parseRouteResponse(
        _response(maneuvers: [
          {
            'type': 1,
            'instruction': 'Jedź na wschód.',
            'length': 5.0,
            'time': 400.0,
            'begin_shape_index': 0,
            'highway': false,
          },
        ]),
        profileId: 'curvy',
      );

      // Tu zero jest prawdą: silnik flagę podał i wyszło, że nic.
      expect(route.majorRoadShare, 0.0);
    });

    test('etapy sklejają się bez zdublowanego punktu na styku', () {
      final body = jsonEncode({
        'trip': {
          'legs': [
            {
              'shape': _shape6([
                [50.0, 20.0],
                [50.01, 20.01],
              ]),
              'maneuvers': const [],
            },
            {
              'shape': _shape6([
                [50.01, 20.01],
                [50.02, 20.02],
              ]),
              'maneuvers': [
                {'type': 10, 'instruction': 'W prawo.', 'begin_shape_index': 1},
              ],
            },
          ],
          'summary': {'length': 3.0, 'time': 300},
        },
      });

      final route = parseRouteResponse(body, profileId: 'curvy');

      // Trzy punkty, nie cztery: zerowy odcinek na styku psułby liczenie
      // postępu w NavigationSession.
      expect(route.points, hasLength(3));
      // Indeks manewru z drugiego etapu przesunięty o długość pierwszego.
      expect(route.instructions.single.pointIndex, 2);
    });

    test('geometria ze skokiem przez pół Europy mówi to wprost', () {
      final body = jsonEncode({
        'trip': {
          'legs': [
            {
              'shape': _shape6([
                [50.0, 20.0],
                [70.0, 20.0], // ~2200 km w jednym kroku
              ]),
              'maneuvers': const [],
            },
          ],
          'summary': {'length': 1.0, 'time': 100},
        },
      });

      expect(
        () => parseRouteResponse(body, profileId: 'curvy'),
        throwsA(isA<RoutingException>()
            .having((e) => e.kind, 'kind', RoutingErrorKind.server)),
      );
    });

    test('pomylona precyzja NIE jest wykrywalna i dlatego jest parametrem', () {
      // Polilinia w precyzji 1e5 odczytana szóstką daje wspolrzedne
      // dziesieciokrotnie MNIEJSZE - czyli nadal poprawne lat/lon, z
      // sensownymi odstepami. Zadna kontrola tego nie zlapie.
      //
      // Ten test istnieje po to, zeby nikt nie uznal `precision: 6`
      // w _decodeShape za asekuracje, ktora da sie pominac: to jedyna
      // rzecz, ktora dzieli trase w Kielcach od trasy w Zatoce Gwinejskiej.
      final body = jsonEncode({
        'trip': {
          'legs': [
            {
              'shape': Polyline.encode(const [
                LatLng(50.0, 20.0),
                LatLng(50.01, 20.01),
              ]),
              'maneuvers': const [],
            },
          ],
          'summary': {'length': 1.0, 'time': 100},
        },
      });

      final route = parseRouteResponse(body, profileId: 'curvy');

      expect(route.points.first.lat, closeTo(5.0, 0.001));
      expect(route.points.first.lon, closeTo(2.0, 0.001));
    });

    test('odpowiedź, która nie jest JSON-em, nie wywraca aplikacji', () {
      expect(
        () => parseRouteResponse('<html>500</html>', profileId: 'curvy'),
        throwsA(isA<RoutingException>()
            .having((e) => e.kind, 'kind', RoutingErrorKind.server)),
      );
    });

    test('źródło trasy jedzie razem z nią', () {
      final route = parseRouteResponse(
        _response(),
        profileId: 'curvy',
        source: const RouteSource(
          engine: 'valhalla',
          offline: true,
          corridorNames: ['Przełęcz Salomona'],
        ),
      );

      expect(route.source!.offline, isTrue);
      expect(route.source!.usedCorridors, isTrue);
    });
  });

  group('błędy silnika', () {
    ({RoutingErrorKind kind, RoutingReason reason}) blad(int code, String text) {
      try {
        parseRouteResponse(
          jsonEncode({'error_code': code, 'error': text, 'status_code': 400}),
          profileId: 'curvy',
        );
      } on RoutingException catch (e) {
        return (kind: e.kind, reason: e.reason);
      }
      fail('oczekiwano RoutingException');
    }

    test('brak krawędzi w pobliżu punktu', () {
      final e = blad(171, 'No suitable edges near location');

      expect(e.kind, RoutingErrorKind.pointNotFound);
      expect(e.reason, isA<PointOffRoad>());
      // Valhalla nie podaje numeru punktu — zmyślony wskazywałby palcem
      // na niewłaściwy.
      expect((e.reason as PointOffRoad).pointIndex, isNull);
    });

    test('punkt poza kaflami to podpowiedź, żeby dociągnąć region', () {
      final e = blad(154, 'Path distance exceeds the max distance limit');

      expect(e.kind, RoutingErrorKind.pointOutOfBounds);
      expect(e.reason, isA<PointOutOfRegion>());
    });

    test('brak drogi między punktami', () {
      for (final code in [170, 442]) {
        final e = blad(code, 'No path could be found');
        expect(e.kind, RoutingErrorKind.noConnection, reason: 'kod $code');
      }
    });

    test('nieznany kod nie jest zgadywany', () {
      final e = blad(999, 'coś zupełnie nowego');

      expect(e.kind, RoutingErrorKind.server);
      // Oryginalna treść zostaje - inaczej zgłoszenie błędu byłoby ślepe.
      // Nie jest tłumaczona: pochodzi z biblioteki natywnej.
      expect(e.reason, isA<EngineRejected>());
      expect((e.reason as EngineRejected).engineMessage, 'coś zupełnie nowego');
    });
  });

  group('tabela manewrów', () {
    test('pokrywa cały zakres typów Valhalli', () {
      // Brak wpisu = ciche „jedź prosto” w miejscu ostrego skrętu. Nowa
      // wersja silnika z typem 37 ma się odezwać tutaj.
      for (var type = 0; type <= valhallaMaxManeuverType; type++) {
        expect(valhallaSignForType.containsKey(type), isTrue,
            reason: 'brak wpisu dla typu $type');
      }
    });

    test('nie ma wpisów spoza udokumentowanego zakresu', () {
      for (final type in valhallaSignForType.keys) {
        expect(type, inInclusiveRange(0, valhallaMaxManeuverType));
      }
    });

    test('lewe i prawe nie są pomylone', () {
      expect(valhallaSignForType[10], ManeuverSign.right); // kRight
      expect(valhallaSignForType[15], ManeuverSign.left); // kLeft
      expect(valhallaSignForType[9], ManeuverSign.slightRight);
      expect(valhallaSignForType[16], ManeuverSign.slightLeft);
      expect(valhallaSignForType[11], ManeuverSign.sharpRight);
      expect(valhallaSignForType[14], ManeuverSign.sharpLeft);
    });

    test('zjazdy to trzymanie się pasa, nie skręt', () {
      expect(valhallaSignForType[20], ManeuverSign.keepRight); // kExitRight
      expect(valhallaSignForType[21], ManeuverSign.keepLeft); // kExitLeft
    });

    test('zawracanie ma własny znak', () {
      expect(valhallaSignForType[12], ManeuverSign.uturn);
      expect(valhallaSignForType[13], ManeuverSign.uturn);
    });
  });

  group('ValhallaRoutingProvider', () {
    ValhallaRoutingProvider provider(
      ValhallaActor actor, {
      CorridorRouteShaper? shaper,
      ElevationSource? elevation,
    }) =>
        ValhallaRoutingProvider(
          actor: actor,
          offlineProfiles: {
            for (final id in ['direct', 'backroads', 'curvy', 'curvy_hills', 'gravel'])
              id: _profile(id),
          },
          shaper: shaper,
          elevation: elevation,
        );

    const punkty = [
      Waypoint(LatLng(50.0, 20.0), kind: WaypointKind.start),
      Waypoint(LatLng(50.02, 20.02), kind: WaypointKind.finish),
    ];

    test('z rastrem wysokości trasa dostaje przewyższenia', () async {
      // Raster jest opcjonalny i wchodzi PO sparsowaniu odpowiedzi:
      // silnik dalej nie wie nic o wysokościach, a parser dalej mówi
      // prawdę o tym, co przyszło.
      final routing = provider(_FakeActor(_response()), elevation: _Slope());

      final route = await routing.route(punkty, _onlineProfile('curvy'));

      expect(route.ascendM, isNotNull);
      expect(route.ascendM, greaterThan(0));
      expect(route.descendM, 0);
    });

    test('bez rastra przewyższeń dalej nie ma', () async {
      final routing = provider(_FakeActor(_response()));

      final route = await routing.route(punkty, _onlineProfile('curvy'));

      expect(route.ascendM, isNull);
      expect(route.descendM, isNull);
    });

    test('raster nieobejmujący trasy nie dokleja zera', () async {
      // Trasa wychodząca poza pobrany region ma nie mieć przewyższeń.
      // Zero byłoby tu „płaską trasą”, czyli konkretnym kłamstwem.
      final routing = provider(_FakeActor(_response()), elevation: _NoData());

      final route = await routing.route(punkty, _onlineProfile('curvy'));

      expect(route.ascendM, isNull);
    });

    test('liczy trasę i oznacza ją jako policzoną na telefonie', () async {
      final routing = provider(_FakeActor(_response()));

      final route = await routing.route(punkty, _onlineProfile('curvy'));

      expect(route.source!.engine, 'valhalla');
      expect(route.source!.offline, isTrue);
      expect(routing.isOffline, isTrue);
    });

    test('curvy_hills schodzi do curvy i mówi o tym', () async {
      final actor = _FakeActor(_response());
      final routing = provider(actor);

      final route = await routing.route(punkty, _onlineProfile('curvy_hills'));

      // Zejście nie może być ciche: użytkownik prosił o góry, dostał zakręty.
      expect(route.source!.degradedFrom, 'curvy_hills');
      final options = (_request(actor.lastRequest!)['costing_options'] as Map)
          ['motorcycle'] as Map;
      expect(options['top_speed'], 110, reason: 'to są pokrętła profilu curvy');
    });

    test('profil bez zejścia liczy się swoimi pokrętłami', () async {
      final routing = provider(_FakeActor(_response()));

      final route = await routing.route(punkty, _onlineProfile('curvy'));

      expect(route.source!.degradedFrom, isNull);
    });

    test('korytarze trafiają do zapytania i do opisu trasy', () async {
      final actor = _FakeActor(_response());
      final routing = provider(
        actor,
        shaper: CorridorRouteShaper(
          source: InMemoryCorridorSource([
            // W polowie trasy: korytarz tuz przy starcie odpadlby na
            // warunku monotonicznosci (patrz corridor_shaper_test.dart).
            const Corridor(
              id: 1,
              curvature: 0.7,
              lengthM: 1500,
              mid: LatLng(50.01, 20.5),
              name: 'Przełęcz Salomona',
              surface: 'asphalt',
            ),
          ]),
        ),
      );

      final route = await routing.route(
        const [
          Waypoint(LatLng(50.0, 20.0), kind: WaypointKind.start),
          Waypoint(LatLng(50.0, 21.0), kind: WaypointKind.finish),
        ],
        _onlineProfile('curvy'),
      );

      expect(route.source!.corridorNames, contains('Przełęcz Salomona'));
      final locations = _request(actor.lastRequest!)['locations'] as List;
      expect(locations.length, greaterThan(2));
      expect([for (final l in locations) (l as Map)['type']], contains('through'));
    });

    test('bez bazy korytarzy trasa powstaje, tylko prostsza', () async {
      final actor = _FakeActor(_response());
      final routing = provider(actor);

      final route = await routing.route(punkty, _onlineProfile('curvy'));

      expect(route.source!.corridorNames, isEmpty);
      expect((_request(actor.lastRequest!)['locations'] as List), hasLength(2));
    });

    test('silnik, który nie wstał, mówi to zamiast liczyć', () async {
      final routing = provider(_FakeActor(_response(), ready: false));

      await expectLater(
        routing.route(punkty, _onlineProfile('curvy')),
        throwsA(isA<RoutingException>()
            .having((e) => e.reason, 'reason', isA<PhoneEngineNotStarted>())),
      );
    });

    test('padnięcie biblioteki nie wygląda jak brak drogi', () async {
      final routing = provider(_DeadActor());

      await expectLater(
        routing.route(punkty, _onlineProfile('curvy')),
        throwsA(isA<RoutingException>()
            .having((e) => e.kind, 'kind', RoutingErrorKind.server)),
      );
    });

    test('pętli silnik nie układa i mówi to wprost', () async {
      final routing = provider(_FakeActor(_response()));

      expect(routing.supportsRoundTrip, isFalse);
      await expectLater(
        routing.roundTrip(const LatLng(50.0, 20.0), 100000, _onlineProfile('curvy')),
        throwsA(isA<RoutingException>()),
      );
    });

    test('jeden punkt to nie trasa', () async {
      final routing = provider(_FakeActor(_response()));

      await expectLater(
        routing.route(
          const [Waypoint(LatLng(50.0, 20.0), kind: WaypointKind.start)],
          _onlineProfile('curvy'),
        ),
        throwsA(isA<RoutingException>()),
      );
    });
  });
}
