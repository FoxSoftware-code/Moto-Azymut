import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:moto_core/moto_core.dart';

/// Cztery symbole z `libvalhalla_ffi.so`, opakowane w Dart.
///
/// Ta klasa **nie zna izolat** i nie pilnuje wątków — pilnuje ich
/// [ValhallaFfiActor], bo `actor_t` po stronie C++ nie jest bezpieczny
/// wątkowo. Tutaj jest wyłącznie tłumaczenie typów i własność pamięci.
class ValhallaBindings {
  ValhallaBindings._(this._library);

  final DynamicLibrary _library;

  /// Na Androidzie biblioteka jest osobnym plikiem w APK, na iOS wchodzi
  /// statycznie do binarki aplikacji — stąd dwie drogi otwarcia.
  static DynamicLibrary _open() => Platform.isAndroid
      ? DynamicLibrary.open('libvalhalla_ffi.so')
      : DynamicLibrary.process();

  /// Otwiera bibliotekę albo mówi, że jej nie ma.
  ///
  /// Brak biblioteki to **nie** błąd trasy: aplikacja zbudowana bez
  /// submodułów jest poprawną aplikacją, tylko bez silnika offline.
  static ValhallaBindings open() {
    try {
      final library = _open();
      final bindings = ValhallaBindings._(library);
      // Same symbole, bez tworzenia aktora: to sprawdza, czy .so jest tym
      // .so, a nie starą wersją bez któregoś z wywołań.
      bindings._create;
      bindings._route;
      bindings._free;
      bindings._destroy;
      return bindings;
    } on Object catch (e) {
      throw ValhallaUnavailable('nie udało się otworzyć biblioteki silnika ($e)');
    }
  }

  /// Czy biblioteka w ogóle jest. Tanie: nie tworzy aktora i nie czyta kafli.
  static bool available() {
    try {
      open();
      return true;
    } on ValhallaUnavailable {
      return false;
    }
  }

  late final _create = _library.lookupFunction<
      Pointer<Void> Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>),
      Pointer<Void> Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>)>(
    'valhalla_ffi_create',
  );

  late final _route = _library.lookupFunction<
      Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>),
      Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>)>('valhalla_ffi_route');

  late final _free = _library.lookupFunction<Void Function(Pointer<Utf8>),
      void Function(Pointer<Utf8>)>('valhalla_ffi_free');

  late final _destroy = _library.lookupFunction<Void Function(Pointer<Void>),
      void Function(Pointer<Void>)>('valhalla_ffi_destroy');

  /// Tworzy aktora. Rzuca [ValhallaUnavailable], gdy silnik nie wstał —
  /// najczęściej dlatego, że tar z kaflami jest niepełny albo z innej
  /// wersji Valhalli.
  Pointer<Void> create(String configJson) {
    final config = configJson.toNativeUtf8();
    final error = calloc<Pointer<Utf8>>();
    try {
      final handle = _create(config, error);
      if (handle != nullptr) return handle;
      final message = error.value == nullptr ? 'silnik nie wstał' : _take(error.value);
      throw ValhallaUnavailable(message);
    } finally {
      calloc.free(config);
      calloc.free(error);
    }
  }

  /// Liczy trasę. Wynik to JSON Valhalli — także wtedy, gdy niesie `error_code`.
  String route(Pointer<Void> handle, String requestJson) {
    final request = requestJson.toNativeUtf8();
    try {
      final reply = _route(handle, request);
      if (reply == nullptr) {
        throw const ValhallaUnavailable('silnik nie oddał odpowiedzi');
      }
      return _take(reply);
    } finally {
      calloc.free(request);
    }
  }

  void destroy(Pointer<Void> handle) => _destroy(handle);

  /// Przepisuje string na stronę Darta i oddaje pamięć **tą samą drogą**,
  /// którą przyszła: `valhalla_ffi_free`, nigdy `calloc.free`. Alokator ma
  /// być jeden, inaczej błąd wyjdzie dopiero na urządzeniu i losowo.
  String _take(Pointer<Utf8> pointer) {
    try {
      return pointer.toDartString();
    } finally {
      _free(pointer);
    }
  }
}
