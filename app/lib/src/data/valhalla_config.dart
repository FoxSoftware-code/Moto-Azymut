import 'package:flutter/services.dart';

/// Konfiguracja silnika na telefonie.
///
/// Plik jest **wygenerowany** przez `valhalla_build_config` z wersji
/// przypiętej w `app/native/VALHALLA_VERSION` i leży w repo, bo F-Droid
/// buduje bez sieci. Różni się od serwerowej trzema rzeczami, i każda
/// z nich jest decyzją, a nie kosmetyką:
///
/// - nie ma `tile_dir` — telefon czyta wyłącznie archiwum przez mmap,
///   a zostawiona ścieżka katalogu kazałaby silnikowi szukać kafli obok
///   tara i przy ich braku milczeć zamiast powiedzieć, że ich nie ma;
/// - `max_cache_size` to 64 MB zamiast serwerowego gigabajta — obok
///   pracuje mapa, która też chce pamięci;
/// - logowanie jest wyłączone: na telefonie nie ma go kto czytać,
///   a kosztuje przy każdym manewrze.
class ValhallaConfig {
  const ValhallaConfig({this.bundle});

  final AssetBundle? bundle;

  static const asset = 'assets/valhalla/config.json';

  /// Miejsce na ścieżkę tara. Podstawiane w runtime, bo ścieżka katalogu
  /// aplikacji jest znana dopiero na urządzeniu.
  static const placeholder = '@TILE_EXTRACT@';

  /// Konfiguracja gotowa do oddania aktorowi, z podstawioną ścieżką kafli.
  Future<String> forTiles(String tarPath) async {
    final source = await (bundle ?? rootBundle).loadString(asset);
    return substitute(source, tarPath);
  }

  /// Sama podmiana — wydzielona, żeby dało się ją sprawdzić bez assetów.
  ///
  /// Ścieżka idzie przez `jsonEncode` w postaci literału, bo katalog
  /// aplikacji na Androidzie potrafi zawierać znaki, które rozwaliłyby
  /// JSON-a — i wtedy silnik nie wstałby z powodu, którego nikt by nie
  /// odgadł z komunikatu.
  static String substitute(String source, String tarPath) {
    final quoted = _quote(tarPath);
    return source.replaceAll('"$placeholder"', quoted);
  }

  static String _quote(String value) {
    final out = StringBuffer('"');
    for (final rune in value.runes) {
      final c = String.fromCharCode(rune);
      out.write(switch (c) {
        '"' => r'\"',
        r'\' => r'\\',
        '\n' => r'\n',
        '\r' => r'\r',
        '\t' => r'\t',
        _ => rune < 0x20 ? '\\u${rune.toRadixString(16).padLeft(4, '0')}' : c,
      });
    }
    out.write('"');
    return out.toString();
  }
}
