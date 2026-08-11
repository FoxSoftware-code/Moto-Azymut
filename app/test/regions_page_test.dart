import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/src/data/region_store.dart';
import 'package:moto_router/src/data/regions_client.dart';
import 'package:moto_router/src/settings/regions_page.dart';

class _Downloader implements FileDownloader {
  /// Zwalniany ręcznie, żeby dało się obejrzeć ekran w trakcie pobierania.
  final Completer<void> gate = Completer<void>();
  bool hold = false;

  @override
  Future<DownloadResponse> get(Uri url, {int offset = 0}) async {
    final body = Uint8List.fromList(List.filled(1000 - offset, 1));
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

RegionListing _listing() => RegionListing(
      region: const core.OfflineRegion(
        id: 'swietokrzyskie',
        name: 'Świętokrzyskie',
        bounds: core.BBox(50.17, 19.69, 51.35, 21.88),
        sizeBytes: 1000,
        dataBuilt: '2026-08-11',
      ),
      files: [
        RegionFile(
          kind: 'tiles',
          url: Uri.parse('http://instancja.test/tiles/swietokrzyskie.pmtiles'),
          sizeBytes: 1000,
        ),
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

  Widget page({String? active, ValueChanged<String?>? onUse}) => MaterialApp(
        home: RegionsPage(
          store: store,
          available: [_listing()],
          activeRegionId: active,
          onUseOffline: onUse ?? (_) {},
        ),
      );

  testWidgets('ekran mówi wprost, czego pobranie NIE daje', (tester) async {
    await tester.pumpWidget(page());

    // Bez tego zdania „region pobrany" czyta się jak „aplikacja działa
    // offline", a routing nadal wymaga instancji.
    expect(
      find.textContaining('Liczenie tras nadal'),
      findsOneWidget,
    );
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
