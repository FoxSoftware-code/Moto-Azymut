// Zrzuty ekranu do README — z prawdziwego symulatora, na żywej instancji.
//
// To nie jest test regresji: potrzebuje instancji pod INSTANCE_URL i liczy
// prawdziwe trasy. Odpala go `tool/screenshots_ios.sh`, który ustawia
// symulator (pasek stanu, zgoda na lokalizację, jazda trasą) i robi zrzuty:
//
//     tool/screenshots_ios.sh [udid symulatora] [adres instancji]
//
// Zrzut robi **symulator** (`simctl io screenshot`), a nie Flutter. Zrzut
// z `integration_test` obejmuje samą warstwę Fluttera, bez paska stanu
// i Dynamic Island — zostawał po nich pusty pas mapy, który wyglądał na
// błąd układu. Test tylko woła „teraz” (`SHOT <nazwa>` w logu) i stoi,
// a skrypt na hoście w tym czasie robi zrzut.
//
// Licencja: GPL-3.0 (jak reszta aplikacji).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/main.dart';
import 'package:moto_router/src/data/incoming_links.dart';
import 'package:moto_router/src/data/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _instance = String.fromEnvironment(
  'INSTANCE_URL',
  defaultValue: 'http://127.0.0.1:8080',
);

/// Przez Góry Świętokrzyskie: Kielce → Święta Katarzyna → Nowa Słupia.
/// Region lokalnej instancji to świętokrzyskie, a ta trasa jest dokładnie
/// tym, dla czego aplikacja powstała — boczne, kręte, przez las.
final _plan = const core.SharedPlan(
  name: 'Łysogóry',
  profileId: 'curvy',
  waypoints: [
    core.LatLng(50.8661, 20.6286),
    core.LatLng(50.8919, 20.8889),
    core.LatLng(50.8611, 21.0886),
  ],
).toUri().toString();

Future<void> _wait(WidgetTester tester, Duration total) async {
  // Bez pumpAndSettle: mapa i wskaźniki postępu animują się bez końca,
  // a kafle wektorowe dociągają się z sieci poza zegarem testu.
  final end = DateTime.now().add(total);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _waitFor(WidgetTester tester, Finder finder,
    {Duration timeout = const Duration(seconds: 60)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TimeoutException('Nie doczekałem się: $finder', timeout);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Znacznik dla skryptu na hoście i pauza na sam zrzut. Klatki lecą dalej,
  /// żeby mapa i kafle nie zamarły w połowie rysowania.
  Future<void> shot(WidgetTester tester, String name) async {
    // ignore: avoid_print
    print('SHOT $name');
    await _wait(tester, const Duration(seconds: 3));
  }

  testWidgets('zrzuty do README', (tester) async {
    // vector_map_tiles zgłasza przez FlutterError każdy kafel, którego
    // rysowanie anulowało przesunięcie mapy. W aplikacji to wpis w logu,
    // a tu przewróciłoby przebieg — wyciszamy wyłącznie ten jeden rodzaj.
    final onError = FlutterError.onError;
    FlutterError.onError = (details) {
      // Po nazwie: typ siedzi w executor_lib, zależności przechodniej.
      if ('${details.exception.runtimeType}' == 'CancellationException') {
        return;
      }
      onError?.call(details);
    };
    addTearDown(() => FlutterError.onError = onError);
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await prefs.setString('instance_url', _instance);
    await prefs.setString('language', 'pl');
    await prefs.setBool('curvy_map', true);
    final settings = await SettingsStore.open();

    await tester.pumpWidget(MotoRouterApp(
      settings: settings,
      incomingLinks: StreamIncomingLinks(
        const Stream<String>.empty(),
        initial: _plan,
      ),
    ));

    // Planer z planem z linku → przeliczenie.
    await _waitFor(tester, find.text('Wyznacz trasę'));
    await _wait(tester, const Duration(seconds: 2));
    await tester.tap(find.text('Wyznacz trasę'));
    await _waitFor(tester, find.text('Jedź'));
    await _wait(tester, const Duration(seconds: 6));
    await shot(tester, '01-planer');

    // Charakter trasy: profile z opisami i dwa suwaki.
    await tester.tap(find.text('Maksimum zakrętów').first);
    await _waitFor(tester, find.text('Jak kręta ma być trasa?'));
    await _wait(tester, const Duration(seconds: 1));
    await shot(tester, '02-profile');
    await tester.tapAt(const Offset(20, 60));
    await _wait(tester, const Duration(seconds: 2));

    // Nawigacja po trasie A→B, z pozycją z symulatora w ruchu.
    await tester.tap(find.text('Jedź'));
    await _waitFor(tester, find.text('przyjazd'));
    final end = DateTime.now().add(const Duration(seconds: 40));
    while (DateTime.now().isBefore(end) &&
        find.text('Czekam na sygnał…').evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    // Widok śledzący 2D zamiast izometrii: w buildzie debug (a symulator
    // iOS innego nie ma) kafle rysują się w Darcie wolniej, niż kamera
    // jedzie za pozycją, i perspektywa 3D zostaje w większości szara.
    await tester.tap(find.text('3D'));
    await _wait(tester, const Duration(seconds: 15));
    await shot(tester, '03-nawigacja');
    await tester.longPress(find.text('Koniec'));
    await _waitFor(tester, find.text('Udostępnij'));
    await _wait(tester, const Duration(seconds: 2));

    // Pętla spod startu — arkusz wyboru.
    await tester.tap(find.text('Pętla').first);
    await _waitFor(tester, find.text('Ułóż pętlę'));
    await _wait(tester, const Duration(seconds: 1));
    await shot(tester, '04-petla-wybor');

    await tester.tap(find.text('Ułóż pętlę'));
    await _waitFor(tester, find.text('Warianty pętli'),
        timeout: const Duration(seconds: 120));
    await _wait(tester, const Duration(seconds: 6));
    await shot(tester, '05-petla-warianty');
  });
}
