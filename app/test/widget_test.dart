import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/src/data/instance_config.dart';
import 'package:moto_azymut/src/planner/planner_model.dart';
import 'package:moto_azymut/src/navigation/position_source.dart';
import 'package:moto_azymut/src/map/map_style.dart';
import 'package:moto_azymut/src/planner/planner_overlays.dart';
import 'package:moto_azymut/src/planner/planner_page.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;
import 'l10n_helpers.dart';

class _StubRouting with core.DefaultRouteAlternatives implements core.RoutingProvider {
  @override
  bool get isOffline => false;

  @override
  bool get supportsRoundTrip => false;

  @override
  Future<core.Route> route(List<core.Waypoint> points, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral, List<core.BlockedArea> blockedAreas = const []}) async =>
      core.Route(
        points: [const core.LatLng(50, 20), const core.LatLng(50.1, 20.1)],
        distanceM: 128400,
        durationS: 9000,
        profileId: profile.id,
      );

  @override
  Future<List<core.Route>> roundTrip(
          core.LatLng start, int distanceM, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral, int? seed}) async =>
      throw UnimplementedError();
}

/// Trasa z przewyzszeniami. Instancja bez danych wysokosciowych i telefon
/// bez pobranego rastra oddaja `null` - stad dwa osobne stuby.
class _HillyRouting extends _StubRouting {
  @override
  Future<core.Route> route(List<core.Waypoint> points, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral, List<core.BlockedArea> blockedAreas = const []}) async =>
      core.Route(
        points: [const core.LatLng(50, 20), const core.LatLng(50.1, 20.1)],
        distanceM: 128400,
        durationS: 9000,
        ascendM: 1420.0,
        descendM: 1380.0,
        profileId: profile.id,
      );
}

/// Liczenie, ktore trwa: bez tego `model.busy` gasnie w tym samym frame'ie
/// i chip „Licze trase…” nigdy nie trafia nad arkusz.
class _SlowRouting extends _StubRouting {
  final _gate = Completer<void>();

  void finish() => _gate.complete();

  @override
  Future<core.Route> route(List<core.Waypoint> points, core.RouteProfile profile,
      {core.ProfileTuning tuning = core.ProfileTuning.neutral, List<core.BlockedArea> blockedAreas = const []}) async {
    await _gate.future;
    return super.route(points, profile, tuning: tuning);
  }
}

PlannerModel _model({core.RoutingProvider? routing}) => PlannerModel(
      routing: routing ?? _StubRouting(),
      profiles: [
        // Jak w produkcji: rdzeń zna samo `id`, nazwę pokazuje warstwa
        // językowa (`MessagePhrases.profileLabel`).
        core.RouteProfile.fromJsonString(
            'curvy', '{"_comment":"c","distance_influence":15,"priority":[]}'),
        core.RouteProfile.fromJsonString(
            'gravel', '{"_comment":"g","distance_influence":25,"priority":[]}'),
      ],
    );

final _instance = InstanceConfig(
  baseUrl: Uri.parse('http://instancja.test'),
  name: 'Instancja testowa',
);

void main() {
  testWidgets('planer startuje z podpowiedzią, a nie z pustym ekranem',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
          model: _model(),
          instance: _instance,
          positions: StreamPositionSource(const Stream.empty()),
        ),
    ));
    expect(find.text('Ta instancja nie ma wyszukiwarki'), findsOneWidget);
    expect(find.text('Dotknij mapy, by dodać punkty'), findsOneWidget);
  });

  testWidgets('atrybucja OSM jest widoczna na mapie — wymóg ODbL',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
          model: _model(),
          instance: _instance,
          positions: StreamPositionSource(const Stream.empty()),
        ),
    ));
    expect(
      find.textContaining('OpenStreetMap'),
      findsOneWidget,
      reason: 'atrybucja nie może chować się w „o programie”',
    );
  });

  testWidgets('po policzeniu trasy widać dystans, czas i udział zakrętów',
      (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.5, 20.5));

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

    expect(find.text('128.4 km'), findsOneWidget);
    expect(find.text('2 h 30 min'), findsOneWidget);
    // Ta trasa nie zna przewyzszen - pasek nie ma ich pokazywac wcale.
    // Zero metrow czytaloby sie jako „plaska trasa".
    expect(find.byIcon(Icons.trending_up), findsNothing);
  });

  testWidgets('przewyższenia pojawiają się tylko wtedy, gdy są znane',
      (tester) async {
    final model = _model(routing: _HillyRouting())
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.5, 20.5));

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

    expect(find.byIcon(Icons.trending_up), findsOneWidget);
    expect(find.text('1420 m'), findsOneWidget);
  });

  testWidgets('chip „liczę” nie przebudowuje arkusza pod sobą',
      (tester) async {
    // Regresja: bez kluczy w stosie warunkowy chip przesuwal indeksy dzieci,
    // Flutter dopasowywal `Positioned` po pozycji i budowal arkusz od nowa —
    // nowy sheet podpinal kontroler, zanim stary zdazyl sie odpiac.
    final routing = _SlowRouting();
    final model = PlannerModel(routing: routing, profiles: [
      core.RouteProfile.fromJsonString(
          'curvy', '{"_comment":"c","distance_influence":15,"priority":[]}'),
    ])
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.5, 20.5));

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
    await tester.pump();

    expect(find.text('Liczę trasę…'), findsOneWidget);
    expect(tester.takeException(), isNull,
        reason: 'arkusz ma przetrwac pojawienie sie chipa nad soba');

    routing.finish();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('przycisk nawigacji pojawia się dopiero po policzeniu trasy',
      (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.5, 20.5));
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
    expect(find.text('Jedź'), findsNothing);
    expect(find.text('Wyznacz trasę'), findsOneWidget);

    await tester.tap(find.text('Wyznacz trasę'));
    await tester.pumpAndSettle();
    expect(find.text('Jedź'), findsOneWidget);
  });

  testWidgets('ostrzeżenie profilu szutrowego pokazuje się przed jazdą',
      (tester) async {
    final model = _model();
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
    model.selectProfile('gravel');
    await tester.pump();
    expect(find.textContaining('Nie każdy motocykl'), findsOneWidget);
  });

  testWidgets('pigułka krętości otwiera listę profili z opisem', (tester) async {
    final model = _model();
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

    // Pigułka pokazuje wybrany profil, nie nazwę kategorii.
    expect(find.text('Maksimum zakrętów'), findsOneWidget);
    await tester.tap(find.text('Maksimum zakrętów'));
    await tester.pumpAndSettle();

    expect(find.text('Jak kręta ma być trasa?'), findsOneWidget);
    await tester.tap(find.text('Szutry'));
    await tester.pumpAndSettle();
    expect(model.profile.id, 'gravel');
  });

  testWidgets('lista punktów pozwala usunąć punkt bez czyszczenia wszystkiego',
      (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.5, 20.5))
      ..addWaypoint(const core.LatLng(50.2, 20.2));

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

    await tester.tap(find.byIcon(Icons.place_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Punkty trasy'), findsOneWidget);
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(3));

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    expect(model.waypoints.length, 2);
  });

  testWidgets('zakazy widać na pigułce, bez otwierania panelu', (tester) async {
    final model = _model();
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

    await tester.tap(find.text('Unikaj'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Promy'));
    await tester.pumpAndSettle();
    // Zamkniecie arkusza tapnieciem w tlo - tak, jak zrobilby to
    // uzytkownik, ktory skonczyl ustawiac.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(model.avoid.ferries, isTrue);
    expect(find.text('Unikaj (1)'), findsOneWidget);
  });

  testWidgets('pętla jest dostępna także na silniku bez round_trip',
      (tester) async {
    // Stub swiadomie deklaruje supportsRoundTrip == false. LoopPlanner
    // sklada petle ze zwyklych zapytan o trase, wiec zdolnosc silnika
    // przestala byc warunkiem - a przycisk przestal znikac.
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: _model(),
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    expect(find.text('Pętla'), findsAtLeastNWidgets(1));
  });

  /// Fotoradar tuz przy trasie stuba (50,20)->(50.1,20.1) i przejazd
  /// kolejowy obok niego. Trasa stuba jest odcinkiem prostym, wiec punkt
  /// w polowie lezy dokladnie na niej.
  core.Hazard camera() => const core.Hazard(
        position: core.LatLng(50.05, 20.05),
        kind: core.HazardKind.speedCamera,
        maxspeedKmh: 70,
        name: '74, Kielce',
      );

  core.Hazard crossing() => const core.Hazard(
        position: core.LatLng(50.06, 20.06),
        kind: core.HazardKind.levelCrossing,
      );

  Future<void> withRoute(WidgetTester tester, PlannerModel model,
      {List<core.Hazard> hazards = const [],
      bool enforcementWarnings = true}) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        hazards: hazards,
        enforcementWarnings: enforcementWarnings,
        onEnforcementWarnings: (_) {},
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.tap(find.text('Wyznacz trasę'));
    await tester.pumpAndSettle();
  }

  testWidgets('przed trasą podsumowanie mówi Brak trasy', (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.1, 20.1));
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
    expect(find.text('Brak trasy'), findsOneWidget);
    expect(find.text('Trasa niepoliczona'), findsNothing);
  });

  testWidgets('tap licznika ostrzeżeń otwiera listę', (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.1, 20.1));

    await withRoute(tester, model, hazards: [camera(), crossing()]);

    await tester.tap(
      find
          .ancestor(
            of: find.byIcon(Icons.warning_amber),
            matching: find.byType(InkWell),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Ostrzeżenia na trasie'), findsOneWidget);
    expect(find.text('Fotoradar'), findsOneWidget);
  });

  testWidgets('chip punktu nie pokazuje surowych współrzędnych', (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.1, 20.1));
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
    expect(find.textContaining('50.000'), findsNothing);
    expect(find.text('Start'), findsAtLeastNWidgets(1));
  });

  testWidgets('arkusz pętli ma presety dystansu', (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: _model(),
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.tap(find.text('Pętla').first);
    await tester.pumpAndSettle();
    for (final km in ['50 km', '100 km', '150 km', '200 km']) {
      expect(find.text(km), findsAtLeastNWidgets(1));
    }
    expect(find.text('30 km'), findsOneWidget);
    expect(find.text('600 km'), findsOneWidget);
  });

  testWidgets('ostrzeżenia pokazują się dopiero przy policzonej trasie',
      (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.1, 20.1));

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        hazards: [camera()],
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    // Bez trasy warstwa regionu zamieniłaby mapę w choinkę.
    expect(find.byIcon(Icons.photo_camera), findsNothing);

    await tester.tap(find.text('Wyznacz trasę'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.photo_camera), findsOneWidget);
  });

  testWidgets('wyłączenie ostrzeżeń o kontroli nie kasuje reszty zagrożeń',
      (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.1, 20.1));

    await withRoute(tester, model,
        hazards: [camera(), crossing()], enforcementWarnings: false);

    expect(find.byIcon(Icons.photo_camera), findsNothing,
        reason: 'w części krajów kierowcy nie wolno z nich korzystać');
    expect(find.byIcon(Icons.train), findsOneWidget,
        reason: 'przejazd kolejowy jest zagrożeniem niezależnie od prawa '
            'o ostrzeganiu przed fotoradarami');
  });

  testWidgets('przełącznik ostrzeżeń siedzi pod zębatką', (tester) async {
    bool? toggled;
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: _model(),
        instance: _instance,
        hazards: [camera()],
        onEnforcementWarnings: (v) => toggled = v,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Ostrzegaj o kontroli prędkości'), findsOneWidget);

    await tester.tap(find.text('Ostrzegaj o kontroli prędkości'));
    await tester.pumpAndSettle();
    expect(toggled, isFalse);
  });

  testWidgets('instancja bez warstwy nie obiecuje ostrzeżeń', (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: _model(),
        instance: _instance,
        onEnforcementWarnings: (_) {},
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Ostrzegaj o kontroli prędkości'), findsNothing);
    expect(find.text('Zmień instancję'), findsOneWidget);
  });

  testWidgets('dotknięcie znacznika mówi, co to za ostrzeżenie i skąd wiemy',
      (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.1, 20.1));

    await withRoute(tester, model, hazards: [
      const core.Hazard(
        position: core.LatLng(50.05, 20.05),
        kind: core.HazardKind.speedCamera,
        maxspeedKmh: 70,
        name: '74, Kielce',
        source: 'gitd',
      ),
    ]);

    await tester.tap(find.byIcon(Icons.photo_camera));
    await tester.pumpAndSettle();

    expect(find.text('Fotoradar'), findsOneWidget);
    expect(find.text('74, Kielce'), findsOneWidget);
    expect(find.text('70'), findsOneWidget, reason: 'tarcza ograniczenia');
    expect(find.text('Rejestr GITD (CANARD), CC0'), findsOneWidget,
        reason: 'licencja wymaga atrybucji przy danych');
  });

  group('punkt trasy pod palcem', () {
    Future<void> zPunktami(WidgetTester tester, PlannerModel model) async {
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
    }

    testWidgets('dotknięcie pinezki pokazuje punkt, a nie kasuje go',
        (tester) async {
      final model = _model()
        ..addWaypoint(const core.LatLng(50, 20))
        ..addWaypoint(const core.LatLng(50.1, 20.1));
      await zPunktami(tester, model);

      // `warnIfMissed`: pinezka siedzi w `Transform.scale` animacji
      // wskoczenia, więc test trafia w jej wnętrze, a nie w sam widget.
      await tester.tap(find.byType(WaypointPin).first, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(model.waypoints, hasLength(2),
          reason: 'samo otwarcie nie zmienia trasy');
      expect(find.text('Start'), findsAtLeastNWidgets(1));
      expect(find.text('50.00000, 20.00000'), findsOneWidget,
          reason: 'najpierw trzeba wiedzieć, w co się trafiło');
      expect(find.text('Przesuń'), findsOneWidget);
      expect(find.text('Usuń'), findsOneWidget);
    });

    testWidgets('„Usuń" kasuje punkt i daje cofnięcie', (tester) async {
      final model = _model()
        ..addWaypoint(const core.LatLng(50, 20))
        ..addWaypoint(const core.LatLng(50.1, 20.1));
      await zPunktami(tester, model);

      // `warnIfMissed`: pinezka siedzi w `Transform.scale` animacji
      // wskoczenia, więc test trafia w jej wnętrze, a nie w sam widget.
      await tester.tap(find.byType(WaypointPin).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Usuń'));
      await tester.pumpAndSettle();

      expect(model.waypoints, hasLength(1));
      await tester.tap(find.text('Cofnij'));
      await tester.pumpAndSettle();
      expect(model.waypoints, hasLength(2));
      expect(model.waypoints.first.position.lat, closeTo(50, 0.0001));
    });

    testWidgets('„Przesuń" przenosi punkt tam, gdzie dotknięto mapy',
        (tester) async {
      final model = _model()
        ..addWaypoint(const core.LatLng(50, 20))
        ..addWaypoint(const core.LatLng(50.1, 20.1));
      await zPunktami(tester, model);

      // `warnIfMissed`: pinezka siedzi w `Transform.scale` animacji
      // wskoczenia, więc test trafia w jej wnętrze, a nie w sam widget.
      await tester.tap(find.byType(WaypointPin).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Przesuń'));
      await tester.pumpAndSettle();

      // Tryb mówi o sobie na ekranie — inaczej dotknięcie mapy raz dodaje
      // punkt, a raz przenosi, i nie widać dlaczego.
      expect(find.text('Przenoszę punkt 1'), findsOneWidget);

      final przed = model.waypoints.first.position;
      // Mapa rozstrzyga dotknięcie dopiero po oknie na podwójne stuknięcie.
      await tester.tapAt(const Offset(120, 320));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(model.waypoints, hasLength(2),
          reason: 'przenoszenie nie dokłada punktu');
      expect(model.waypoints.first.position, isNot(przed));
      expect(find.text('Przenoszę punkt 1'), findsNothing);

      await tester.tap(find.text('Cofnij'));
      await tester.pumpAndSettle();
      expect(model.waypoints.first.position.lat, closeTo(przed.lat, 0.0001));
      expect(model.waypoints.first.position.lon, closeTo(przed.lon, 0.0001));
    });

    testWidgets('„Anuluj" wraca do dodawania punktów', (tester) async {
      final model = _model()
        ..addWaypoint(const core.LatLng(50, 20))
        ..addWaypoint(const core.LatLng(50.1, 20.1));
      await zPunktami(tester, model);

      // `warnIfMissed`: pinezka siedzi w `Transform.scale` animacji
      // wskoczenia, więc test trafia w jej wnętrze, a nie w sam widget.
      await tester.tap(find.byType(WaypointPin).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Przesuń'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anuluj'));
      await tester.pumpAndSettle();

      // Mapa rozstrzyga dotknięcie dopiero po oknie na podwójne stuknięcie.
      await tester.tapAt(const Offset(120, 320));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(model.waypoints, hasLength(3),
          reason: 'po anulowaniu dotknięcie mapy znowu dodaje punkt');
    });
  });

  testWidgets('bez geokodera pasek wyszukiwania mówi to wprost',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: _model(),
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    expect(find.text('Ta instancja nie ma wyszukiwarki'), findsOneWidget);
    expect(find.text('Szukaj miejsca'), findsNothing);
  });

  testWidgets('wyszukane miejsce ląduje jako punkt trasy', (tester) async {
    final model = _model();
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: model,
        instance: _instance,
        geocoder: _StubGeocoder(),
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));

    await tester.tap(find.text('Szukaj miejsca'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Kielce');
    // Zapytanie leci po 350 ms ciszy - bez tego strzelalibysmy po kazdej literze.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('świętokrzyskie'), findsOneWidget);

    await tester.tap(find.text('świętokrzyskie'));
    await tester.pumpAndSettle();

    expect(model.waypoints.length, 1);
    expect(model.waypoints.single.name, 'Kielce');
    expect(model.waypoints.single.position.lat, 50.8661);
  });

  testWidgets('brak wyników mówi o tym zamiast pustej listy', (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: PlannerPage(
        model: _model(),
        instance: _instance,
        geocoder: _StubGeocoder(empty: true),
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));

    await tester.tap(find.text('Szukaj miejsca'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Atlantyda');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Nic nie znaleziono.'), findsOneWidget);
  });

  group('regiony offline', () {
    // Stub liczy trasę (50,20) -> (50.1,20.1). Region świętokrzyski jej
    // nie obejmuje, więc po policzeniu musi paść komunikat - ARCHITECTURE
    // mówi wprost: komunikat, nie cichy błąd.
    const region = core.OfflineRegion(
      id: 'swietokrzyskie',
      name: 'Świętokrzyskie',
      bounds: core.BBox(50.17, 19.69, 51.35, 21.88),
    );
    const wide = core.OfflineRegion(
      id: 'polska',
      name: 'Polska',
      bounds: core.BBox(49.0, 14.0, 55.0, 24.5),
    );

    Future<void> calculate(WidgetTester tester) async {
      await tester.tap(find.text('Wyznacz trasę'));
      await tester.pumpAndSettle();
    }

    testWidgets('trasa poza pobranym regionem daje ostrzeżenie przed jazdą',
        (tester) async {
      final model = _model()
        ..addWaypoint(const core.LatLng(50, 20))
        ..addWaypoint(const core.LatLng(50.1, 20.1));
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: PlannerPage(
          model: model,
          instance: _instance,
          offlineRegions: const [region],
          onOpenRegions: () {},
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ));

      await calculate(tester);

      expect(find.textContaining('poza pobranymi regionami'), findsOneWidget);
      expect(find.text('Regiony'), findsOneWidget,
          reason: 'z komunikatu ma być jak wejść w pobieranie');
    });

    testWidgets('trasa w pobranym regionie nie zawraca głowy', (tester) async {
      final model = _model()
        ..addWaypoint(const core.LatLng(50, 20))
        ..addWaypoint(const core.LatLng(50.1, 20.1));
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: PlannerPage(
          model: model,
          instance: _instance,
          offlineRegions: const [wide],
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ));

      await calculate(tester);

      expect(find.textContaining('regionami'), findsNothing);
    });

    testWidgets('bez pobranych regionów nie ma o czym ostrzegać',
        (tester) async {
      final model = _model()
        ..addWaypoint(const core.LatLng(50, 20))
        ..addWaypoint(const core.LatLng(50.1, 20.1));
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

      await calculate(tester);

      expect(find.textContaining('regionami'), findsNothing);
    });

    testWidgets('wejście w regiony siedzi pod zębatką', (tester) async {
      var opened = false;
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: PlannerPage(
          model: _model(),
          instance: _instance,
          onOpenRegions: () => opened = true,
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ));

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Regiony offline'));
      await tester.pumpAndSettle();

      expect(opened, isTrue);
    });
  });

  group('tryb ciemny mapy', () {
    // Kafle nie biorą kolorów z ThemeData, tylko ze stylu wektorowego —
    // bez tego mapa świeciła na biało pod ciemnym interfejsem.
    Future<String> pump(WidgetTester tester, Brightness brightness) async {
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        theme: ThemeData(brightness: brightness),
        home: PlannerPage(
          model: _model(),
          instance: _instance,
          mapStyle: _baseStyle(),
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ));
      // Warstwa kafli nastawia po starcie jednorazowy timer (grid_layer).
      await tester.pump(const Duration(seconds: 4));
      return tester
          .widget<VectorTileLayer>(find.byType(VectorTileLayer))
          .theme
          .id;
    }

    testWidgets('jasny motyw rysuje kafle wariantem dziennym', (tester) async {
      expect(await pump(tester, Brightness.light), 'moto-basic');
    });

    testWidgets('ciemny motyw rysuje kafle wariantem nocnym', (tester) async {
      expect(await pump(tester, Brightness.dark), 'moto-basic-dark');
    });
  });

  group('mapa krętości', () {
    testWidgets('instancja bez tej warstwy nie pokazuje przełącznika',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: PlannerPage(
          model: _model(),
          instance: _instance,
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ));
      expect(find.byTooltip('Pokaż mapę krętości'), findsNothing);
      expect(find.text('bardzo kręte'), findsNothing);
    });

    testWidgets('przełącznik melduje zmianę na zewnątrz', (tester) async {
      bool? asked;
      await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: PlannerPage(
          model: _model(),
          instance: _instance,
          curvyStyle: _curvyStyle(),
          onCurvyMap: (on) => asked = on,
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ));

      // Stan warstwy trzyma SettingsStore, wiec ekran o niego prosi,
      // a nie przelacza sam siebie - inaczej wybor gubilby sie przy
      // kazdym powrocie z nawigacji.
      await tester.tap(find.byTooltip('Pokaż mapę krętości'));
      expect(asked, isTrue);
      expect(find.text('bardzo kręte'), findsNothing);
    });

    testWidgets('włączona warstwa tłumaczy swoje kolory po rozwinięciu',
        (tester) async {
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
      // Warstwa kafli nastawia po starcie jednorazowy timer (grid_layer),
      // wiec bez przewiniecia czasu test konczy sie z wiszacym timerem.
      await tester.pump(const Duration(seconds: 4));

      expect(find.byType(CurvyLegend), findsOneWidget);
      await tester.tap(find.byType(CurvyLegend));
      await tester.pumpAndSettle();
      for (final label in ['bardzo kręte', 'kręte', 'lekko kręte']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byTooltip('Ukryj mapę krętości'), findsOneWidget);
    });

    /// Linia trasy zasłania nakładkę, więc po policzeniu trasy nie dało się
    /// już zobaczyć, czy prowadzi kręto, czy prosto — kolory pod spodem
    /// dotyczyły dróg **obok** niej. Trasa koloruje się więc sama, tymi
    /// samymi kolorami, co legenda.
    testWidgets('trasa koloruje się krętością, gdy warstwa jest włączona',
        (tester) async {
      final model = _kretyModel()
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

      final kolory = _koloryTrasy(tester);
      final zLegendy = {for (final b in MapStyle.curvyLegend) Color(b.color)};
      expect(kolory.intersection(zLegendy), isNotEmpty,
          reason: 'trasa ma nosić kolory z legendy krętości');
    });

    testWidgets('bez warstwy trasa zostaje jednokolorowa', (tester) async {
      // Ta sama kręta trasa, co wyżej — różnicą jest wyłącznie przełącznik.
      final model = _kretyModel()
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
          positions: StreamPositionSource(const Stream.empty()),
        ),
      ));
      await tester.pump(const Duration(seconds: 4));

      final kolory = _koloryTrasy(tester);
      final zLegendy = {for (final b in MapStyle.curvyLegend) Color(b.color)};
      expect(kolory.intersection(zLegendy), isEmpty,
          reason: 'domyślny planer nie zmienia wyglądu trasy');
    });
  });
}

/// Silnik zwracający serpentynę zamiast prostej — do sprawdzania, czy trasa
/// koloruje się krętością. Zygzak co 40 m daje krętość daleko poniżej 0,7,
/// czyli pasmo „bardzo kręte”.
class _KretaRouting with core.DefaultRouteAlternatives implements core.RoutingProvider {
  @override
  bool get isOffline => false;

  @override
  bool get supportsRoundTrip => false;

  @override
  Future<core.Route> route(List<core.Waypoint> points, core.RouteProfile profile,
      {core.ProfileTuning tuning = core.ProfileTuning.neutral, List<core.BlockedArea> blockedAreas = const []}) async {
    const start = core.LatLng(50, 20);
    final pts = <core.LatLng>[
      for (var i = 0; i < 80; i++)
        core.destination(
          core.destination(start, i * 40.0, 90),
          i.isEven ? 120 : -120,
          0,
        ),
    ];
    return core.Route(
      points: pts,
      distanceM: core.pathLength(pts),
      durationS: 900,
      profileId: profile.id,
    );
  }

  @override
  Future<List<core.Route>> roundTrip(
          core.LatLng start, int distanceM, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral,
          int? seed}) async =>
      throw UnimplementedError();
}

PlannerModel _kretyModel() => PlannerModel(
      routing: _KretaRouting(),
      profiles: [
        core.RouteProfile.fromJsonString('curvy',
            '{"_comment":"Maksimum zakrętów","distance_influence":15,"priority":[]}'),
      ],
    );

/// Kolory linii trasy odczytane z drzewa — to jest to, co widzi użytkownik.
Set<Color> _koloryTrasy(WidgetTester tester) => {
      for (final layer in tester.widgetList<PolylineLayer>(
          find.byType(PolylineLayer)))
        for (final line in layer.polylines) line.color,
    };

/// Geokoder bez sieci. Zwraca jedno miasto albo nic.
class _StubGeocoder implements core.Geocoder {
  _StubGeocoder({this.empty = false});

  final bool empty;

  @override
  Future<List<core.Place>> search(String query,
      {core.LatLng? near, int limit = 8}) async {
    if (empty) return const [];
    return const [
      core.Place(
        position: core.LatLng(50.8661, 20.6286),
        label: 'Kielce',
        detail: 'świętokrzyskie',
        kind: 'city',
      ),
    ];
  }
}

/// Źródło kafli, które niczego nie pobiera. Test sprawdza sterowanie
/// warstwą, a nie renderer — sieci w testach widgetowych nie ma.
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

/// Mapa podstawowa: oba warianty jasności z prawdziwych assetów, źródło puste.
MapStyle _baseStyle() {
  vtr.Theme read(String asset) => vtr.ThemeReader().read(
        jsonDecode(File(asset).readAsStringSync()) as Map<String, dynamic>,
      );
  return MapStyle(
    theme: read(MapStyle.styleAsset),
    darkTheme: read(MapStyle.darkStyleAsset),
    providers: TileProviders({MapStyle.sourceName: _EmptyTiles()}),
  );
}

/// Nakładka „mapa krętości” z prawdziwym stylem z assetów i pustym źródłem.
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
