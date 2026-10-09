import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/src/data/instance_config.dart';
import 'package:moto_azymut/src/map/map_style.dart';
import 'package:moto_azymut/src/navigation/position_source.dart';
import 'package:moto_azymut/src/planner/planner_model.dart';
import 'package:moto_azymut/src/planner/planner_page.dart';
import 'package:moto_azymut/src/ui/ui.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;
import 'l10n_helpers.dart';

/// Testy układu na **ekranie telefonu**, nie na domyślnych 800×600 z testów
/// widgetowych. Przy 411 dp paski poziome zaczynają wychodzić poza ekran,
/// a tego nie widać w żadnym teście logiki — wyszło dopiero na emulatorze
/// („A RenderFlex overflowed by 220 pixels on the right”).
///
/// Overflow wywala test sam z siebie, więc asercją jest samo narysowanie.
class _Routing with core.DefaultRouteAlternatives implements core.RoutingProvider {
  @override
  bool get isOffline => false;

  @override
  bool get supportsRoundTrip => true;

  @override
  Future<core.Route> route(List<core.Waypoint> points, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral, List<core.BlockedArea> blockedAreas = const []}) async =>
      core.Route(
        points: [for (final w in points) w.position],
        distanceM: 187400,
        durationS: 9000,
        profileId: profile.id,
      );

  @override
  Future<List<core.Route>> roundTrip(
          core.LatLng start, int distanceM, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral, int? seed}) async =>
      throw UnimplementedError();
}

class _EmptyTiles implements VectorTileProvider {
  @override
  Future<Uint8List> provide(TileIdentity tile) async => Uint8List(0);

  @override
  int get maximumZoom => 14;

  @override
  int get minimumZoom => 6;

  @override
  TileProviderType get type => TileProviderType.vector;
}

MapStyle _curvyStyle() {
  final theme = vtr.ThemeReader().read(
    jsonDecode(File('assets/style/curvy-overlay.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  // Nakładka nie ma osobnego wariantu nocnego — tak samo jak w aplikacji.
  return MapStyle(
    theme: theme,
    darkTheme: theme,
    providers: TileProviders({MapStyle.curvySourceName: _EmptyTiles()}),
  );
}

PlannerModel _model() => PlannerModel(
      routing: _Routing(),
      profiles: [
        core.RouteProfile.fromJsonString('curvy',
            '{"_comment":"Maksimum zakrętów","distance_influence":15,"priority":[]}'),
      ],
    );

final _instance = InstanceConfig(
  baseUrl: Uri.parse('http://instancja.test'),
  name: 'Moto Azymut (swietokrzyskie, lokalnie)',
);

void main() {
  /// Pixel 7: 1080×2400 przy 2.625, czyli 411×914 dp. Węższego telefonu
  /// z Androidem 13+ w praktyce nie ma.
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
  }

  testWidgets('trzy warianty pętli mieszczą się w szerokości telefonu',
      (tester) async {
    phone(tester);
    final model = _model();
    await model.planLoop(
        start: const core.LatLng(50, 20), distanceM: 200000, seed: 3);
    expect(model.loopVariants.length, greaterThan(1));

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.pump();
  });

  testWidgets('podsumowanie trasy mieści się w karcie', (tester) async {
    phone(tester);
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.9, 21.4));
    await model.calculate();

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.pump();
  });

  testWidgets('podsumowanie przeżywa powiększoną czcionkę systemową',
      (tester) async {
    phone(tester);
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.9, 21.4));
    await model.calculate();

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: PlannerPage(
          model: model,
          instance: _instance,
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ),
    ));
    await tester.pump();
  });

  /// Arkusz w stanie złożonym musi pokazywać **całą** akcję. Arkusz,
  /// w którym trzeba przewinąć, żeby dojść do „Jedź”, jest gorszy od
  /// dawnego paska przyklejonego na stałe.
  void oczekujWidoczny(WidgetTester tester, Finder finder) {
    final rect = tester.getRect(finder);
    final ekran = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(rect.bottom, lessThanOrEqualTo(ekran),
        reason: 'element wystaje poza ekran');
    expect(rect.top, greaterThanOrEqualTo(0.0));
  }

  testWidgets('złożony arkusz mieści akcję główną i oba przyciski',
      (tester) async {
    phone(tester);
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.9, 21.4));
    await model.calculate();

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.pumpAndSettle();

    oczekujWidoczny(tester, find.text('Jedź'));
    oczekujWidoczny(tester, find.text('Udostępnij'));
  });

  testWidgets('złożony arkusz mieści akcje przy powiększonej czcionce',
      (tester) async {
    phone(tester);
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.9, 21.4));
    await model.calculate();

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: PlannerPage(
          model: model,
          instance: _instance,
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    oczekujWidoczny(tester, find.text('Jedź'));
  });

  testWidgets('po policzeniu trasy arkusz sam odsłania podsumowanie',
      (tester) async {
    phone(tester);
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.9, 21.4));

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.tap(find.text('Wyznacz trasę'));
    await tester.pumpAndSettle();

    // Dystans jest z atrapy silnika (187.4 km) — liczy się to, że widać go
    // bez przeciągania arkusza.
    oczekujWidoczny(tester, find.text('187.4 km'));
  });

  testWidgets('legenda mapy krętości mieści się nad paskiem akcji',
      (tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: _model(),
        instance: _instance,
        curvyStyle: _curvyStyle(),
        curvyMap: true,
        onCurvyMap: (_) {},
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.pump(const Duration(seconds: 4));
  });

  /// Przyciski mapy muszą zostać NAD arkuszem.
  ///
  /// Regresja: pozycja kolumny liczyła się z `n.extent * n.maxExtent`, a to
  /// ułamek razy ułamek — ~0,4 zamiast ~840 px. Kolumna siadała więc 16 dp
  /// nad dolną krawędzią ekranu, czyli pod arkuszem: wystawał tylko najwyższy
  /// przycisk (krętość), a zoom był nie do trafienia. Widać to było dopiero
  /// na urządzeniu, bo nic nie przepełniało się ani nie rzucało wyjątkiem.
  testWidgets('przyciski mapy nie chowają się pod arkuszem', (tester) async {
    phone(tester);
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.9, 21.4));
    await model.calculate();

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        curvyStyle: _curvyStyle(),
        curvyMap: true,
        onCurvyMap: (_) {},
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.pump(const Duration(seconds: 4));

    // Górna krawędź *widocznej* płachty arkusza. `ValueKey('sheet')` siedzi
    // na `Positioned.fill`, więc zaczyna się w zerze — mierzymy dekorację
    // w środku `DraggableScrollableSheet`, czyli to, co zasłania mapę.
    final arkusz = tester
        .getTopLeft(find
            .descendant(
              of: find.byType(DraggableScrollableSheet),
              matching: find.byType(DecoratedBox),
            )
            .first)
        .dy;

    // Na telefonie bez +/- — pinch wystarczy. Krętość i GPS zostają.
    for (final tooltip in ['Ukryj mapę krętości', 'Pokaż moją pozycję']) {
      final przycisk = find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(MapButton),
      );
      expect(przycisk, findsOneWidget, reason: '$tooltip ma być na mapie');
      expect(tester.getBottomLeft(przycisk).dy, lessThanOrEqualTo(arkusz),
          reason: '$tooltip wchodzi pod arkusz');
    }
  });

  testWidgets('planer na iPhonie bokiem: liczby trasy w pełnym rozmiarze, '
      'przyciski poza wyspą', (tester) async {
    const ekran = Size(956, 440);
    tester.view.devicePixelRatio = 3.0;
    tester.view.physicalSize = ekran * 3.0;
    tester.view.padding =
        const FakeViewPadding(left: 59 * 3.0, right: 59 * 3.0, bottom: 21 * 3.0);
    addTearDown(tester.view.reset);
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.9, 21.4));
    await model.calculate();
    await tester.pumpWidget(MaterialApp(
      locale: testLocale,
      localizationsDelegates: testDelegates,
      supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        curvyStyle: _curvyStyle(),
        curvyMap: true,
        onCurvyMap: (_) {},
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.pump(const Duration(seconds: 4));

    // Na zrzucie „98.6 km” miało ~5 dp wysokości — FittedBox ściskał rząd
    // do szerokości panelu pomniejszonej o wyspę. W panelu liczby się
    // zawijają, więc zostają w rozmiarze `bodyMedium`.
    final dystans = find.text('187.4 km');
    expect(tester.getSize(dystans).height, greaterThanOrEqualTo(16));

    final gps = find.ancestor(
      of: find.byTooltip('Pokaż moją pozycję'),
      matching: find.byType(MapButton),
    );
    expect(tester.getRect(gps).right, lessThanOrEqualTo(ekran.width - 59));
  });

  /// Planer w poziomie: nawigacja motocyklowa 800×480 (533×320 dp) i pasek
  /// 1280×480. Arkusza nie ma — treść stoi w panelu z lewej, a wszystko,
  /// co pływa nad mapą, musi zaczynać się za panelem i mieścić w wysokości.
  group('planer w poziomie', () {
    const ekrany = {
      '5" 800×480': Size(533, 320),
      'telefon poziomo': Size(844, 390),
      'pasek 1280×480': Size(1280, 480),
    };

    for (final MapEntry(key: nazwa, value: ekran) in ekrany.entries) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('$nazwa, czcionka ×$scale: panel zamiast arkusza',
            (tester) async {
          tester.view.physicalSize = ekran;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          final model = _model()
            ..addWaypoint(const core.LatLng(50, 20))
            ..addWaypoint(const core.LatLng(50.9, 21.4));
          await model.calculate();

          await tester.pumpWidget(MaterialApp(
            locale: testLocale,
            localizationsDelegates: testDelegates,
            supportedLocales: testLocales,
            home: MediaQuery(
              data: MediaQueryData(
                  size: ekran, textScaler: TextScaler.linear(scale)),
              child: PlannerPage(
                model: model,
                instance: _instance,
                curvyStyle: _curvyStyle(),
                curvyMap: true,
                onCurvyMap: (_) {},
                positions: StreamPositionSource(const Stream.empty()),
              ),
            ),
          ));
          await tester.pump(const Duration(seconds: 4));

          expect(find.byType(DraggableScrollableSheet), findsNothing);
          final panel =
              tester.getRect(find.byKey(const ValueKey('sidePanel')));

          // Akcja główna w panelu da się przewinąć do widoku — w poziomie
          // nie ma miejsca na „wszystko bez przewijania”, ale musi być
          // osiągalna, a nie ucięta.
          await tester.scrollUntilVisible(find.text('Jedź'), 50,
              scrollable: find
                  .descendant(
                      of: find.byKey(const ValueKey('sidePanel')),
                      matching: find.byType(Scrollable))
                  .first);
          final jedz = tester.getRect(find.text('Jedź'));
          expect(jedz.bottom, lessThanOrEqualTo(ekran.height));
          expect(jedz.right, lessThanOrEqualTo(panel.right));

          // Przyciski mapy na mapie: za panelem, pod paskiem górnym
          // i w całości na ekranie.
          final pasek = tester.getRect(find.byKey(const ValueKey('topBar')));
          for (final tooltip in ['Ukryj mapę krętości', 'Pokaż moją pozycję']) {
            final przycisk = find.ancestor(
              of: find.byTooltip(tooltip),
              matching: find.byType(MapButton),
            );
            final r = tester.getRect(przycisk);
            expect(r.left, greaterThanOrEqualTo(panel.right),
                reason: '$tooltip pod panelem');
            expect(r.top, greaterThanOrEqualTo(pasek.bottom),
                reason: '$tooltip wchodzi pod pasek górny');
            expect(r.bottom, lessThanOrEqualTo(ekran.height),
                reason: '$tooltip wystaje pod ekran');
          }
        });
      }
    }
  });
}
