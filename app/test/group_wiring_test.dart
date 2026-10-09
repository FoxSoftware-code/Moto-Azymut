import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_azymut/src/data/instance_config.dart';
import 'package:moto_azymut/src/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

InstanceConfig _instance({
  String base = 'http://192.168.1.10:8080',
  bool groupRide = true,
  String? mqtt = '/mqtt',
}) =>
    InstanceConfig(
      baseUrl: Uri.parse(base),
      capabilities: {'group_ride': groupRide},
      endpoints: {if (mqtt != null) 'mqtt_ws': mqtt},
    );

void main() {
  group('adres brokera grupy', () {
    test('instancja domowa po http daje ws z zachowanym portem', () {
      expect(
        _instance().groupBrokerUri().toString(),
        'ws://192.168.1.10:8080/mqtt',
      );
    });

    test('instancja po https daje wss', () {
      expect(
        _instance(base: 'https://moto.example.org').groupBrokerUri().toString(),
        'wss://moto.example.org/mqtt',
      );
    });

    test('instancja pod podścieżką nie gubi prefiksu', () {
      expect(
        _instance(base: 'https://example.org/moto').groupBrokerUri().toString(),
        'wss://example.org/moto/mqtt',
      );
    });

    test('pełny adres z instance.json wygrywa z wyprowadzaniem schematu', () {
      expect(
        _instance(mqtt: 'wss://broker.example.org:8443/mqtt')
            .groupBrokerUri()
            .toString(),
        'wss://broker.example.org:8443/mqtt',
      );
    });

    test('bez zdolności group_ride nie ma brokera', () {
      expect(_instance(groupRide: false).groupBrokerUri(), isNull);
    });

    test('zdolność bez endpointu też nie wystarcza', () {
      expect(_instance(mqtt: null).groupBrokerUri(), isNull);
    });

    // Instancja mogłaby wskazać cokolwiek; pozycja ma iść tam, gdzie po
    // adresie widać, że idzie. To ten sam warunek, co w GroupInvite.parse.
    test('broker po innym protokole niż WebSocket jest odrzucany', () {
      expect(_instance(mqtt: 'mqtt://broker.example.org:1883').groupBrokerUri(),
          isNull);
    });

    test('adres nadaje się dla GroupInvite', () {
      final invite = GroupInvite(
        broker: _instance().groupBrokerUri()!,
        topicId: 'abc123',
        expiresAt: DateTime.utc(2026, 8, 12, 20),
      );
      expect(GroupInvite.parse(invite.toUri().toString()).broker,
          invite.broker);
    });
  });

  group('tożsamość uczestnika', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('identyfikator jest stały między odczytami', () async {
      final store = await SettingsStore.open();
      expect(store.riderId, store.riderId);
      expect(store.riderId, isNotEmpty);
    });

    test('identyfikator przechodzi przez temat MQTT bez zmiany', () async {
      final store = await SettingsStore.open();
      expect(GroupInvite.sanitizeRiderId(store.riderId), store.riderId);
    });

    test('etykieta ma dwa znaki, także gdy wpisano więcej', () async {
      final store = await SettingsStore.open();
      await store.setRiderLabel('Kubuś');
      expect(store.riderLabel, 'Ku');
    });

    test('alerty grupy są domyślnie czytane głosem', () async {
      final store = await SettingsStore.open();
      expect(store.groupSpoken, isTrue);
      await store.setGroupSpoken(false);
      expect(store.groupSpoken, isFalse);
    });
  });
}
