import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_azymut/src/routing/valhalla_ffi_actor.dart';

/// Izolata udawana: ten sam protokół, ta sama kolejność wiadomości, tylko
/// bez biblioteki natywnej. Dzięki temu logika, w której realnie robi się
/// błędy — dopasowanie odpowiedzi do zapytania, timeout, śmierć izolaty —
/// ma testy na maszynie, na której `flutter test` w ogóle chodzi.
class _FakeWorker {
  _FakeWorker({this.failWith, this.silent = false, this.dieAfter});

  /// Silnik nie wstaje (brak kafli, kafle z innej wersji).
  final String? failWith;

  /// Wstaje, ale nie odpowiada — sprawdzenie timeoutu.
  final bool silent;

  /// Po ilu trasach izolata pada.
  final int? dieAfter;

  final requests = <String>[];
  ReceivePort? _port;
  int _served = 0;

  Future<void> spawn(List<Object?> boot) async {
    final owner = boot[0] as SendPort;
    if (failWith != null) {
      owner.send(['failed', failWith]);
      return;
    }
    final port = ReceivePort();
    _port = port;
    port.listen((message) {
      final kind = (message as List)[0];
      if (kind != 'route') {
        port.close();
        return;
      }
      final id = message[1] as int;
      requests.add(message[2] as String);
      if (silent) return;
      if (dieAfter != null && _served >= dieAfter!) {
        owner.send(['failed', 'izolata padła']);
        return;
      }
      _served++;
      owner.send(['reply', id, '{"id":$id}']);
    });
    owner.send(['ready', port.sendPort]);
  }

  void close() => _port?.close();
}

void main() {
  test('aktor wstaje i dopasowuje odpowiedzi do zapytań', () async {
    final worker = _FakeWorker();
    final actor = await ValhallaFfiActor.start(
      configJson: '{}',
      spawn: worker.spawn,
    );
    addTearDown(actor.dispose);

    expect(actor.ready, isTrue);
    // Dwie trasy naraz: odpowiedź musi trafić do właściwego zapytania,
    // a nie do tego, które akurat czeka najdłużej.
    final both = await Future.wait([
      actor.route('{"a":1}'),
      actor.route('{"a":2}'),
    ]);
    expect(both, ['{"id":0}', '{"id":1}']);
    expect(worker.requests, ['{"a":1}', '{"a":2}']);
  });

  test('silnik, który nie wstał, to ValhallaUnavailable, a nie błąd trasy',
      () async {
    final worker = _FakeWorker(failWith: 'kafle z innej wersji');
    await expectLater(
      ValhallaFfiActor.start(configJson: '{}', spawn: worker.spawn),
      throwsA(isA<ValhallaUnavailable>().having(
        (e) => e.message,
        'message',
        contains('kafle z innej wersji'),
      )),
    );
  });

  test('milczący silnik kończy się timeoutem i zabiera ze sobą aktora',
      () async {
    final worker = _FakeWorker(silent: true);
    addTearDown(worker.close);
    final actor = await ValhallaFfiActor.start(
      configJson: '{}',
      spawn: worker.spawn,
      timeout: const Duration(milliseconds: 50),
    );

    await expectLater(actor.route('{}'), throwsA(isA<ValhallaUnavailable>()));
    // Uchwyt jest jeden i obsługuje zapytania po kolei: skoro utknął, to
    // następne trasy nie mają na co czekać.
    expect(actor.ready, isFalse);
    expect(() => actor.route('{}'), throwsA(isA<ValhallaUnavailable>()));
  });

  test('śmierć izolaty odblokowuje wiszącą trasę', () async {
    final worker = _FakeWorker(dieAfter: 0);
    addTearDown(worker.close);
    final actor = await ValhallaFfiActor.start(
      configJson: '{}',
      spawn: worker.spawn,
    );

    await expectLater(actor.route('{}'), throwsA(isA<ValhallaUnavailable>()));
    expect(actor.ready, isFalse);
  });

  test('dispose jest idempotentny i nie rzuca po śmierci izolaty', () async {
    final worker = _FakeWorker();
    final actor = await ValhallaFfiActor.start(
      configJson: '{}',
      spawn: worker.spawn,
    );

    actor.dispose();
    expect(actor.ready, isFalse);
    expect(actor.dispose, returnsNormally);
  });

  test('nieudany start izolaty to brak silnika, nie wyjątek z dna Darta',
      () async {
    await expectLater(
      ValhallaFfiActor.start(
        configJson: '{}',
        spawn: (_) => throw StateError('brak pamięci'),
      ),
      throwsA(isA<ValhallaUnavailable>()),
    );
  });
}
