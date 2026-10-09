import 'dart:async';

// `Route` jest i w Navigatorze, i w rdzeniu - tu chodzi o ten drugi.
import 'package:flutter/material.dart' hide Route;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/group/group_controller.dart';
import 'package:moto_router/src/navigation/navigation_controller.dart';
import 'package:moto_router/src/navigation/navigation_page.dart';
import 'package:moto_router/src/navigation/position_source.dart';
import 'package:moto_router/src/ui/ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';
import 'l10n_helpers.dart';

/// Wakelock chodzi przez pigeon, wiec w tescie widgetowym rzuca. Podmiana
/// implementacji platformowej jest tanszym seamem niz mockowanie kanalu.
class _FakeWakelock extends WakelockPlusPlatformInterface {
  bool on = false;

  @override
  Future<void> toggle({required bool enable}) async => on = enable;

  @override
  Future<bool> get enabled async => on;
}

Route _route() {
  const start = LatLng(50.0, 20.0);
  final points = [for (var i = 0; i <= 30; i++) destination(start, i * 100.0, 90)];
  return Route(
    points: points,
    distanceM: pathLength(points),
    durationS: 300,
    instructions: [
      const Instruction(
          sign: ManeuverSign.right,
          text: 'Turn right',
          distanceM: 600,
          durationS: 60,
          pointIndex: 20,
          streetName: 'Leśna'),
      const Instruction(
          sign: ManeuverSign.finish,
          text: 'Arrive',
          distanceM: 0,
          durationS: 0,
          pointIndex: 30),
    ],
  );
}

/// Grupa podstawiona listą — ekran jazdy jej nie prowadzi, tylko pokazuje.
class _GroupTransport implements GroupTransport {
  final _incoming = StreamController<GroupMessage>.broadcast();

  @override
  bool get connected => true;

  @override
  Future<void> connect({
    required Uri broker,
    required String clientId,
    required String topicFilter,
  }) async {}

  @override
  Future<void> publish(String topic, String payload) async {}

  @override
  Stream<GroupMessage> messages() => _incoming.stream;

  @override
  Future<void> disconnect() async {}

  void deliver(GroupMessage message) => _incoming.add(message);
}

void main() {
  late StreamController<DevicePosition> feed;
  late Route route;
  late _FakeWakelock wakelock;

  setUp(() {
    feed = StreamController<DevicePosition>.broadcast();
    route = _route();
    wakelock = _FakeWakelock();
    // Pakiet chwyta instancje do zmiennej top-level przy imporcie, wiec
    // podmiana `WakelockPlusPlatformInterface.instance` bylaby za pozna.
    wakelockPlusPlatformInstance = wakelock;
  });

  tearDown(() => feed.close());

  NavigationController buildController() => NavigationController(
        route: route,
        positions: StreamPositionSource(feed.stream),
      );

  /// Ekran wchodzi na stos przez Navigator, bo czesc testow sprawdza,
  /// czy da sie z niego wyjsc.
  Future<void> open(
    WidgetTester tester,
    NavigationController c, {
    GroupController? group,
    double textScale = 1.0,
  }) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => NavigationPage(controller: c, group: group),
              ),
            ),
            child: const Text('start'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();
  }

  Future<void> push(
    WidgetTester tester, {
    required double metersAlong,
    double offsetM = 0,
    double? speedMps,
    double? headingDeg,
  }) async {
    var p = destination(route.points.first, metersAlong, 90);
    if (offsetM != 0) p = destination(p, offsetM, 0);
    feed.add(DevicePosition(
      position: p,
      speedMps: speedMps,
      headingDeg: headingDeg,
    ));
    await tester.pumpAndSettle();
    // Kamera ma wlasny interwal — domknij okno coalescingu w testach.
    await tester.pump(const Duration(milliseconds: 550));
  }

  testWidgets('pas manewru pokazuje glif, a nie samo zdanie', (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 500);

    expect(find.byIcon(Icons.turn_right), findsOneWidget);
    expect(find.text('w prawo w Leśna'), findsOneWidget);
    c.dispose();
  });

  testWidgets('pas "potem" liczy dystans do kolejnego manewru', (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 500);

    // Do skretu 1500 m, a stamtad 600 m do mety - razem 2100 m,
    // czyli "2 kilometry" po zaokragleniu ManeuverText.
    expect(find.text('potem'), findsOneWidget);
    expect(find.textContaining('za 2 kilometry'), findsOneWidget);
    expect(find.byIcon(Icons.flag), findsOneWidget);
    c.dispose();
  });

  testWidgets('dolny pas pokazuje predkosc i godzine przyjazdu', (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 500, speedMps: 25);

    expect(find.text('90 km/h'), findsOneWidget);
    expect(find.text('przyjazd'), findsOneWidget);
    // Godzina, nie liczba minut do policzenia w glowie.
    expect(
      find.byWidgetPredicate((w) =>
          w is Text && w.data != null && RegExp(r'^\d{2}:\d{2}$').hasMatch(w.data!)),
      findsOneWidget,
    );
    c.dispose();
  });

  testWidgets('przesuniecie mapy zatrzymuje sledzenie i daje powrot',
      (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 500);

    expect(find.text('Wróć do mnie'), findsNothing);

    await tester.drag(find.byType(FlutterMap), const Offset(0, -120));
    await tester.pumpAndSettle();

    expect(find.text('Wróć do mnie'), findsOneWidget);

    await tester.tap(find.text('Wróć do mnie'));
    await tester.pumpAndSettle();
    expect(find.text('Wróć do mnie'), findsNothing);
    c.dispose();
  });

  testWidgets('zjazd z trasy przemalowuje pas na kolor bledu', (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 500);

    // Motyw czytamy **spod** ekranu jazdy: nawigacja stawia własny motyw
    // (jasność z pory doby), więc schemat aplikacji nie jest tu wiążący.
    final scheme =
        Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    // Karta manewru jest zaokrąglona, więc kolor siedzi w dekoracji,
    // a nie w `Container.color`.
    Color? bannerColor() => tester
        .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
        .map((c) => (c.decoration as BoxDecoration?)?.color)
        .firstWhere((c) => c != null, orElse: () => null);

    expect(bannerColor(), scheme.primaryContainer);

    // Potwierdzenie zjazdu wymaga kilku pozycji z rzedu - inaczej
    // pojedynczy skok GPS-u wywolywalby alarm.
    for (var i = 0; i < 5; i++) {
      await push(tester, metersAlong: 500, offsetM: 300);
    }

    expect(find.text('Zjechałeś z trasy'), findsOneWidget);
    expect(bannerColor(), scheme.errorContainer);
    c.dispose();
  });

  testWidgets('Koniec wymaga przytrzymania', (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 500);

    await tester.tap(find.text('Koniec'));
    await tester.pump();
    expect(find.byType(NavigationPage), findsOneWidget);
    expect(find.textContaining('Przytrzymaj'), findsOneWidget);

    await tester.longPress(find.text('Koniec'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationPage), findsNothing);
    c.dispose();
  });

  testWidgets('ekran nie gasnie w nawigacji i zwalnia sie po wyjsciu',
      (tester) async {
    final c = buildController();
    await open(tester, c);
    expect(wakelock.on, isTrue);

    await push(tester, metersAlong: 500);
    await tester.longPress(find.text('Koniec'));
    await tester.pumpAndSettle();

    expect(wakelock.on, isFalse);
    c.dispose();
  });

  /// Obrót kamery czyta się z drzewa mapy — `MapController` ekranu jest
  /// prywatny, a to i tak jest ta wartość, którą widzi kierowca.
  double rotation(WidgetTester tester) =>
      MapCamera.of(tester.element(find.byType(PolylineLayer).first)).rotation;

  testWidgets('domyślnie jedzie się izometrią, a przycisk mówi którą',
      (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 100, headingDeg: 90);

    expect(find.text('3D'), findsOneWidget);
    // Heading-up: kurs 90° to obrót mapy o -90°.
    expect(rotation(tester), closeTo(-90, 0.001));
    c.dispose();
  });

  testWidgets('cykl widoków: 3D → 2D → z góry i z powrotem', (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 100, headingDeg: 90);

    await tester.tap(find.text('3D'));
    await tester.pumpAndSettle();
    expect(find.text('2D'), findsOneWidget);
    expect(rotation(tester), closeTo(-90, 0.001),
        reason: 'widok śledzący nadal obraca się kursem');

    await tester.tap(find.text('2D'));
    await tester.pumpAndSettle();
    expect(find.text('N'), findsOneWidget);
    expect(rotation(tester), 0, reason: 'z góry znaczy bez obracania');

    // Kolejna pozycja nie może przywrócić obracania w widoku z góry.
    await push(tester, metersAlong: 300, headingDeg: 20);
    expect(rotation(tester), 0);

    await tester.tap(find.text('N'));
    await tester.pumpAndSettle();
    expect(find.text('3D'), findsOneWidget);
    expect(rotation(tester), closeTo(-20, 0.001));
    c.dispose();
  });

  testWidgets('zmiana widoku wraca do śledzenia po przesunięciu mapy',
      (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 100, headingDeg: 90);

    await tester.drag(find.byType(FlutterMap), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(find.text('Wróć do mnie'), findsOneWidget);

    await tester.tap(find.text('3D'));
    await tester.pumpAndSettle();
    expect(find.text('Wróć do mnie'), findsNothing);
    c.dispose();
  });

  testWidgets('wyciszenie jest na mapie, w zasięgu kciuka', (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 100);

    await tester.tap(find.byIcon(Icons.volume_up));
    await tester.pumpAndSettle();
    expect(c.muted, isTrue);
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    c.dispose();
  });

  testWidgets('fotoradar przed maską dostaje własny pas i tarczę limitu',
      (tester) async {
    // Trasa biegnie na wschód co 100 m; fotoradar 1500 m od startu.
    final camera = Hazard(
      position: destination(route.points.first, 1500, 90),
      kind: HazardKind.speedCamera,
      maxspeedKmh: 70,
      name: '74, Kielce',
    );
    final c = NavigationController(
      route: route,
      positions: StreamPositionSource(feed.stream),
      hazards: [camera],
    );
    await open(tester, c);

    // 1100 m przed - jeszcze za daleko na pas.
    await push(tester, metersAlong: 400);
    expect(find.text('Fotoradar'), findsNothing);

    // 600 m przed - pas widoczny, z odległością i tarczą ograniczenia.
    await push(tester, metersAlong: 900);
    expect(find.text('Fotoradar'), findsOneWidget);
    expect(find.text('70'), findsOneWidget);
    expect(find.byIcon(Icons.photo_camera), findsWidgets);

    // Za fotoradarem pas znika - to, co minięte, nie jest informacją.
    await push(tester, metersAlong: 2000);
    expect(find.text('Fotoradar'), findsNothing);
    c.dispose();
  });

  testWidgets('bez warstwy ostrzeżeń ekran jazdy wygląda jak wcześniej',
      (tester) async {
    final c = buildController();
    await open(tester, c);
    await push(tester, metersAlong: 500);
    expect(find.text('Fotoradar'), findsNothing);
    c.dispose();
  });

  group('jazda w grupie widziana z ekranu jazdy', () {
    late _GroupTransport transport;
    late StreamController<DevicePosition> groupFeed;

    GroupController buildGroup() {
      transport = _GroupTransport();
      groupFeed = StreamController<DevicePosition>.broadcast();
      return GroupController(
        transport: transport,
        positions: StreamPositionSource(groupFeed.stream),
        invite: GroupInvite(
          broker: Uri.parse('ws://192.168.1.10:8080/mqtt'),
          topicId: 'abc123',
          expiresAt: DateTime.utc(2026, 8, 12, 20),
        ),
        riderId: 'ja',
        tick: const Duration(seconds: 30),
      );
    }

    testWidgets('koledzy sa na mapie jazdy', (tester) async {
      final grupa = buildGroup();
      await grupa.join();
      final c = buildController();
      await open(tester, c, group: grupa);
      await push(tester, metersAlong: 100);

      expect(find.byType(RiderMarker), findsNothing);

      transport.deliver(GroupMessage(
        riderId: 'kuba',
        position: destination(route.points.first, 300, 90),
        at: DateTime.now(),
        label: 'KU',
      ));
      await tester.pumpAndSettle();

      expect(find.byType(RiderMarker), findsOneWidget);
      c.dispose();
      grupa.dispose();
      await groupFeed.close();
    });

    testWidgets('alert grupy wchodzi paskiem, a nie SnackBarem',
        (tester) async {
      final grupa = buildGroup();
      await grupa.join();
      final c = buildController();
      await open(tester, c, group: grupa);
      await push(tester, metersAlong: 100);
      groupFeed.add(DevicePosition(position: route.points.first));
      await tester.pumpAndSettle();

      // Kolega osiem kilometrow z tylu - to jest odpadniecie od kolumny.
      for (var i = 0; i < 4; i++) {
        transport.deliver(GroupMessage(
          riderId: 'kuba',
          position: destination(route.points.first, 8000, 270),
          at: DateTime.now(),
          label: 'KU',
        ));
        await tester.pumpAndSettle();
      }

      expect(find.textContaining('odpadł od grupy'), findsOneWidget);
      // SnackBar zakrywalby dolny pasek i nie da sie go zamknac w rekawicy.
      expect(find.byType(SnackBar), findsNothing);
      c.dispose();
      grupa.dispose();
      await groupFeed.close();
    });
  });

  /// Ekran jazdy na **prawdziwym telefonie**, a nie na domyślnych 800×600
  /// z testów widgetowych.
  ///
  /// Stąd wyszła regresja, której nie łapał żaden test logiki: izometria
  /// robi się `Matrix4` z punktem zbiegu, a wpis `(3,2)` tej macierzy działa
  /// na piksele. Kiedy mapa przestała siedzieć w `Expanded` pod paskami
  /// i zajęła cały ekran, jej wysokość się podwoiła — a wraz z nią siła
  /// perspektywy. Dzielnik `w` schodził do zera koło 816 pt wysokości
  /// ekranu, czyli **poniżej wysokości typowego telefonu**: bliższa połowa
  /// mapy lądowała za okiem i widok 3D przestawał się rysować.
  group('ekran jazdy na telefonie', () {
    /// Cztery rogi mapy przeniesione na współrzędne ekranu — czyli to,
    /// co po pochyleniu naprawdę widzi kierowca.
    ({Offset tl, Offset tr, Offset bl, Offset br}) quad(WidgetTester tester) {
      final box = tester.renderObject<RenderBox>(find.byType(FlutterMap));
      return (
        tl: box.localToGlobal(Offset.zero),
        tr: box.localToGlobal(Offset(box.size.width, 0)),
        bl: box.localToGlobal(Offset(0, box.size.height)),
        br: box.localToGlobal(Offset(box.size.width, box.size.height)),
      );
    }

    /// Telefony od najmniejszego w użyciu do największego. Wysokość logiczna
    /// idzie tu od 667 do 932 pt — próg, na którym izometria się zapadała,
    /// leżał w środku tego zakresu.
    const telefony = {
      'iPhone SE': (Size(750, 1334), 2.0),
      'Pixel 4a': (Size(1080, 2340), 2.75),
      'Pixel 7': (Size(1080, 2400), 2.625),
      'Galaxy S23 Ultra': (Size(1440, 3088), 3.5),
      'iPhone 15 Pro Max': (Size(1290, 2796), 3.0),
    };

    for (final telefon in telefony.entries) {
      testWidgets('izometria trzyma się kadru — ${telefon.key}', (tester) async {
        tester.view.physicalSize = telefon.value.$1;
        tester.view.devicePixelRatio = telefon.value.$2;
        addTearDown(tester.view.reset);

        final c = buildController();
        await open(tester, c);
        await push(tester, metersAlong: 100, headingDeg: 90);

        final ekran = tester.view.physicalSize / tester.view.devicePixelRatio;
        final q = quad(tester);

        // Pochylony czworokąt ma przykryć CAŁY ekran. Inaczej u góry albo
        // w dolnych rogach zostaje puste tło zamiast mapy.
        expect(q.tl.dy, lessThanOrEqualTo(0));
        expect(q.bl.dy, greaterThanOrEqualTo(ekran.height));
        expect(q.tl.dx, lessThanOrEqualTo(0));
        expect(q.tr.dx, greaterThanOrEqualTo(ekran.width));
        expect(q.bl.dx, lessThanOrEqualTo(0));
        expect(q.br.dx, greaterThanOrEqualTo(ekran.width));

        // Plan bliski jest szerszy od dalekiego — na tym polega zbieganie
        // się do horyzontu. Gdyby `w` przeszło przez zero, kolejność rogów
        // by się odwróciła.
        expect(q.br.dx - q.bl.dx, greaterThan(q.tr.dx - q.tl.dx));
        expect(q.bl.dy, greaterThan(q.tl.dy));

        // I nie rozjeżdża się w nieskończoność: bliska krawędź ma być
        // powiększona o tyle, ile mówi _nearZoom, a nie czterdzieści razy.
        // To jest ta asercja, która łapie zapadniętą perspektywę.
        expect((q.br.dx - q.bl.dx) / ekran.width, lessThan(5.0),
            reason: 'perspektywa rozdmuchała plan bliski');

        c.dispose();
      });
    }

    testWidgets('dolny pasek mieści się na wąskim telefonie', (tester) async {
      // Najwęższy telefon w użyciu. Trzy statystyki naraz („12:45",
      // „128.4 km", „2 h 15 min") nie mieściły się tu obok siebie.
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final c = buildController();
      await open(tester, c);
      await push(tester, metersAlong: 100, headingDeg: 90);

      // Overflow wywala test sam z siebie, więc asercją jest narysowanie
      // się paska w komplecie.
      expect(find.text('przyjazd'), findsOneWidget);
      expect(find.text('zostało'), findsOneWidget);
      expect(find.text('czas'), findsOneWidget);
      c.dispose();
    });

    testWidgets('dolny pasek przeżywa powiększoną czcionkę systemową',
        (tester) async {
      // Kto jeździ w kasku, ten często ma podkręconą czcionkę w systemie.
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      final c = buildController();
      await open(tester, c, textScale: 1.3);
      await push(tester, metersAlong: 100, headingDeg: 90);

      expect(find.text('przyjazd'), findsOneWidget);
      expect(find.text('czas'), findsOneWidget);
      c.dispose();
    });
  });
}
