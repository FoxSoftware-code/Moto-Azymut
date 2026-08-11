import 'dart:async';

// `Route` jest i w Navigatorze, i w rdzeniu - tu chodzi o ten drugi.
import 'package:flutter/material.dart' hide Route;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/navigation/navigation_controller.dart';
import 'package:moto_router/src/navigation/navigation_page.dart';
import 'package:moto_router/src/navigation/position_source.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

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
          sign: ManeuverText.signRight,
          text: 'Turn right',
          distanceM: 600,
          durationS: 60,
          pointIndex: 20,
          streetName: 'Leśna'),
      const Instruction(
          sign: ManeuverText.signFinish,
          text: 'Arrive',
          distanceM: 0,
          durationS: 0,
          pointIndex: 30),
    ],
  );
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
  Future<void> open(WidgetTester tester, NavigationController c) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => NavigationPage(controller: c),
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

    final scheme = Theme.of(tester.element(find.byType(NavigationPage)))
        .colorScheme;
    Color? bannerColor() => tester
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.color)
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
}
