import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/src/data/region_store.dart';
import 'package:moto_azymut/src/data/regions_client.dart';
import 'package:moto_azymut/src/settings/regions_page.dart';
import 'l10n_helpers.dart';

class _Downloader implements FileDownloader {
  /// Zwalniany ręcznie, żeby dało się obejrzeć ekran w trakcie pobierania.
  final Completer<void> gate = Completer<void>();
  bool hold = false;

  /// Bufor spelniajacy naglowek grafu (ustar na 257) i bazy korytarzy
  /// (SQLite na 0) naraz - RegionStore sprawdza je po pobraniu, wiec
  /// atrapa musi je miec, zeby plik w ogole trafil do spisu.
  static Uint8List _tresc() {
    final bytes = Uint8List(1000)..fillRange(0, 1000, 1);
    bytes.setAll(0, 'SQLite format 3'.codeUnits);
    bytes.setAll(257, 'ustar'.codeUnits);
    return bytes;
  }

  @override
  Future<DownloadResponse> get(Uri url, {int offset = 0}) async {
    final body = Uint8List.sublistView(_tresc(), offset);
    return DownloadResponse(
      statusCode: offset > 0 ? 206 : 200,
      contentLength: body.length,
      stream: () async* {
        yield body.sublist(0, 400);
        if (hold) await gate.future;
        yield body.sublist(400);
      }(),
    );
  }

  @override
  void close() {}
}

RegionListing _listing({bool withGraph = false}) => RegionListing(
      region: const core.OfflineRegion(
        id: 'swietokrzyskie',
        name: 'Świętokrzyskie',
        bounds: core.BBox(50.17, 19.69, 51.35, 21.88),
        sizeBytes: 1000,
        dataBuilt: '2026-08-11',
      ),
      files: [
        RegionFile(
          kind: RegionKind.tiles,
          url: Uri.parse('http://instancja.test/tiles/swietokrzyskie.pmtiles'),
          sizeBytes: 1000,
        ),
        if (withGraph) ...[
          RegionFile(
            kind: RegionKind.graph,
            url: Uri.parse('http://instancja.test/offline/valhalla.tar'),
            sizeBytes: 1000,
          ),
          RegionFile(
            kind: RegionKind.corridors,
            url: Uri.parse('http://instancja.test/offline/corridors.sqlite'),
            sizeBytes: 1000,
          ),
        ],
      ],
    );

void main() {
  late Directory dir;
  late _Downloader downloader;
  late RegionStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('moto_regions_page');
    downloader = _Downloader();
    store = RegionStore(directory: dir, downloader: downloader);
  });

  tearDown(() {
    store.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Widget page({
    String? active,
    ValueChanged<String?>? onUse,
    bool withGraph = false,
  }) =>
      MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: RegionsPage(
          store: store,
          available: [_listing(withGraph: withGraph)],
          activeRegionId: active,
          onUseOffline: onUse ?? (_) {},
        ),
      );

  testWidgets('sama mapa nie obiecuje tras bez zasięgu', (tester) async {
    await tester.pumpWidget(page());

    // Bez tego zdania „region pobrany" czyta się jak „aplikacja działa
    // offline", a mapa bez grafu routingu daje wyłącznie tło.
    expect(find.textContaining('dobierz do niego plik routingu'), findsOneWidget);
  });

  testWidgets('pobrany graf zmienia obietnicę i mówi o różnicy', (tester) async {
    // runAsync, bo download dotyka prawdziwego dysku - w strefie FakeAsync
    // to Future nigdy by sie nie domknelo i test wisialby bez konca.
    await tester.runAsync(() => store.download(_listing(withGraph: true)));
    expect(store.hasOfflineRouting, isTrue, reason: '${store.error?.kind} ${store.error?.detail}');
    await tester.pumpWidget(page(withGraph: true));

    // Teraz trasy policzą się bez zasięgu - ale są INNE niż te z instancji,
    // i to jest ta informacja, której nie wolno przemilczeć.
    expect(find.textContaining('liczy trasy bez zasięgu'), findsOneWidget);
    expect(find.textContaining('nie zna krętości dróg'), findsOneWidget);
  });

  testWidgets('rozbicie rozmiarów pokazuje, za co się płaci miejscem',
      (tester) async {
    await tester.pumpWidget(page(withGraph: true));

    // „420 MB" i „420 MB mapy + 180 MB routingu" to dwie różne decyzje.
    expect(find.text('mapa 1 kB'), findsOneWidget);
    expect(find.text('routing 1 kB'), findsOneWidget);
    expect(find.text('korytarze 1 kB'), findsOneWidget);
  });

  testWidgets('region z katalogu pokazuje rozmiar i datę danych',
      (tester) async {
    await tester.pumpWidget(page());

    expect(find.text('Świętokrzyskie'), findsOneWidget);
    expect(find.text('1 kB'), findsOneWidget);
    expect(find.text('Dane z 2026-08-11'), findsOneWidget);
    expect(find.text('Pobierz'), findsOneWidget);
  });

  testWidgets('pobieranie pokazuje pasek postępu i pozwala przerwać',
      (tester) async {
    downloader.hold = true;
    await tester.pumpWidget(page());

    // Pobieranie dotyka dysku, a operacje z dart:io nie ruszają się pod
    // zegarem testowym — stąd runAsync zamiast samego pumpAndSettle.
    late Future<bool> pending;
    await tester.runAsync(() async {
      pending = store.download(_listing());
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Przerwij'), findsOneWidget);

    downloader.gate.complete();
    await tester.runAsync(() => pending);
    await tester.pumpAndSettle();
  });

  testWidgets('po pobraniu jest przełącznik mapy i kasowanie', (tester) async {
    await tester.pumpWidget(page());
    await tester.runAsync(() => store.download(_listing()));
    await tester.pumpAndSettle();

    expect(find.text('Mapa z tego regionu'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(find.text('Pobierz'), findsNothing);
  });

  testWidgets('przełącznik melduje wybór na zewnątrz', (tester) async {
    String? chosen;
    await tester.pumpWidget(page(onUse: (id) => chosen = id));
    await tester.runAsync(() => store.download(_listing()));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));

    expect(chosen, 'swietokrzyskie');
  });

  testWidgets('kasowanie pyta o potwierdzenie', (tester) async {
    await tester.pumpWidget(page());
    await tester.runAsync(() => store.download(_listing()));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('Usunąć Świętokrzyskie?'), findsOneWidget);
    expect(find.textContaining('Zwolni się'), findsOneWidget,
        reason: 'przed skasowaniem 2 GB warto wiedzieć, ile się odzyska');

    await tester.tap(find.text('Zostaw'));
    await tester.pumpAndSettle();
    expect(store.installed, hasLength(1), reason: 'wycofanie się nie kasuje');

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usuń'));
    await tester.pumpAndSettle();

    // Sam ekran potwierdza tylko decyzję. Że pliki naprawdę znikają
    // z dysku, sprawdza region_store_test — kasowanie dotyka dart:io,
    // a te operacje nie ruszają się pod zegarem testu widgetowego.
    expect(store.isInstalled('swietokrzyskie'), isFalse);
    expect(find.text('Usunąć Świętokrzyskie?'), findsNothing);
  });

  testWidgets('instancja bez regionów mówi to wprost', (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: RegionsPage(
        store: store,
        available: const [],
        activeRegionId: null,
        onUseOffline: (_) {},
      ),
    ));

    expect(find.textContaining('nie wystawia regionów'), findsOneWidget);
  });

  test('rozmiary czyta się bez liczenia zer', () {
    expect(formatBytes(940), '940 B');
    expect(formatBytes(72536850), '73 MB');
    expect(formatBytes(1900000000), '1.9 GB');
  });
}
