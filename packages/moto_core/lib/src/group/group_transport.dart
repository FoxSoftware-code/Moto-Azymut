import 'group_message.dart';

/// Połączenie z brokerem grupy.
///
/// Abstrakcja jest tu z tego samego powodu, co `HttpTransport` przy routingu
/// i `ValhallaActor` przy silniku offline: rdzeń nie zna MQTT, nie zna
/// gniazd i nie zna Fluttera, a mimo to cała logika grupy — kadencja
/// publikacji, wygaszanie uczestników, alerty — testuje się bez brokera.
abstract class GroupTransport {
  /// Podłącza się i zaczyna słuchać tematu grupy.
  ///
  /// [clientId] jest jawny, bo broker rozłącza dwóch klientów o tym samym
  /// identyfikatorze — a dwa telefony tego samego uczestnika (albo restart
  /// aplikacji w tunelu) to normalna sytuacja, nie wyjątek.
  Future<void> connect({
    required Uri broker,
    required String clientId,
    required String topicFilter,
  });

  /// Publikuje pozycję. Bez `retain`: broker stoi z `retain_available false`,
  /// a i tak nikt nie ma dostawać cudzej pozycji sprzed godziny przy wejściu
  /// do grupy.
  Future<void> publish(String topic, String payload);

  /// Wiadomości z tematu grupy, już rozebrane. Śmieci nie dochodzą tutaj —
  /// odsiewa je [GroupMessage.decode].
  Stream<GroupMessage> messages();

  /// Czy połączenie stoi. `false` w trakcie ponawiania.
  bool get connected;

  Future<void> disconnect();
}
