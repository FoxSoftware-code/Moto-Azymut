import 'dart:io';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

RouteProfile _profile() => RouteProfile.fromJsonString(
      'curvy',
      File('../../profiles/curvy.json').readAsStringSync(),
    );

const _punkty = [
  Waypoint(LatLng(50.5, 20.5), kind: WaypointKind.start),
  Waypoint(LatLng(50.6, 20.6), kind: WaypointKind.finish),
];

/// Trasa daleko poza regionem z grafem.
const _dalekie = [
  Waypoint(LatLng(54.0, 18.0), kind: WaypointKind.start),
  Waypoint(LatLng(54.1, 18.1), kind: WaypointKind.finish),
];

const _region = OfflineRegion(
  id: 'swietokrzyskie',
  name: 'Świętokrzyskie',
  bounds: BBox(50.0, 20.0, 51.0, 21.0),
);

/// Silnik, który albo oddaje trasę, albo rzuca zadany błąd.
class _Stub with DefaultRouteAlternatives implements RoutingProvider {
  _Stub({
    required this.engine,
    required this.offlineEngine,
    this.error,
    this.roundTripSupported = true,
  });

  final String engine;
  final bool offlineEngine;
  RoutingException? error;
  final bool roundTripSupported;

  int calls = 0;

  @override
  bool get isOffline => offlineEngine;

  @override
  bool get supportsRoundTrip => roundTripSupported;

  @override
  Future<Route> route(
    List<Waypoint> points,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    List<BlockedArea> blockedAreas = const [],
  }) async {
    calls++;
    final e = error;
    if (e != null) throw e;
    return Route(
      points: [for (final w in points) w.position],
      distanceM: 12000,
      durationS: 900,
      profileId: profile.id,
      source: RouteSource(engine: engine, offline: offlineEngine),
    );
  }

  @override
  Future<List<Route>> roundTrip(
    LatLng start,
    int distanceM,
    RouteProfile profile, {
    ProfileTuning tuning = ProfileTuning.neutral,
    int? seed,
  }) async {
    // Bez delegowania do route(): inaczej licznik wywolan rosnie dwa razy
    // i test nie odroznia "petla poszla do instancji" od "poszla dwa razy".
    calls++;
    return [
      Route(
        points: [start, start],
        distanceM: distanceM.toDouble(),
        durationS: 3600,
        profileId: profile.id,
        source: RouteSource(engine: engine, offline: offlineEngine),
      ),
    ];
  }
}

_Stub _instancja({RoutingException? error}) =>
    _Stub(engine: 'graphhopper', offlineEngine: false, error: error);

_Stub _telefon({RoutingException? error}) => _Stub(
      engine: 'valhalla',
      offlineEngine: true,
      error: error,
      roundTripSupported: false,
    );

CompositeRoutingProvider _composite({
  RoutingProvider? remote,
  RoutingProvider? offline,
  List<OfflineRegion> regions = const [_region],
  RoutingMode mode = RoutingMode.auto,
}) =>
    CompositeRoutingProvider(
      remote: remote,
      offline: offline,
      offlineRegions: () => regions,
      mode: mode,
    );

RoutingException _blad(RoutingErrorKind kind) =>
    RoutingException(kind, const EngineRejected('komunikat testowy'));

void main() {
  group('isOffline mówi prawdę', () {
    test('silnik plus pobrany graf', () {
      expect(_composite(remote: _instancja(), offline: _telefon()).isOffline, isTrue);
    });

    test('silnik bez pobranego grafu to nie jest tryb offline', () {
      // Sam silnik bez kafli nie policzy niczego. To jest dokładnie ta
      // różnica, którą ekran regionów musi umieć nazwać.
      expect(
        _composite(remote: _instancja(), offline: _telefon(), regions: const [])
            .isOffline,
        isFalse,
      );
    });

    test('brak silnika mimo pobranego grafu', () {
      expect(_composite(remote: _instancja()).isOffline, isFalse);
    });

    test('tryb „tylko instancja” wyłącza offline nawet z grafem', () {
      expect(
        _composite(
          remote: _instancja(),
          offline: _telefon(),
          mode: RoutingMode.onlineOnly,
        ).isOffline,
        isFalse,
      );
    });
  });

  group('tryb auto', () {
    test('normalnie liczy instancja', () async {
      final remote = _instancja();
      final offline = _telefon();

      final route = await _composite(remote: remote, offline: offline)
          .route(_punkty, _profile());

      expect(route.source!.engine, 'graphhopper');
      expect(offline.calls, 0);
    });

    test('brak sieci przerzuca na telefon i mówi o tym', () async {
      final remote = _instancja(error: _blad(RoutingErrorKind.network));
      final offline = _telefon();

      final route = await _composite(remote: remote, offline: offline)
          .route(_punkty, _profile());

      expect(route.source!.offline, isTrue);
      expect(route.source!.note, RouteNote.instanceUnreachableUsedPhone);
      expect(offline.calls, 1);
    });

    for (final kind in [
      RoutingErrorKind.pointNotFound,
      RoutingErrorKind.noConnection,
      RoutingErrorKind.pointOutOfBounds,
      RoutingErrorKind.server,
    ]) {
      test('błąd $kind NIE jest przeliczany drugim silnikiem', () async {
        // To są odpowiedzi silnika, a nie usterka łącza. Drugi silnik dałby
        // ten sam wynik, a komunikat straciłby powód.
        final remote = _instancja(error: _blad(kind));
        final offline = _telefon();

        await expectLater(
          _composite(remote: remote, offline: offline).route(_punkty, _profile()),
          throwsA(isA<RoutingException>().having((e) => e.kind, 'kind', kind)),
        );
        expect(offline.calls, 0);
      });
    }

    test('brak sieci poza pobranym grafem zwraca oryginalny błąd', () async {
      final remote = _instancja(error: _blad(RoutingErrorKind.network));
      final offline = _telefon();

      await expectLater(
        _composite(remote: remote, offline: offline).route(_dalekie, _profile()),
        throwsA(isA<RoutingException>()
            .having((e) => e.kind, 'kind', RoutingErrorKind.network)),
      );
      expect(offline.calls, 0);
    });

    test('bez podłączonej instancji liczy telefon', () async {
      final offline = _telefon();

      final route =
          await _composite(offline: offline).route(_punkty, _profile());

      expect(route.source!.offline, isTrue);
      // Bez instancji to jest normalny stan pracy, nie awaria — więc bez
      // zdania o okolicznościach.
      expect(route.source!.note, isNull);
    });

    test('bez instancji i poza grafem mówi, czego brakuje', () async {
      await expectLater(
        _composite(offline: _telefon()).route(_dalekie, _profile()),
        // Po typie powodu, nie po zdaniu: zdanie powstaje w aplikacji
        // i wolno mu się zmieniać bez ruszania rdzenia.
        throwsA(isA<RoutingException>()
            .having((e) => e.reason, 'reason', isA<NoEngineAvailable>())),
      );
    });
  });

  group('tryb preferOffline', () {
    test('w zasięgu grafu liczy telefon, mimo działającej instancji', () async {
      final remote = _instancja();
      final offline = _telefon();

      final route = await _composite(
        remote: remote,
        offline: offline,
        mode: RoutingMode.preferOffline,
      ).route(_punkty, _profile());

      expect(route.source!.offline, isTrue);
      expect(remote.calls, 0);
    });

    test('poza grafem liczy instancja i mówi, że tym razem tak było', () async {
      final remote = _instancja();

      final route = await _composite(
        remote: remote,
        offline: _telefon(),
        mode: RoutingMode.preferOffline,
      ).route(_dalekie, _profile());

      expect(route.source!.offline, isFalse);
      expect(route.source!.note, RouteNote.outOfGraphUsedInstance);
    });
  });

  group('tryb onlineOnly', () {
    test('zawsze instancja, nawet w zasięgu grafu', () async {
      final offline = _telefon();

      final route = await _composite(
        remote: _instancja(),
        offline: offline,
        mode: RoutingMode.onlineOnly,
      ).route(_punkty, _profile());

      expect(route.source!.engine, 'graphhopper');
      expect(offline.calls, 0);
    });

    test('brak sieci NIE schodzi na telefon — użytkownik tak wybrał', () async {
      final offline = _telefon();

      await expectLater(
        _composite(
          remote: _instancja(error: _blad(RoutingErrorKind.network)),
          offline: offline,
          mode: RoutingMode.onlineOnly,
        ).route(_punkty, _profile()),
        throwsA(isA<RoutingException>()),
      );
      expect(offline.calls, 0);
    });

    test('bez instancji mówi wprost, że tryb jej wymaga', () async {
      await expectLater(
        _composite(offline: _telefon(), mode: RoutingMode.onlineOnly)
            .route(_punkty, _profile()),
        throwsA(isA<RoutingException>()
            .having((e) => e.reason, 'reason', isA<OnlineOnlyButOffline>())),
      );
    });
  });

  group('pętle', () {
    test('idą do instancji, bo telefon ich nie umie', () async {
      final remote = _instancja();
      final offline = _telefon();
      final composite = _composite(remote: remote, offline: offline);

      await composite.roundTrip(const LatLng(50.5, 20.5), 100000, _profile());

      expect(remote.calls, 1);
      expect(offline.calls, 0);
      expect(composite.supportsRoundTrip, isTrue);
    });

    test('bez instancji mówią, że generator poradzi sobie inaczej', () async {
      final composite = _composite(offline: _telefon());

      expect(composite.supportsRoundTrip, isFalse);
      await expectLater(
        composite.roundTrip(const LatLng(50.5, 20.5), 100000, _profile()),
        throwsA(isA<RoutingException>()
            .having((e) => e.reason, 'reason', isA<RoundTripNeedsInstance>())),
      );
    });
  });

  test('dopisanie notatki nie gubi reszty opisu trasy', () async {
    final offline = _Stub(engine: 'valhalla', offlineEngine: true);
    final composite = _composite(
      remote: _instancja(error: _blad(RoutingErrorKind.network)),
      offline: offline,
    );

    final route = await composite.route(_punkty, _profile());

    expect(route.source!.engine, 'valhalla');
    expect(route.source!.offline, isTrue);
    expect(route.distanceM, 12000);
    expect(route.profileId, 'curvy');
  });
}
