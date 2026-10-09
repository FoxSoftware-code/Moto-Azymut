import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_router/src/navigation/position_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('grupa i nawigacja dzielą jeden strumień GPS', () async {
    // Po stronie natywnej kanał ma jednego odbiorcę. Drugi „listen”
    // podmieniał odbiorcę, a „cancel” nawigacji wyłączał GPS także grupie —
    // złapane na symulatorze iOS. Platforma ma zobaczyć jeden start
    // i jeden stop, dopiero po odejściu ostatniego słuchacza.
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('org.motorouter/location'),
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('org.motorouter/location'), null));

    const source = LocationManagerPositionSource();
    final group = source.positions().listen((_) {});
    final navigation = source.positions().listen((_) {});
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['listen']);

    await navigation.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['listen'], reason: 'grupa dalej słucha');

    await group.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['listen', 'cancel']);
  });
}
