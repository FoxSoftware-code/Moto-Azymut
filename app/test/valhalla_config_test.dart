import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_azymut/src/data/valhalla_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('asset konfiguracji czyta się i ma podstawialne miejsce na kafle',
      () async {
    final source = await rootBundle.loadString(ValhallaConfig.asset);
    final decoded = jsonDecode(source) as Map<String, Object?>;
    final mjolnir = decoded['mjolnir']! as Map<String, Object?>;

    expect(mjolnir['tile_extract'], ValhallaConfig.placeholder);
    // Zostawiony `tile_dir` kazałby silnikowi szukać katalogu kafli obok
    // tara i przy jego braku milczeć — a telefon czyta wyłącznie archiwum.
    expect(mjolnir.containsKey('tile_dir'), isFalse);
    // Serwerowy cache zjadłby pamięć mapie, która pracuje obok.
    expect(mjolnir['max_cache_size'], lessThanOrEqualTo(128 * 1024 * 1024));
  });

  test('podstawienie ścieżki daje poprawny JSON i wskazuje na tar', () {
    final source = jsonEncode({
      'mjolnir': {'tile_extract': ValhallaConfig.placeholder}
    });

    final config = ValhallaConfig.substitute(source, '/data/valhalla_pl.tar');

    final decoded = jsonDecode(config) as Map<String, Object?>;
    expect(
      (decoded['mjolnir']! as Map)['tile_extract'],
      '/data/valhalla_pl.tar',
    );
  });

  test('ścieżka ze znakiem specjalnym nie rozwala konfiguracji', () {
    final source = jsonEncode({
      'mjolnir': {'tile_extract': ValhallaConfig.placeholder}
    });

    // Katalog aplikacji potrafi zawierać cudzysłów albo backslash. Bez
    // cytowania silnik nie wstałby z powodu, którego nikt nie odgadłby
    // z komunikatu.
    final config = ValhallaConfig.substitute(source, r'/data/a"b\c.tar');

    final decoded = jsonDecode(config) as Map<String, Object?>;
    expect((decoded['mjolnir']! as Map)['tile_extract'], r'/data/a"b\c.tar');
  });

  test('konfiguracja z assetu niesie już ścieżkę kafli', () async {
    final config = await const ValhallaConfig().forTiles('/tmp/valhalla.tar');

    final decoded = jsonDecode(config) as Map<String, Object?>;
    expect(
      (decoded['mjolnir']! as Map<String, Object?>)['tile_extract'],
      '/tmp/valhalla.tar',
    );
  });
}
