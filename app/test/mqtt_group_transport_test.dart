import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/group/mqtt_group_transport.dart';

void main() {
  group('adres brokera dla mqtt_client', () {
    test('port jawny wchodzi osobnym argumentem, a nie w adresie', () {
      final broker = Uri.parse('ws://192.168.1.10:8080/mqtt');
      expect(brokerUrl(broker), 'ws://192.168.1.10/mqtt');
      expect(brokerPort(broker), 8080);
    });

    test('brak portu znaczy standardowy dla schematu', () {
      expect(brokerPort(Uri.parse('wss://moto.example.org/mqtt')), 443);
      expect(brokerPort(Uri.parse('ws://moto.example.org/mqtt')), 80);
    });

    test('podścieżka instancji zostaje w adresie', () {
      expect(
        brokerUrl(Uri.parse('wss://example.org/moto/mqtt')),
        'wss://example.org/moto/mqtt',
      );
    });
  });

  group('identyfikator klienta', () {
    test('niesie identyfikator uczestnika i losowy człon', () {
      final id = groupClientId('kuba', random: Random(1));
      expect(id, startsWith('mr-kuba-'));
      expect(id.length, 'mr-kuba-'.length + 6);
    });

    // Dwa telefony tej samej osoby nie mogą wykopywać się nawzajem w pętli.
    test('dwa dołączenia tej samej osoby dają różne identyfikatory', () {
      expect(groupClientId('kuba'), isNot(groupClientId('kuba')));
    });
  });

  group('pożegnania', () {
    test('ostatnia wola brokera usuwa uczestnika', () {
      expect(
        departedRider('grupa/abc123/kuba', farewellPayload()),
        'kuba',
      );
    });

    test('jawne wyjście z grupy też', () {
      expect(
        departedRider('grupa/abc123/kuba', jsonEncode({'_type': 'bye'})),
        'kuba',
      );
    });

    test('pozycja nie jest pożegnaniem', () {
      final position = GroupMessage(
        riderId: 'kuba',
        position: const LatLng(50.1, 20.2),
        at: DateTime.utc(2026, 8, 12, 10),
      ).encode();
      expect(departedRider('grupa/abc123/kuba', position), isNull);
    });

    // Temat jest publiczny dla każdego, kto ma link - śmieci na nim są
    // normalnym stanem świata, a nie awarią.
    test('śmieci i cudzy temat wypadają cicho', () {
      expect(departedRider('grupa/abc123/kuba', 'nie-json'), isNull);
      expect(departedRider('cos/innego/kuba', farewellPayload()), isNull);
    });

    test('pożegnanie mieści się w pakiecie brokera', () {
      expect(
        utf8.encode(farewellPayload()).length,
        lessThanOrEqualTo(GroupMessage.maxPacketBytes),
      );
    });

    // Rdzeń nie ma pokazywać pożegnania jako pozycji - stąd osobny strumień.
    test('rdzeń nie bierze pożegnania za pozycję', () {
      expect(
        GroupMessage.decode(
          topic: 'grupa/abc123/kuba',
          payload: farewellPayload(),
        ),
        isNull,
      );
    });
  });
}
