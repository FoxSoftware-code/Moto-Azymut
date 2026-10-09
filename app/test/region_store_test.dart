import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/src/data/region_store.dart';
import 'package:moto_router/src/text/pl_phrases.dart';
import 'package:moto_router/src/data/regions_client.dart';

/// Serwer plików bez sieci. Umie to, co Caddy: całość albo ogon od offsetu
/// (206), a na żądanie potrafi się zerwać w połowie transmisji.
class _FakeDownloader implements FileDownloader {
  _FakeDownloader(this.content);

  Uint8List content;
  final List<int> offsets = [];
  int status = 200;

  /// Ile bajtów oddać, zanim strumień padnie. `null` = cała reszta.
  int? breakAfter;

  /// Serwer bez obsługi Range: na żądanie z offsetem i tak oddaje całość.
  bool ignoreRange = false;

  int calls = 0;

  @override
  Future<DownloadResponse> get(Uri url, {int offset = 0}) async {
    calls++;
    offsets.add(offset);
    if (status != 200) {
      return DownloadResponse(statusCode: status, stream: const Stream.empty());
    }
    final from = ignoreRange ? 0 : offset;
    final body = content.sublist(from);
    final limit = breakAfter;
    return DownloadResponse(
      statusCode: (offset > 0 && !ignoreRange) ? 206 : 200,
      contentLength: body.length,
      stream: () async* {
        if (limit == null) {
          yield body;
        } else {
          yield body.sublist(0, limit.clamp(0, body.length));
          throw const SocketException('sieć padła w połowie');
        }
      }(),
    );
  }

  @override
  void close() {}
}

RegionListing _listing({
  String id = 'swietokrzyskie',
  int tilesBytes = 1000,
  int? curvyBytes,
}) =>
    RegionListing(
      region: core.OfflineRegion(
        id: id,
        name: 'Świętokrzyskie',
        bounds: const core.BBox(50.17, 19.69, 51.35, 21.88),
        sizeBytes: tilesBytes + (curvyBytes ?? 0),
        dataBuilt: '2026-08-11',
      ),
      files: [
        RegionFile(
          kind: 'tiles',
          url: Uri.parse('http://instancja.test/tiles/swietokrzyskie.pmtiles'),
          sizeBytes: tilesBytes,
        ),
        if (curvyBytes != null)
          RegionFile(
            kind: 'curvy',
            url: Uri.parse('http://instancja.test/tiles/curvy.pmtiles'),
            sizeBytes: curvyBytes,
          ),
      ],
    );

void main() {
  late Directory dir;
  late _FakeDownloader downloader;
  late RegionStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('moto_regions_test');
    downloader = _FakeDownloader(Uint8List.fromList(List.filled(1000, 7)));
    store = RegionStore(directory: dir, downloader: downloader);
  });

  tearDown(() {
    store.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('pobrany region ląduje na dysku i w spisie', () async {
    final ok = await store.download(_listing());

    expect(ok, isTrue);
    expect(store.installed.single.region.id, 'swietokrzyskie');
    final path = store.installed.single.tilesPath!;
    expect(File(path).lengthSync(), 1000);
    expect(store.progress, isNull, reason: 'po pobraniu nie ma co pokazywać');
  });

  test('spis przeżywa restart aplikacji', () async {
    await store.download(_listing());

    final second = RegionStore(directory: dir, downloader: downloader);
    await second.load();

    expect(second.isInstalled('swietokrzyskie'), isTrue);
    expect(second.coverage.single.bounds.maxLat, 51.35);
    second.dispose();
  });

  test('wpis bez pliku wypada ze spisu', () async {
    await store.download(_listing());
    File(store.installed.single.tilesPath!).deleteSync();

    final second = RegionStore(directory: dir, downloader: downloader);
    await second.load();

    // Inaczej „pobrany region" kłamałby o pokryciu trasy.
    expect(second.installed, isEmpty);
    second.dispose();
  });

  test('postęp rośnie i zna całość', () async {
    final seen = <DownloadProgress>[];
    store.addListener(() {
      final p = store.progress;
      if (p != null) seen.add(p);
    });

    await store.download(_listing(tilesBytes: 1000));

    expect(seen, isNotEmpty);
    expect(seen.last.total, 1000);
    expect(seen.last.received, 1000);
    expect(seen.last.fraction, 1.0);
  });

  test('przerwane pobieranie wznawia się od miejsca zerwania', () async {
    downloader.breakAfter = 400;
    final first = await store.download(_listing());
    expect(first, isFalse, reason: 'zerwana sieć to porażka, nie cisza');
    expect(store.installed, isEmpty);

    downloader.breakAfter = null;
    final second = await store.download(_listing());

    expect(second, isTrue);
    expect(downloader.offsets.last, 400,
        reason: 'drugie podejście prosi o ogon, nie o całe 2 GB od nowa');
    expect(File(store.installed.single.tilesPath!).lengthSync(), 1000);
  });

  test('serwer bez Range zaczyna od zera zamiast sklejać śmieci', () async {
    downloader.breakAfter = 400;
    await store.download(_listing());

    downloader.breakAfter = null;
    downloader.ignoreRange = true;
    final ok = await store.download(_listing());

    expect(ok, isTrue);
    expect(File(store.installed.single.tilesPath!).lengthSync(), 1000,
        reason: 'plik nie może mieć 1400 bajtów po doklejeniu całości');
  });

  test('plik innego rozmiaru niż w katalogu nie zostaje uznany za pobrany',
      () async {
    // Dane po drugiej stronie się zmieniły, a katalog jest sprzed przebudowy.
    downloader.content = Uint8List.fromList(List.filled(600, 3));

    final ok = await store.download(_listing(tilesBytes: 1000));

    expect(ok, isFalse);
    expect(const PlMessagePhrases().regionError(store.error!), contains('rozmiar'));
    expect(store.installed, isEmpty);
  });

  test('błąd HTTP kończy się komunikatem, a nie pustym regionem', () async {
    downloader.status = 404;

    final ok = await store.download(_listing());

    expect(ok, isFalse);
    expect(const PlMessagePhrases().regionError(store.error!), contains('404'));
    expect(store.installed, isEmpty);
  });

  test('region z nakładką krętości pobiera oba pliki', () async {
    final ok = await store.download(_listing(tilesBytes: 1000, curvyBytes: 1000));

    expect(ok, isTrue);
    expect(downloader.calls, 2);
    expect(store.installed.single.curvyPath, isNotNull);
    expect(File(store.installed.single.curvyPath!).existsSync(), isTrue);
  });

  test('usunięcie regionu kasuje pliki i wpis', () async {
    await store.download(_listing());
    final path = store.installed.single.tilesPath!;

    await store.remove('swietokrzyskie');

    expect(store.installed, isEmpty);
    expect(File(path).existsSync(), isFalse);
  });

  test('drugie pobieranie w trakcie pierwszego jest odrzucane', () async {
    final first = store.download(_listing());
    final second = await store.download(_listing());

    expect(second, isFalse, reason: 'jedno pobieranie na raz');
    expect(await first, isTrue);
  });

  test('pokrycie z pobranych regionów trafia do RegionCoverage', () async {
    await store.download(_listing());

    final result = const core.RegionCoverage().check(
      [const core.LatLng(50.9, 20.6), const core.LatLng(52.9, 20.6)],
      store.coverage,
    );

    expect(result.covered, isFalse);
    // Zdanie składa aplikacja; rdzeń oddaje fakt i listę regionów.
    expect(const PlStatusPhrases().coverage(result), contains('Pobierz'));
  });

  group('rodzaje plikow regionu', _rodzajePlikow);
}

/// Bufor, który przechodzi kontrolę nagłówka **wszystkich** sprawdzanych
/// rodzajów naraz: „SQLite format 3” na offsecie 0 i „ustar” na 257.
/// Dzięki temu atrapa pobierania nadal serwuje jedną treść wszystkim plikom.
///
/// Raster wysokości ma magic na offsecie 0, czyli tam gdzie SQLite —
/// jednym buforem obu nie da się zadowolić, stąd [_elevationHeader].
Uint8List _validHeaders({int length = 1000}) {
  final bytes = Uint8List(length)..fillRange(0, length, 7);
  bytes.setAll(0, 'SQLite format 3'.codeUnits);
  bytes.setAll(257, 'ustar'.codeUnits);
  return bytes;
}

Uint8List _elevationHeader({int length = 1000}) {
  final bytes = Uint8List(length)..fillRange(0, length, 7);
  bytes.setAll(0, 'MOTOELEV'.codeUnits);
  return bytes;
}

/// Katalog z samym rastrem wysokości.
///
/// Osobno od [_fullListing], bo atrapa pobierania serwuje jedną treść
/// wszystkim plikom, a magic rastra siedzi na offsecie 0 — tam gdzie
/// nagłówek SQLite bazy korytarzy. Jednym buforem nie da się przejść obu
/// kontroli naraz i dobrze: to znaczy, że kontrole faktycznie działają.
RegionListing _elevationListing() => RegionListing(
      region: const core.OfflineRegion(
        id: 'swietokrzyskie',
        name: 'Świętokrzyskie',
        bounds: core.BBox(50.17, 19.69, 51.35, 21.88),
        sizeBytes: 1000,
        dataBuilt: '2026-08-11',
      ),
      files: [
        RegionFile(
          kind: RegionKind.elevation,
          url: Uri.parse('http://instancja.test/offline/elevation.bin'),
          sizeBytes: 1000,
        ),
      ],
    );

RegionListing _fullListing({
  String id = 'swietokrzyskie',
  int tilesBytes = 1000,
  int graphBytes = 1000,
  int corridorsBytes = 1000,
}) =>
    RegionListing(
      region: core.OfflineRegion(
        id: id,
        name: 'Świętokrzyskie',
        bounds: const core.BBox(50.17, 19.69, 51.35, 21.88),
        sizeBytes: tilesBytes + graphBytes + corridorsBytes,
        dataBuilt: '2026-08-11',
      ),
      files: [
        RegionFile(
          kind: RegionKind.tiles,
          url: Uri.parse('http://instancja.test/tiles/swietokrzyskie.pmtiles'),
          sizeBytes: tilesBytes,
        ),
        RegionFile(
          kind: RegionKind.graph,
          url: Uri.parse('http://instancja.test/offline/valhalla_swietokrzyskie.tar'),
          sizeBytes: graphBytes,
        ),
        RegionFile(
          kind: RegionKind.corridors,
          url: Uri.parse('http://instancja.test/offline/curvy_corridors.sqlite'),
          sizeBytes: corridorsBytes,
        ),
      ],
    );

void _rodzajePlikow() {
  late Directory dir;
  late _FakeDownloader downloader;
  late RegionStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('moto_regions_kinds_test');
    downloader = _FakeDownloader(_validHeaders());
    store = RegionStore(directory: dir, downloader: downloader);
  });

  tearDown(() {
    store.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('każdy rodzaj ląduje pod własnym rozszerzeniem', () async {
    expect(await store.download(_fullListing()), isTrue, reason: '${store.error?.kind} ${store.error?.detail}');

    final installed = store['swietokrzyskie']!;
    expect(installed.tilesPath, endsWith('/tiles.pmtiles'));
    // To jest ten błąd, od którego zaczął się ten krok: graf zapisany jako
    // `graph.pmtiles` wyglądałby na mapę i nikt by tego nie zauważył.
    expect(installed.graphPath, endsWith('/graph.tar'));
    expect(installed.corridorsPath, endsWith('/corridors.sqlite'));
    for (final path in installed.paths.values) {
      expect(File(path).existsSync(), isTrue, reason: path);
    }
  });

  test('można wziąć samą mapę, bez grafu', () async {
    final ok = await store.download(
      _fullListing(),
      kinds: {RegionKind.tiles},
    );

    expect(ok, isTrue, reason: '${store.error?.kind} ${store.error?.detail}');
    expect(downloader.calls, 1, reason: 'graf i korytarze miały nie ruszyć');
    final installed = store['swietokrzyskie']!;
    expect(installed.tilesPath, isNotNull);
    expect(installed.graphPath, isNull);
    // Region niepełny to poprawny stan — ale nie zgłasza pokrycia routingiem.
    expect(store.coverage, hasLength(1));
    expect(store.coverageFor(RegionKind.graph), isEmpty);
    expect(store.hasOfflineRouting, isFalse);
  });

  test('dobranie grafu nie kasuje pobranej wcześniej mapy', () async {
    await store.download(_fullListing(), kinds: {RegionKind.tiles});
    final ok = await store.download(_fullListing(), kinds: {RegionKind.graph});

    expect(ok, isTrue, reason: '${store.error?.kind} ${store.error?.detail}');
    final installed = store['swietokrzyskie']!;
    expect(installed.tilesPath, isNotNull, reason: 'mapa miała zostać');
    expect(installed.graphPath, isNotNull);
    expect(installed.bytes, 2000, reason: 'bajty obu rodzajów, bez podwajania');
    expect(store.hasOfflineRouting, isTrue);
  });

  test('powtórne pobranie tego samego rodzaju nie dolicza bajtów dwa razy',
      () async {
    await store.download(_fullListing(), kinds: {RegionKind.tiles});
    await store.download(_fullListing(), kinds: {RegionKind.tiles});

    expect(store['swietokrzyskie']!.bytes, 1000);
  });

  test('niepełny region przeżywa ponowne wczytanie spisu', () async {
    await store.download(_fullListing(), kinds: {RegionKind.tiles});

    final second = RegionStore(directory: dir, downloader: downloader);
    await second.load();
    addTearDown(second.dispose);

    expect(second['swietokrzyskie']!.tilesPath, isNotNull);
    expect(second['swietokrzyskie']!.graphPath, isNull);
    expect(second.hasOfflineRouting, isFalse);
  });

  test('graf bez nagłówka tara nie wchodzi do spisu', () async {
    // Serwer oddał coś innego niż kafle routingu — ma paść tutaj, a nie
    // przy pierwszej próbie policzenia trasy bez zasięgu.
    downloader.content = Uint8List.fromList(List.filled(1000, 7));

    final ok = await store.download(_fullListing(), kinds: {RegionKind.graph});

    expect(ok, isFalse);
    expect(const PlMessagePhrases().regionError(store.error!), contains('tar'));
    expect(store.hasOfflineRouting, isFalse);
  });

  test('baza korytarzy bez nagłówka SQLite nie wchodzi do spisu', () async {
    downloader.content = Uint8List.fromList(List.filled(1000, 7));

    final ok =
        await store.download(_fullListing(), kinds: {RegionKind.corridors});

    expect(ok, isFalse);
    expect(const PlMessagePhrases().regionError(store.error!), contains('SQLite'));
  });

  test('raster wysokości zapisuje się pod własnym rozszerzeniem', () async {
    downloader.content = _elevationHeader();

    final ok = await store.download(_elevationListing());

    expect(ok, isTrue, reason: '${store.error?.kind} ${store.error?.detail}');
    expect(store['swietokrzyskie']!.paths[RegionKind.elevation],
        endsWith('/elevation.bin'));
  });

  test('raster wysokości bez nagłówka nie wchodzi do spisu', () async {
    // Przerwane pobieranie ma paść tutaj, a nie objawić się
    // przewyższeniami wziętymi znikąd w środku wyjazdu.
    downloader.content = Uint8List.fromList(List.filled(1000, 7));

    final ok = await store.download(_elevationListing());

    expect(ok, isFalse);
    expect(const PlMessagePhrases().regionError(store.error!), contains('raster wysokości'));
  });

  test('pusty wybór rodzajów mówi, że nie ma czego pobrać', () async {
    final ok = await store.download(_fullListing(), kinds: {'nie_ma_takiego'});

    expect(ok, isFalse);
    expect(const PlMessagePhrases().regionError(store.error!), contains('Nie ma czego pobrać'));
    expect(downloader.calls, 0);
  });

  test('rodzaj nieznany tej wersji aplikacji wypada z katalogu', () {
    final listings = RegionsClient.parse(
      '''
      {"regions": [{"id": "x", "name": "X",
        "bounds": {"min_lat": 50, "min_lon": 20, "max_lat": 51, "max_lon": 21},
        "files": [
          {"kind": "tiles", "url": "/tiles/x.pmtiles", "size_bytes": 10},
          {"kind": "hologram", "url": "/tiles/x.holo", "size_bytes": 10}
        ]}]}
      ''',
      base: Uri.parse('http://instancja.test'),
    );

    // Instancja bywa nowsza od aplikacji. Zgadnięte rozszerzenie zapisałoby
    // nieznany plik pod nazwą, której nikt potem nie odczyta.
    expect(listings.single.kinds, [RegionKind.tiles]);
  });
}
