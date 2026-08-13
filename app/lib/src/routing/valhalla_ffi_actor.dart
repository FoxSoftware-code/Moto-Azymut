import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';

import 'package:moto_core/moto_core.dart';

import 'valhalla_bindings.dart';

/// Jak powstaje izolata robocza. Podmieniane w testach, żeby cały protokół
/// (kolejkowanie, dopasowanie odpowiedzi, timeout, śmierć izolaty) dał się
/// sprawdzić bez biblioteki natywnej — czyli na maszynie, na której
/// `flutter test` w ogóle chodzi.
typedef ValhallaSpawn = Future<void> Function(List<Object?> boot);

/// Silnik Valhalli działający w tym samym procesie, w **izolacie roboczej**.
///
/// Uchwyt `actor_t` nie jest bezpieczny wątkowo, a liczenie trasy zajmuje
/// setki milisekund — obie rzeczy prowadzą do tego samego wniosku: uchwyt
/// powstaje w izolacie roboczej i nigdy jej nie opuszcza. Przez port lecą
/// wyłącznie stringi i liczby, żaden `Pointer`.
class ValhallaFfiActor implements ValhallaActor {
  ValhallaFfiActor._(this._replies, this._worker, this._timeout);

  final ReceivePort _replies;
  final SendPort _worker;
  final Duration _timeout;

  final Map<int, Completer<String>> _pending = {};
  int _nextId = 0;
  bool _ready = true;

  @override
  bool get ready => _ready;

  /// Czy w tej wersji aplikacji jest w ogóle biblioteka natywna.
  ///
  /// Tanie i osobne od [start], bo UI musi umieć powiedzieć „ta wersja
  /// aplikacji nie ma silnika” inaczej niż „nie pobrałeś pliku routingu”.
  static bool libraryAvailable() => ValhallaBindings.available();

  /// Wstaje z kaflami spod [tarPath].
  ///
  /// Rzuca [ValhallaUnavailable], gdy biblioteki nie ma albo kafle są nie te —
  /// czyli zawsze wtedy, gdy problemem jest **narzędzie**, a nie trasa.
  static Future<ValhallaFfiActor> start({
    required String configJson,
    Duration timeout = const Duration(seconds: 30),
    ValhallaSpawn spawn = _spawnIsolate,
  }) async {
    final replies = ReceivePort();
    final started = Completer<ValhallaFfiActor>();
    late final StreamSubscription<dynamic> sub;
    ValhallaFfiActor? actor;

    sub = replies.listen((message) {
      // Wiadomość spoza protokołu znaczy, że izolata padła: `onExit` przysyła
      // null, `onError` parę [błąd, stos]. Jedno i drugie kończy tak samo -
      // silnika nie ma, a wiszące trasy trzeba odblokować.
      final kind = message is List && message.isNotEmpty ? message[0] : null;
      switch (kind) {
        case 'ready':
          actor = ValhallaFfiActor._(replies, message[1] as SendPort, timeout);
          started.complete(actor);
        case 'reply':
          actor?._complete(message[1] as int, message[2] as String);
        case 'failed':
          final why = message.length > 1 ? '${message[1]}' : 'silnik nie wstał';
          if (!started.isCompleted) {
            started.completeError(ValhallaUnavailable(why));
            unawaited(sub.cancel());
            replies.close();
          } else {
            actor?._die(why);
          }
        default:
          if (!started.isCompleted) {
            started.completeError(
              const ValhallaUnavailable('izolata silnika nie wstała'),
            );
            unawaited(sub.cancel());
            replies.close();
          } else {
            actor?._die('izolata silnika przestała działać');
          }
      }
    });

    try {
      await spawn([replies.sendPort, configJson]);
    } on Object catch (e) {
      unawaited(sub.cancel());
      replies.close();
      throw ValhallaUnavailable('nie udało się uruchomić silnika ($e)');
    }
    return started.future;
  }

  @override
  Future<String> route(String requestJson) {
    if (!_ready) {
      throw const ValhallaUnavailable('silnik został zatrzymany');
    }
    final id = _nextId++;
    final completer = Completer<String>();
    _pending[id] = completer;
    _worker.send(['route', id, requestJson]);

    // Timeout kończy nie tylko tę trasę, ale i aktora. Uchwyt jest jeden
    // i obsługuje zapytania po kolei — jeśli utknął, następne i tak nie
    // doczekają się odpowiedzi, a użytkownik wolałby usłyszeć „silnik
    // padł" raz niż czekać po trzydzieści sekund na każdą próbę.
    return completer.future.timeout(_timeout, onTimeout: () {
      _die('silnik nie odpowiedział przez ${_timeout.inSeconds} s');
      throw ValhallaUnavailable(
        'silnik nie odpowiedział przez ${_timeout.inSeconds} s',
      );
    });
  }

  void _complete(int id, String reply) => _pending.remove(id)?.complete(reply);

  /// Aktor przestaje istnieć: wiszące trasy dostają odpowiedź, `ready`
  /// wraca na `false`, a kompozyt przy następnej trasie sam wybierze
  /// instancję, o ile jest zasięg.
  void _die(String why) {
    if (!_ready) return;
    _ready = false;
    final waiting = List.of(_pending.values);
    _pending.clear();
    for (final completer in waiting) {
      if (!completer.isCompleted) {
        completer.completeError(ValhallaUnavailable(why));
      }
    }
    _replies.close();
  }

  /// Zatrzymuje izolatę. Wołane przy zmianie regionu i przy zamknięciu
  /// aplikacji; odporne na to, że izolaty już nie ma.
  void dispose() {
    if (_ready) {
      try {
        _worker.send(const ['stop']);
      } on Object catch (_) {
        // Izolata mogła paść wcześniej — to nie jest powód, żeby zamykanie
        // aplikacji rzuciło wyjątkiem.
      }
    }
    _die('silnik został zatrzymany');
  }
}

Future<void> _spawnIsolate(List<Object?> boot) =>
    Isolate.spawn(valhallaWorkerMain, boot,
        onExit: boot[0] as SendPort, onError: boot[0] as SendPort);

/// Wnętrze izolaty roboczej: tworzy aktora i odpowiada na zapytania.
///
/// Publiczne, bo `Isolate.spawn` przyjmuje wyłącznie funkcje najwyższego
/// poziomu — nie dlatego, że ktokolwiek ma to wołać sam.
void valhallaWorkerMain(List<Object?> boot) {
  final owner = boot[0] as SendPort;
  final configJson = boot[1] as String;

  final ValhallaBindings bindings;
  final Pointer<Void> handle;
  try {
    bindings = ValhallaBindings.open();
    handle = bindings.create(configJson);
  } on ValhallaUnavailable catch (e) {
    owner.send(['failed', e.message]);
    return;
  } on Object catch (e) {
    owner.send(['failed', '$e']);
    return;
  }

  final requests = ReceivePort();
  owner.send(['ready', requests.sendPort]);

  requests.listen((message) {
    final kind = message is List && message.isNotEmpty ? message[0] : 'stop';
    if (kind == 'route') {
      final id = message[1] as int;
      final request = message[2] as String;
      try {
        owner.send(['reply', id, bindings.route(handle, request)]);
      } on Object catch (e) {
        // Skorupa C zamienia błędy silnika na odpowiedź z `error_code`,
        // więc tu zostaje tylko awaria samego wywołania.
        owner.send(['failed', '$e']);
      }
      return;
    }
    bindings.destroy(handle);
    requests.close();
    Isolate.exit();
  });
}
