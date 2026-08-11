import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/src/data/region_store.dart';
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
    expect(store.error, contains('rozmiar'));
    expect(store.installed, isEmpty);
  });

  test('błąd HTTP kończy się komunikatem, a nie pustym regionem', () async {
    downloader.status = 404;

    final ok = await store.download(_listing());

    expect(ok, isFalse);
    expect(store.error, contains('404'));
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
    expect(result.message, contains('Pobierz'));
  });
}
