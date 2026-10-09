import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:moto_core/moto_core.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:typed_data/typed_data.dart' show Uint8Buffer;

/// Stan połączenia z brokerem, tak jak go ma pokazać ekran.
class GroupLinkState {
  const GroupLinkState(this.connected, this.problem);

  final bool connected;

  /// Co jest nie tak z połączeniem albo `null`, gdy nie ma o czym mówić.
  /// Przyczynę zna ta warstwa, zdanie składa `text/` — ekran ma pokazać
  /// powód, a nie tłumaczyć wyjątków biblioteki.
  final GroupLinkProblem? problem;
}

/// Powód, dla którego grupa nie widzi naszej pozycji.
enum GroupLinkProblem {
  /// Połączenie było i zerwało się — biblioteka ponawia sama.
  disconnected,

  /// Nie udało się połączyć z brokerem.
  unreachable,
}

/// Jazda w grupie po MQTT nad WebSocketem.
///
/// Implementacja [GroupTransport] z rdzenia. Cała wiedza o brokerze siedzi
/// tutaj: rdzeń zna wyłącznie „wyślij ładunek na temat" i „oto cudza
/// pozycja", dzięki czemu kadencja publikacji, kolumna i alerty testują się
/// bez sieci.
class MqttGroupTransport implements GroupTransport {
  MqttGroupTransport({
    this.willTopic,
    this.keepAliveS = _keepAliveS,
  });

  /// Mój temat — na niego broker wyśle „ostatnią wolę", gdy połączenie
  /// urwie się bez pożegnania (bateria, wyłączony telefon, martwy tunel).
  final String? willTopic;

  /// Broker stoi z `max_keepalive 120`, ale bindowanie NAT w sieci komórkowej
  /// potrafi paść dużo wcześniej. 45 s mieści się pod jednym i drugim.
  final int keepAliveS;
  static const _keepAliveS = 45;

  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _sub;

  final _messages = StreamController<GroupMessage>.broadcast();
  final _departures = StreamController<String>.broadcast();
  final _status = StreamController<GroupLinkState>.broadcast();

  @override
  Stream<GroupMessage> messages() => _messages.stream;

  /// Uczestnicy, którzy właśnie wyszli — z pożegnania albo z „ostatniej woli"
  /// brokera.
  ///
  /// Świadomie **poza** interfejsem [GroupTransport]: rdzeń nie ma poznać ani
  /// MQTT, ani pojęcia last will. Kontroler woła na tym `GroupSession.remove`,
  /// dzięki czemu ktoś, kto jawnie wyszedł z grupy, znika od razu, zamiast
  /// wisieć na mapie przez kwadrans do `forgetAfterS`.
  Stream<String> get departures => _departures.stream;

  Stream<GroupLinkState> get status => _status.stream;

  @override
  bool get connected =>
      _client?.connectionStatus?.state == MqttConnectionState.connected;

  @override
  Future<void> connect({
    required Uri broker,
    required String clientId,
    required String topicFilter,
  }) async {
    await disconnect();

    final client = MqttServerClient.withPort(
      brokerUrl(broker),
      clientId,
      brokerPort(broker),
    );
    _client = client;
    client.useWebSocket = true;
    // Domyślna lista podprotokołów zawiera „mqttv3.1", którego Mosquitto na
    // listenerze `protocol websockets` odrzuca już w handshake'u - a błąd
    // mówi tylko tyle, że połączenie nie wstało. To jest najczęstsza przyczyna
    // „działa po 1883, nie działa przez Caddy".
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    client.setProtocolV311();
    client.keepAlivePeriod = keepAliveS;
    client.autoReconnect = true;
    client.resubscribeOnAutoReconnect = true;
    client.onConnected = () => _report(true, null);
    client.onDisconnected =
        () => _report(false, GroupLinkProblem.disconnected);
    client.onAutoReconnect =
        () => _report(false, GroupLinkProblem.disconnected);
    client.onAutoReconnected = () => _report(true, null);

    // Sesja czysta, bo broker stoi z `persistence false` - sesja trwała nie
    // przechowa niczego poza `persistent_client_expiration` w RAM-ie.
    // Keepalive idzie przez `keepAlivePeriod` klienta (wyżej), a nie przez
    // wiadomość CONNECT - w tej wersji biblioteki `keepAliveFor` jest już
    // tylko aliasem i sypie ostrzeżeniem.
    var message =
        MqttConnectMessage().withClientIdentifier(clientId).startClean();
    final will = willTopic;
    if (will != null) {
      // Ładunek w formacie OwnTracks, żeby klienci zapasowi widzieli to samo,
      // co my. `GroupMessage.decode` odrzuca go po `_type` - i tak ma być:
      // pożegnanie nie jest pozycją i nie ma trafić na mapę.
      message = message
          .withWillTopic(will)
          .withWillMessage(farewellPayload())
          .withWillQos(MqttQos.atMostOnce);
    }
    client.connectionMessage = message;

    try {
      await client.connect();
    } on Object catch (e) {
      // Brak zasięgu przy dołączaniu nie kończy sesji: `autoReconnect` chodzi
      // dalej, a ekran mówi wprost, że inni nas na razie nie widzą.
      _report(false, GroupLinkProblem.unreachable);
      throw GroupTransportException(GroupLinkProblem.unreachable, e);
    }

    client.subscribe(topicFilter, MqttQos.atMostOnce);
    _sub = client.updates?.listen(_onUpdates);
  }

  @override
  Future<void> publish(String topic, String payload) async {
    final client = _client;
    // Rozłączeni nie kolejkujemy i nie rzucamy. Nowa pozycja przyjdzie za
    // kilkanaście sekund, a kolejka pozycji sprzed dwóch minut jest gorsza
    // niż ich brak - na mapie wygląda jak jazda, której nie było.
    if (client == null || !connected) return;
    client.publishMessage(topic, MqttQos.atMostOnce, _bytes(payload));
  }

  /// Pożegnanie wysłane **jawnie**, zanim się rozłączymy. Bez tego wisimy
  /// kolegom na mapie do `forgetAfterS`, czyli kwadrans po zjechaniu do domu.
  Future<void> sayGoodbye() async {
    final topic = willTopic;
    if (topic == null) return;
    await publish(topic, farewellPayload());
  }

  @override
  Future<void> disconnect() async {
    await _sub?.cancel();
    _sub = null;
    final client = _client;
    _client = null;
    if (client == null) return;
    // `autoReconnect` musi zgasnąć przed rozłączeniem, inaczej biblioteka
    // wstaje z powrotem po naszym własnym `disconnect`.
    client.autoReconnect = false;
    client.onDisconnected = null;
    client.disconnect();
    _report(false, null);
  }

  Future<void> close() async {
    await disconnect();
    await _messages.close();
    await _departures.close();
    await _status.close();
  }

  void _onUpdates(List<MqttReceivedMessage<MqttMessage>> updates) {
    for (final received in updates) {
      final payload = received.payload;
      if (payload is! MqttPublishMessage) continue;
      final text = MqttPublishPayload.bytesToStringAsString(
        payload.payload.message,
      );
      final topic = received.topic;

      final departed = departedRider(topic, text);
      if (departed != null) {
        if (!_departures.isClosed) _departures.add(departed);
        continue;
      }

      final message = GroupMessage.decode(topic: topic, payload: text);
      if (message != null && !_messages.isClosed) _messages.add(message);
    }
  }

  void _report(bool up, GroupLinkProblem? problem) {
    if (!_status.isClosed) _status.add(GroupLinkState(up, problem));
  }

  static Uint8Buffer _bytes(String payload) =>
      Uint8Buffer()..addAll(utf8.encode(payload));
}

/// Awaria po stronie brokera, z powodem do pokazania.
class GroupTransportException implements Exception {
  const GroupTransportException(this.problem, [this.cause]);

  final GroupLinkProblem problem;
  final Object? cause;

  @override
  String toString() => 'GroupTransportException: ${problem.name} ($cause)';
}

/// Adres dla `mqtt_client` — bez portu, bo ten idzie osobnym argumentem
/// (biblioteka i tak wstawia go z powrotem przez `Uri.replace`).
String brokerUrl(Uri broker) {
  final path = broker.path.isEmpty ? '' : broker.path;
  return '${broker.scheme}://${broker.host}$path';
}

/// Port brokera. Adres bez jawnego portu znaczy „standardowy dla schematu" —
/// instancja pod Caddym na 443 nie musi go wypisywać.
int brokerPort(Uri broker) =>
    broker.hasPort ? broker.port : (broker.scheme == 'wss' ? 443 : 80);

/// Identyfikator klienta MQTT — **nie** to samo, co identyfikator uczestnika.
///
/// Broker rozłącza dwóch klientów o tym samym identyfikatorze, więc doklejamy
/// losowy człon. Losujemy go **raz na dołączenie do grupy**, a nie na każdą
/// próbę połączenia: dzięki temu ponowienie po tunelu wykopuje własnego ducha
/// sprzed rozłączenia, ale dwa telefony tej samej osoby nie wykopują się
/// nawzajem w nieskończoność. Kim jestem, mówi temat, a nie to pole.
String groupClientId(String riderId, {Random? random}) {
  const alfabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final rng = random ?? Random.secure();
  final nonce = String.fromCharCodes([
    for (var i = 0; i < 6; i++) alfabet.codeUnitAt(rng.nextInt(alfabet.length)),
  ]);
  return 'mr-$riderId-$nonce';
}

/// Ładunek pożegnania. Format OwnTracks, żeby klienci zapasowi go rozumieli.
String farewellPayload({DateTime? at}) => jsonEncode({
      '_type': 'lwt',
      'tst': (at ?? DateTime.now()).toUtc().millisecondsSinceEpoch ~/ 1000,
    });

/// Czy to wiadomość „wychodzę z grupy". Zwraca identyfikatora uczestnika
/// albo `null`, gdy to nie jest pożegnanie.
///
/// Obsługujemy `lwt` (od brokera, gdy ktoś zniknął bez słowa) i `bye`
/// (wysłane jawnie przy wyjściu). Śmieci odsiewamy cicho, tak samo jak
/// `GroupMessage.decode` - temat jest publiczny dla każdego, kto ma link.
String? departedRider(String topic, String payload) {
  final riderId = GroupMessage.riderFromTopic(topic);
  if (riderId == null) return null;
  final Object? parsed;
  try {
    parsed = jsonDecode(payload);
  } on FormatException {
    return null;
  }
  if (parsed is! Map) return null;
  final type = parsed['_type'];
  return (type == 'lwt' || type == 'bye') ? riderId : null;
}
