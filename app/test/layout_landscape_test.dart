import 'dart:async';

// `Route` jest i w Navigatorze, i w rdzeniu - tu chodzi o ten drugi.
import 'package:flutter/material.dart' hide Route;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_azymut/src/navigation/navigation_controller.dart';
import 'package:moto_azymut/src/navigation/navigation_page.dart';
import 'package:moto_azymut/src/navigation/position_source.dart';
import 'package:moto_azymut/src/settings/appearance_page.dart';
import 'package:moto_azymut/src/ui/ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';
import 'l10n_helpers.dart';

/// Testy układu **poziomego**: telefon na uchwycie i nawigacje motocyklowe
/// z Androidem, które są szersze i dużo niższe od telefonu.
///
/// Tak jak w `layout_phone_test.dart` overflow wywala test sam z siebie,
/// więc pierwszą asercją jest samo narysowanie. Do tego sprawdzamy, czy to,
/// w co się celuje w rękawicy albo na co się zerka, jest **na ekranie**,
/// a nie wypchnięte za krawędź.
///
/// Rozmiary w dp (logicznych):
const _ekrany = <String, Size>{
  '5" 800×480 hdpi': Size(533, 320),
  'telefon poziomo': Size(844, 390),
  'pasek 1920×720 xhdpi': Size(960, 360),
  'pasek 1280×480 mdpi': Size(1280, 480),
};

class _FakeWakelock extends WakelockPlusPlatformInterface {
  bool on = false;

  @override
  Future<void> toggle({required bool enable}) async => on = enable;

  @override
  Future<bool> get enabled async => on;
}

Route _route() {
  const start = LatLng(50.0, 20.0);
  final points = [
    for (var i = 0; i <= 30; i++) destination(start, i * 100.0, 90)
  ];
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
          streetName: 'Aleja Bohaterów Monte Cassino'),
      const Instruction(
          sign: ManeuverSign.finish,
          text: 'Arrive',
          distanceM: 0,
          durationS: 0,
          pointIndex: 30),
    ],
  );
}

void _ustawEkran(WidgetTester tester, Size dp) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = dp;
  addTearDown(tester.view.reset);
}

void _naEkranie(WidgetTester tester, Finder finder, Size ekran) {
  expect(finder, findsOneWidget);
  final rect = tester.getRect(finder);
  final screen = Offset.zero & ekran;
  final wSrodku = screen.contains(rect.topLeft) &&
      screen.contains(rect.bottomRight - const Offset(0.01, 0.01));
  expect(wSrodku, isTrue, reason: '$rect poza ekranem $screen');
}

void main() {
  test('układ wybiera się z proporcji, a nie z orientacji systemu', () {
    expect(MotoLayout.fromSize(const Size(411, 915)), MotoLayout.portrait);
    expect(MotoLayout.fromSize(const Size(533, 320)), MotoLayout.landscape);
    expect(MotoLayout.fromSize(const Size(1280, 480)), MotoLayout.landscape);
    // Tablet w poziomie ma miejsce na zwykły układ.
    expect(MotoLayout.fromSize(const Size(1280, 800)), MotoLayout.portrait);
    // Domyślny ekran testów widgetowych zostaje pionowy — stare testy
    // nie zmieniają znaczenia.
    expect(MotoLayout.fromSize(const Size(800, 600)), MotoLayout.portrait);
  });

  test('panel boczny nie rozlewa się na pasku i nie ściska na 5"', () {
    expect(MotoLayout.panelWidth(const Size(533, 320)), 260);
    expect(MotoLayout.panelWidth(const Size(1280, 480)), 380);
    expect(MotoLayout.panelWidth(const Size(844, 390)),
        closeTo(844 * 0.36, 0.01));
  });

  group('nawigacja w poziomie', () {
    late StreamController<DevicePosition> feed;
    late Route route;

    setUp(() {
      feed = StreamController<DevicePosition>.broadcast();
      route = _route();
      wakelockPlusPlatformInstance = _FakeWakelock();
    });

    tearDown(() => feed.close());

    Future<NavigationController> open(WidgetTester tester,
        {double textScale = 1.0}) async {
      final c = NavigationController(
        route: route,
        positions: StreamPositionSource(feed.stream),
      );
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: NavigationPage(
          controller: c,
          attribution: '© OpenStreetMap contributors',
        ),
      ));
      await tester.pumpAndSettle();
      return c;
    }

    Future<void> push(WidgetTester tester,
        {required double metersAlong, double? speedMps}) async {
      feed.add(DevicePosition(
        position: destination(route.points.first, metersAlong, 90),
        speedMps: speedMps,
        headingDeg: 90,
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 550));
    }

    for (final MapEntry(key: nazwa, value: ekran) in _ekrany.entries) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('$nazwa, czcionka ×$scale: panel mieści dane jazdy',
            (tester) async {
          _ustawEkran(tester, ekran);
          final c = await open(tester, textScale: scale);
          await push(tester, metersAlong: 500, speedMps: 25);

          expect(find.byKey(const ValueKey('navPanel')), findsOneWidget);
          _naEkranie(tester, find.byIcon(Icons.turn_right), ekran);
          _naEkranie(tester, find.text('90 km/h'), ekran);
          _naEkranie(tester, find.text('Koniec'), ekran);
          _naEkranie(
              tester, find.text('© OpenStreetMap contributors'), ekran);
          c.dispose();
        });
      }
    }

    testWidgets('przyciski mapy i powrót leżą na mapie, nie pod panelem',
        (tester) async {
      const ekran = Size(533, 320);
      _ustawEkran(tester, ekran);
      final c = await open(tester);
      await push(tester, metersAlong: 500);

      final panel = tester.getRect(find.byKey(const ValueKey('navPanel')));
      final mute = tester.getRect(find.byIcon(Icons.volume_up));
      expect(mute.left, greaterThanOrEqualTo(panel.right));
      _naEkranie(tester, find.byIcon(Icons.volume_up), ekran);

      // Przesunięcie mapy palcem wyłącza śledzenie i pokazuje powrót.
      await tester.dragFrom(
          Offset(panel.right + 120, ekran.height / 2), const Offset(-80, 0));
      await tester.pumpAndSettle();
      final powrot = find.text('Wróć do mnie');
      _naEkranie(tester, powrot, ekran);
      expect(tester.getRect(powrot).left, greaterThanOrEqualTo(panel.right));
      c.dispose();
    });

    // Zrzut z iPhone'a bokiem: 956×440 dp, wyspa ~59 dp z lewej i prawej.
    // Panel liczony bez wcięcia tracił 59 dp szerokości, a karta manewru
    // rosła w cztery linie i spychała „potem” pod dolny pasek.
    testWidgets('iPhone bokiem: wcięcie nie zjada panelu, „potem” widać',
        (tester) async {
      const ekran = Size(956, 440);
      tester.view.devicePixelRatio = 3.0;
      tester.view.physicalSize = ekran * 3.0;
      tester.view.padding =
          const FakeViewPadding(left: 59 * 3.0, right: 59 * 3.0, bottom: 21 * 3.0);
      addTearDown(tester.view.reset);
      final c = await open(tester, textScale: 1.0);
      await push(tester, metersAlong: 500, speedMps: 8);

      final panel = tester.getRect(find.byKey(const ValueKey('navPanel')));
      expect(panel.width,
          closeTo(MotoLayout.panelWidth(ekran) + 59, 0.01));
      final potem = tester.getRect(find.text('potem'));
      final predkosc = tester.getRect(find.text('29 km/h'));
      expect(potem.bottom, lessThanOrEqualTo(predkosc.top),
          reason: '„potem” schowane pod dolnym paskiem');
      // Zdanie manewru nie dłuższe niż dwie linie.
      final zdanie = find.textContaining('Monte Cassino');
      final linia = tester.widget<Text>(zdanie).style?.fontSize ?? 22;
      expect(tester.getSize(zdanie).height, lessThanOrEqualTo(linia * 2 * 1.4));

      final mute = tester.getRect(find.byIcon(Icons.volume_up));
      expect(mute.right, lessThanOrEqualTo(ekran.width - 59));
      c.dispose();
    });

    testWidgets('zjazd z trasy przemalowuje kartę w panelu', (tester) async {
      const ekran = Size(533, 320);
      _ustawEkran(tester, ekran);
      final c = await open(tester);
      await push(tester, metersAlong: 500);
      // Potwierdzenie zjazdu wymaga kilku pozycji z rzędu.
      for (var i = 0; i < 5; i++) {
        feed.add(DevicePosition(
          position: destination(
              destination(route.points.first, 500, 90), 300, 0),
          headingDeg: 90,
        ));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 550));
      }
      _naEkranie(tester, find.text('Zjechałeś z trasy'), ekran);
      c.dispose();
    });
  });

  group('wybór orientacji', () {
    test('nieznana nazwa w ustawieniach wraca do „auto”', () {
      expect(ScreenOrientation.byName('landscape'), ScreenOrientation.landscape);
      expect(ScreenOrientation.byName('bokiem'), ScreenOrientation.auto);
    });

    testWidgets('„Poziomo” blokuje obrót do pionu, „Auto” go zwalnia',
        (tester) async {
      final wywolania = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          wywolania.add(call.arguments);
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await ScreenOrientation.landscape.apply();
      await ScreenOrientation.auto.apply();
      expect(wywolania, [
        ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight'],
        <String>[],
      ]);
    });

    testWidgets('„Wygląd” pokazuje wybór i oddaje go wyżej', (tester) async {
      ScreenOrientation? wybrana;
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: AppearancePage(
          palette: MotoPalette.ziemia,
          themeMode: ThemeMode.system,
          onPalette: (_) {},
          onThemeMode: (_) {},
          onOrientation: (o) => wybrana = o,
        ),
      ));
      await tester.ensureVisible(find.text('Poziomo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Poziomo'));
      expect(wybrana, ScreenOrientation.landscape);
    });

    testWidgets('bez wywołania zwrotnego wyboru orientacji nie ma',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: AppearancePage(
          palette: MotoPalette.ziemia,
          themeMode: ThemeMode.system,
          onPalette: (_) {},
          onThemeMode: (_) {},
        ),
      ));
      expect(find.text('Orientacja ekranu'), findsNothing);
    });
  });
}
