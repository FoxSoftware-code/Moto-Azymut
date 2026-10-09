import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_azymut/src/group/group_controller.dart';
import 'package:moto_azymut/src/group/mqtt_group_transport.dart';
import 'package:moto_azymut/src/navigation/navigation_controller.dart';
import 'package:moto_azymut/src/navigation/position_source.dart';

/// Broker zastąpiony listą. Publikacje zostają na miejscu, wiadomości
/// wpuszczamy z testu — dokładnie tak, jak `NavigationController` testuje
/// się bez GPS-u.
class _Transport implements GroupTransport {
  final List<(String, String)> published = [];
  final _incoming = StreamController<GroupMessage>.broadcast();
  bool up = true;
  int connects = 0;

  @override
  bool get connected => up;

  @override
  Future<void> connect({
    required Uri broker,
    required String clientId,
    required String topicFilter,
  }) async {
    connects++;
  }

  @override
  Future<void> publish(String topic, String payload) async {
    if (!up) return;
    published.add((topic, payload));
  }

  @override
  Stream<GroupMessage> messages() => _incoming.stream;

  @override
  Future<void> disconnect() async => up = false;

  void deliver(GroupMessage message) => _incoming.add(message);
}

class _Speaker implements Speaker {
  final List<String> said = [];

  @override
  Future<void> say(String phrase) async => said.add(phrase);

  @override
  Future<void> stop() async {}
}

class _Positions implements PositionSource {
  _Positions({this.permission = true, this.throws = false});

  final controller = StreamController<DevicePosition>.broadcast();
  final bool permission;
  final bool throws;

  @override
  Future<bool> ensurePermission() async {
    if (throws) throw StateError('brak kanalu');
    return permission;
  }

  @override
  Stream<DevicePosition> positions() => controller.stream;
}

final _invite = GroupInvite(
  broker: Uri.parse('ws://192.168.1.10:8080/mqtt'),
  topicId: 'abc123',
  expiresAt: DateTime.utc(2026, 8, 12, 20),
);

GroupController _controller({
  required _Transport transport,
  required _Positions positions,
  _Speaker? speaker,
  Stream<String>? departures,
  Stream<GroupLinkState>? status,
  List<bool>? background,
  bool spoken = true,
}) =>
    GroupController(
      transport: transport,
      positions: positions,
      invite: _invite,
      riderId: 'ja',
      label: 'JA',
      speaker: speaker ?? _Speaker(),
      spoken: spoken,
      departures: departures,
      status: status,
      onBackground: background == null ? null : (on) async => background.add(on),
      tick: const Duration(milliseconds: 20),
    );

DevicePosition _at(double lat, double lon, {double? speed}) =>
    DevicePosition(position: LatLng(lat, lon), speedMps: speed);

void main() {
  test('publikuje wedlug kadencji sesji, nie na kazda pozycje', () async {
    final transport = _Transport();
    final positions = _Positions();
    final controller = _controller(transport: transport, positions: positions);
    await controller.join();

    positions.controller.add(_at(50.0, 20.0, speed: 20));
    await Future<void>.delayed(Duration.zero);
    positions.controller.add(_at(50.0001, 20.0001, speed: 20));
    await Future<void>.delayed(Duration.zero);

    // Pierwsza idzie od razu, druga sekunde pozniej juz nie - to jest cala
    // roznica miedzy 512 B co kilkanascie sekund a co sekunde.
    expect(transport.published, hasLength(1));
    expect(transport.published.single.$1, 'grupa/abc123/ja');
    controller.dispose();
  });

  test('wlasne echo z brokera nie robi ze mnie drugiego uczestnika', () async {
    final transport = _Transport();
    final positions = _Positions();
    final controller = _controller(transport: transport, positions: positions);
    await controller.join();

    transport.deliver(GroupMessage(
      riderId: 'ja',
      position: const LatLng(50.0, 20.0),
      at: DateTime.now(),
    ));
    await Future<void>.delayed(Duration.zero);

    expect(controller.riderCount, 0);
    controller.dispose();
  });

  test('cudza pozycja wchodzi do kolumny', () async {
    final transport = _Transport();
    final positions = _Positions();
    final controller = _controller(transport: transport, positions: positions);
    await controller.join();

    transport.deliver(GroupMessage(
      riderId: 'kuba',
      position: const LatLng(50.0, 20.0),
      at: DateTime.now(),
      label: 'ku',
    ));
    await Future<void>.delayed(Duration.zero);

    expect(controller.riderCount, 1);
    expect(controller.state!.riders.single.name, 'ku');
    controller.dispose();
  });

  test('wyjscie uczestnika usuwa go od razu, nie po kwadransie', () async {
    final transport = _Transport();
    final positions = _Positions();
    final departures = StreamController<String>.broadcast();
    final controller = _controller(
      transport: transport,
      positions: positions,
      departures: departures.stream,
    );
    await controller.join();

    transport.deliver(GroupMessage(
      riderId: 'kuba',
      position: const LatLng(50.0, 20.0),
      at: DateTime.now(),
    ));
    await Future<void>.delayed(Duration.zero);
    expect(controller.riderCount, 1);

    departures.add('kuba');
    await Future<void>.delayed(Duration.zero);
    expect(controller.riderCount, 0);
    controller.dispose();
  });

  test('alert leci glosem raz, a wyciszenie go zatrzymuje', () async {
    final transport = _Transport();
    final positions = _Positions();
    final speaker = _Speaker();
    final controller = _controller(
      transport: transport,
      positions: positions,
      speaker: speaker,
    );
    await controller.join();

    // Jestem tutaj, kolega osiem kilometrow dalej - to jest odpadniecie.
    positions.controller.add(_at(50.0, 20.0, speed: 20));
    await Future<void>.delayed(Duration.zero);
    for (var i = 0; i < 4; i++) {
      transport.deliver(GroupMessage(
        riderId: 'kuba',
        position: const LatLng(50.08, 20.0),
        at: DateTime.now(),
        label: 'ku',
      ));
      await Future<void>.delayed(Duration.zero);
    }

    expect(speaker.said.where((s) => s.contains('odpadł')), hasLength(1));
    controller.dispose();
  });

  test('wyciszona grupa nic nie mowi', () async {
    final transport = _Transport();
    final positions = _Positions();
    final speaker = _Speaker();
    final controller = _controller(
      transport: transport,
      positions: positions,
      speaker: speaker,
      spoken: false,
    );
    await controller.join();

    positions.controller.add(_at(50.0, 20.0, speed: 20));
    await Future<void>.delayed(Duration.zero);
    for (var i = 0; i < 4; i++) {
      transport.deliver(GroupMessage(
        riderId: 'kuba',
        position: const LatLng(50.08, 20.0),
        at: DateTime.now(),
      ));
      await Future<void>.delayed(Duration.zero);
    }

    expect(speaker.said, isEmpty);
    // Ale na ekranie alert ma byc - wyciszenie dotyczy glosu, nie wiedzy.
    expect(controller.recentAlerts, isNotEmpty);
    controller.dispose();
  });

  test('po powrocie zasiegu ostatnia pozycja idzie od razu', () async {
    final transport = _Transport();
    final positions = _Positions();
    final status = StreamController<GroupLinkState>.broadcast();
    final controller = _controller(
      transport: transport,
      positions: positions,
      status: status.stream,
    );
    await controller.join();

    positions.controller.add(_at(50.0, 20.0, speed: 20));
    await Future<void>.delayed(Duration.zero);
    expect(transport.published, hasLength(1));

    status.add(const GroupLinkState(false, GroupLinkProblem.disconnected));
    await Future<void>.delayed(Duration.zero);
    expect(controller.linkProblem, GroupLinkProblem.disconnected);
    expect(controller.linkMessage, contains('Brak połączenia z grupą'));

    status.add(const GroupLinkState(true, null));
    await Future<void>.delayed(Duration.zero);

    // Bez tego koledzy czekaliby na nas do najblizszego heartbeatu.
    expect(transport.published, hasLength(2));
    expect(transport.published[1].$2, transport.published[0].$2);
    controller.dispose();
  });

  test('wyjscie z grupy zegna sie, zanim sie rozlaczy', () async {
    final transport = _Transport();
    final positions = _Positions();
    final background = <bool>[];
    final controller = _controller(
      transport: transport,
      positions: positions,
      background: background,
    );
    await controller.join();
    await controller.leave();

    expect(
      jsonDecode(transport.published.last.$2),
      containsPair('_type', 'lwt'),
    );
    expect(transport.connected, isFalse);
    // Pozycja w tle wstaje z grupa i gasnie razem z nia.
    expect(background, [true, false]);
    controller.dispose();
  });

  test('brak zgody na lokalizacje konczy sie zdaniem, nie wywrotka', () async {
    final controller = _controller(
      transport: _Transport(),
      positions: _Positions(permission: false),
    );
    expect(await controller.join(), isFalse);
    expect(controller.error, contains('koledzy nie zobaczą'));
    controller.dispose();
  });

  test('platforma bez kanalu lokalizacji tez', () async {
    final controller = _controller(
      transport: _Transport(),
      positions: _Positions(throws: true),
    );
    expect(await controller.join(), isFalse);
    expect(controller.error, contains('nie udostępnia pozycji'));
    controller.dispose();
  });
}
