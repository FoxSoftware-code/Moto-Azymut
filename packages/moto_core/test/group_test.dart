import 'dart:convert';

import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

final _t0 = DateTime.utc(2026, 8, 12, 10);

DateTime _at(int seconds) => _t0.add(Duration(seconds: seconds));

GroupMessage _msg(
  String rider,
  LatLng position,
  int seconds, {
  double? speedMps,
  String? label,
}) =>
    GroupMessage(
      riderId: rider,
      position: position,
      at: _at(seconds),
      label: label,
      speedMps: speedMps,
    );

void main() {
  group('GroupMessage', () {
    test('ładunek jest zgodny z OwnTracks', () {
      final json = jsonDecode(
        _msg('kuba', const LatLng(50.12345678, 20.87654321), 0,
                speedMps: 25, label: 'ku')
            .encode(),
      ) as Map<String, Object?>;

      expect(json['_type'], 'location');
      expect(json['tid'], 'ku');
      // Pięć miejsc po przecinku, czyli ~1 m — reszta to znaki na nic.
      expect(json['lat'], 50.12346);
      expect(json['lon'], 20.87654);
      expect(json['tst'], _t0.millisecondsSinceEpoch ~/ 1000);
      // OwnTracks wozi km/h, nie m/s.
      expect(json['vel'], 90);
    });

    test('mieści się w pakiecie brokera (max_packet_size 512)', () {
      final message = _msg(
        'uczestnik-o-dlugim-identyfikatorze',
        const LatLng(-50.123456, -179.987654),
        0,
        speedMps: 55.5,
        label: 'xy',
      );
      expect(message.fitsPacket, isTrue);
      expect(utf8.encode(message.encode()).length,
          lessThanOrEqualTo(GroupMessage.maxPacketBytes));
    });

    test('round-trip przez temat i ładunek', () {
      final sent = _msg('kuba', const LatLng(50.1, 20.2), 30, speedMps: 20);
      final back = GroupMessage.decode(
        topic: 'grupa/abc123/kuba',
        payload: sent.encode(),
      );

      expect(back, isNotNull);
      expect(back!.riderId, 'kuba');
      expect(back.position.lat, closeTo(50.1, 1e-5));
      expect(back.at, sent.at);
      expect(back.speedMps, closeTo(20, 0.5));
    });

    test('śmieci na temacie są odrzucane cicho, nie wyjątkiem', () {
      // Temat jest publiczny dla każdego, kto ma link — śmieci to normalny
      // stan świata, a wyjątek zabiłby strumień i wygasił całą grupę.
      for (final payload in <String>[
        'nie-json',
        '{}',
        '{"_type":"transition","lat":50,"lon":20,"tst":1}',
        '{"_type":"location","lat":999,"lon":20,"tst":1}',
        '{"_type":"location","lat":50,"lon":20}',
      ]) {
        expect(
          GroupMessage.decode(topic: 'grupa/abc/kuba', payload: payload),
          isNull,
          reason: payload,
        );
      }
    });

    test('cudzy temat nie wchodzi do grupy', () {
      final payload = _msg('kuba', const LatLng(50.1, 20.2), 0).encode();
      expect(GroupMessage.decode(topic: 'owntracks/x/y', payload: payload), isNull);
      expect(GroupMessage.decode(topic: 'grupa/abc', payload: payload), isNull);
    });
  });

  group('GroupInvite', () {
    final invite = GroupInvite(
      broker: Uri.parse('wss://instancja.example/mqtt'),
      topicId: 'f47ac10b58cc',
      expiresAt: _at(6 * 3600),
      name: 'Wyjazd w Świętokrzyskie',
    );

    test('round-trip linku', () {
      final parsed = GroupInvite.parse(invite.toUri().toString());
      expect(parsed.topicId, invite.topicId);
      expect(parsed.broker, invite.broker);
      expect(parsed.name, invite.name);
      expect(parsed.expiresAt, invite.expiresAt);
    });

    test('ładunek siedzi we fragmencie, nie w zapytaniu', () {
      final uri = invite.toUri();
      expect(uri.scheme, 'motorouter');
      expect(uri.host, 'grupa');
      expect(uri.fragment, isNotEmpty);
      expect(uri.query, isEmpty);
    });

    test('temat i filtr subskrypcji', () {
      expect(invite.topicFor('Kuba Ż'), 'grupa/f47ac10b58cc/Kuba');
      expect(invite.topicFilter, 'grupa/f47ac10b58cc/+');
      // Wieloznaczniki i ukośnik nie mają prawa wejść do tematu.
      expect(invite.topicFor('a/b+c#d'), 'grupa/f47ac10b58cc/abcd');
    });

    test('broker po innym protokole niż WebSocket jest odrzucany', () {
      final podszyty = GroupInvite(
        broker: Uri.parse('http://kto-to.example/zbieram'),
        topicId: 'abc',
        expiresAt: _at(3600),
      );
      expect(GroupInvite.tryParse(podszyty.toUri().toString()), isNull);
    });

    test('zaproszenie wygasa', () {
      expect(invite.expiredAt(_at(3600)), isFalse);
      expect(invite.expiredAt(_at(7 * 3600)), isTrue);
    });

    test('to nie jest link z trasą', () {
      expect(GroupInvite.tryParse('zwykłe zdanie'), isNull);
    });
  });

  group('GroupSession — kadencja publikacji', () {
    test('pierwsza pozycja idzie od razu', () {
      final session = GroupSession(riderId: 'ja');
      expect(session.own(const LatLng(50.0, 20.0), _at(0)), isNotNull);
    });

    test('w ruchu co kilkanaście sekund, na postoju co minutę', () {
      final session = GroupSession(riderId: 'ja');
      const home = LatLng(50.0, 20.0);

      session.own(home, _at(0), speedMps: 20);
      expect(session.own(home, _at(5), speedMps: 20), isNull);
      expect(session.own(home, _at(12), speedMps: 20), isNotNull);

      // Postój: heartbeat, nie kadencja jazdy.
      final stop = destination(home, 500, 90);
      session.own(stop, _at(30), speedMps: 0);
      expect(session.own(stop, _at(45), speedMps: 0), isNull);
      expect(session.own(stop, _at(95), speedMps: 0), isNotNull);
    });

    test('ruch bez prędkości z GPS-u też jest ruchem', () {
      // Odbiornik potrafi oddać vel = 0 mimo jazdy, zanim złapie fix.
      final session = GroupSession(riderId: 'ja');
      const home = LatLng(50.0, 20.0);
      session.own(home, _at(0), speedMps: 0);
      expect(session.own(home, _at(13), speedMps: 0), isNull);
      expect(
        session.own(destination(home, 200, 90), _at(14), speedMps: 0),
        isNotNull,
      );
    });
  });

  group('GroupSession — stan grupy', () {
    test('własna wiadomość z brokera nie robi ze mnie uczestnika', () {
      final session = GroupSession(riderId: 'ja')
        ..receive(_msg('ja', const LatLng(50.0, 20.0), 0));
      expect(session.state(_at(1)).riders, isEmpty);
    });

    test('starsza wiadomość nie cofa znacznika', () {
      const start = LatLng(50.0, 20.0);
      final session = GroupSession(riderId: 'ja')
        ..receive(_msg('kuba', destination(start, 1000, 90), 60))
        ..receive(_msg('kuba', start, 30));

      final rider = session.state(_at(60)).riders.single;
      expect(rider.at, _at(60));
    });

    test('stary znacznik jest wyszarzony, bardzo stary znika', () {
      final session = GroupSession(riderId: 'ja')
        ..receive(_msg('kuba', const LatLng(50.0, 20.0), 0));

      expect(session.state(_at(30)).riders.single.stale, isFalse);
      expect(session.state(_at(120)).riders.single.stale, isTrue);
      expect(session.state(_at(1000)).riders, isEmpty);
    });

    test('ostatni w kolumnie liczy się wzdłuż trasy, gdy trasa jest znana', () {
      const start = LatLng(50.0, 20.0);
      final route = [for (var i = 0; i <= 30; i++) destination(start, i * 100.0, 90)];

      final session = GroupSession(riderId: 'ja')..attachRoute(route);
      session.own(destination(start, 2000, 90), _at(0), speedMps: 20);
      session
        ..receive(_msg('przodem', destination(start, 2500, 90), 0, speedMps: 20))
        ..receive(_msg('tylem', destination(start, 500, 90), 0, speedMps: 20));

      final state = session.state(_at(1));
      expect([for (final r in state.riders) r.riderId], ['przodem', 'tylem']);
      expect(state.last?.riderId, 'tylem');
      expect(state.distanceToLastM, closeTo(1500, 30));
    });

    test('wyszarzony nie zostaje ostatnim w kolumnie', () {
      const start = LatLng(50.0, 20.0);
      final route = [for (var i = 0; i <= 30; i++) destination(start, i * 100.0, 90)];
      final session = GroupSession(riderId: 'ja')..attachRoute(route);
      session.own(destination(start, 2000, 90), _at(200), speedMps: 20);
      session
        ..receive(_msg('milczek', destination(start, 300, 90), 0))
        ..receive(_msg('kuba', destination(start, 1000, 90), 195));

      final state = session.state(_at(200));
      expect(state.last?.riderId, 'kuba');
    });
  });

  group('GroupAlertDetector', () {
    GroupRider rider(double distanceM, {double? speedMps, int ageS = 0}) =>
        GroupRider(
          riderId: 'kuba',
          position: destination(const LatLng(50.0, 20.0), distanceM, 90),
          at: _at(-ageS),
          ageS: ageS,
          distanceM: distanceM,
          speedMps: speedMps,
        );

    test('jeden odczyt nie ogłasza, że ktoś odpadł', () {
      final detector = GroupAlertDetector();
      expect(detector.update([rider(5000, speedMps: 20)], _t0), isEmpty);
      expect(detector.update([rider(5000, speedMps: 20)], _at(10)), isEmpty);

      final alerts = detector.update([rider(5000, speedMps: 20)], _at(20));
      expect(alerts.single.kind, GroupAlertKind.dropped);
      expect(alerts.single.message, contains('odpadł'));
    });

    test('alert o odpadnięciu nie powtarza się co odczyt', () {
      final detector = GroupAlertDetector();
      for (var i = 0; i < 3; i++) {
        detector.update([rider(5000, speedMps: 20)], _at(i * 10));
      }
      expect(detector.update([rider(5200, speedMps: 20)], _at(40)), isEmpty);
    });

    test('alert gaśnie dopiero z zapasem i wtedy może paść ponownie', () {
      final detector = GroupAlertDetector();
      for (var i = 0; i < 3; i++) {
        detector.update([rider(5000, speedMps: 20)], _at(i * 10));
      }
      // Tuż pod progiem: to nadal ten sam stan, nie powrót do grupy.
      detector.update([rider(2900, speedMps: 20)], _at(40));
      expect(detector.update([rider(5000, speedMps: 20)], _at(50)), isEmpty);

      // Realny powrót do kolumny gasi alert...
      detector.update([rider(500, speedMps: 20)], _at(60));
      // ...więc kolejne odpadnięcie znowu ma prawo się odezwać.
      for (var i = 0; i < 2; i++) {
        detector.update([rider(5000, speedMps: 20)], _at(70 + i * 10));
      }
      final alerts = detector.update([rider(5000, speedMps: 20)], _at(90));
      expect(alerts.single.kind, GroupAlertKind.dropped);
    });

    test('postój odzywa się po progu, nie od razu', () {
      final detector = GroupAlertDetector();
      // Stojący nadal nadaje heartbeat co minutę, więc jego pozycja jest
      // świeża — stary odczyt to inny stan (milczenie) i inny alert.
      GroupRider standing(int nowS) => GroupRider(
            riderId: 'kuba',
            position: const LatLng(50.0, 20.0),
            at: _at(nowS),
            ageS: 0,
            distanceM: 100,
            speedMps: 0,
          );

      expect(detector.update([standing(0)], _t0), isEmpty);
      expect(detector.update([standing(60)], _at(60)), isEmpty);

      final alerts = detector.update([standing(185)], _at(185));
      expect(alerts.single.kind, GroupAlertKind.stopped);
      expect(alerts.single.message, contains('stoi'));

      // Kwadrans na stacji to nie kwadrans alertów.
      expect(detector.update([standing(200)], _at(200)), isEmpty);
    });

    test('milczenie wypiera pozostałe alerty', () {
      final detector = GroupAlertDetector();
      final alerts = detector.update([rider(5000, ageS: 400)], _at(400));
      expect(alerts.single.kind, GroupAlertKind.silent);
      expect(alerts.single.message, contains('znaku życia'));
    });
  });
}
