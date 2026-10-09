import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/src/data/instance_config.dart';
import 'package:moto_azymut/src/planner/planner_model.dart';
import 'package:moto_azymut/src/planner/planner_page.dart';
import 'l10n_helpers.dart';

/// Silnik oddający trasę z zadanym [core.RouteSource].
class _Routing with core.DefaultRouteAlternatives implements core.RoutingProvider {
  _Routing(this.source);

  final core.RouteSource? source;

  @override
  bool get isOffline => source?.offline ?? false;

  @override
  bool get supportsRoundTrip => false;

  @override
  Future<core.Route> route(
    List<core.Waypoint> points,
    core.RouteProfile profile, {
    core.ProfileTuning tuning = core.ProfileTuning.neutral,
    List<core.BlockedArea> blockedAreas = const [],
  }) async =>
      core.Route(
        points: const [core.LatLng(50, 20), core.LatLng(50.1, 20.1)],
        distanceM: 128400,
        durationS: 9000,
        profileId: profile.id,
        source: source,
      );

  @override
  Future<List<core.Route>> roundTrip(
    core.LatLng start,
    int distanceM,
    core.RouteProfile profile, {
    core.ProfileTuning tuning = core.ProfileTuning.neutral,
    int? seed,
  }) async =>
      throw UnimplementedError();
}

PlannerModel _model(core.RouteSource? source) => PlannerModel(
      routing: _Routing(source),
      profiles: [
        core.RouteProfile.fromJsonString(
            'curvy', '{"_comment":"c","distance_influence":15,"priority":[]}'),
      ],
    );

final _instance = InstanceConfig(
  baseUrl: Uri.parse('http://instancja.test'),
  name: 'Instancja testowa',
);

/// Stawia planer z policzoną trasą.
Future<PlannerModel> _zPolicznonaTrasa(
  WidgetTester tester,
  core.RouteSource? source,
) async {
  final model = _model(source)
    ..addWaypoint(const core.LatLng(50, 20))
    ..addWaypoint(const core.LatLng(50.1, 20.1));

  await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
    home: PlannerPage(model: model, instance: _instance),
  ));
  await model.calculate();
  await tester.pumpAndSettle();
  return model;
}

void main() {
  testWidgets('trasa z instancji nie zaśmieca ekranu paskiem', (tester) async {
    await _zPolicznonaTrasa(
      tester,
      const core.RouteSource(engine: 'graphhopper', offline: false),
    );

    // To jest stan domyślny. Pasek przy każdej trasie byłby szumem.
    expect(find.textContaining('Policzone na telefonie'), findsNothing);
  });

  testWidgets('trasa z telefonu mówi, że policzył ją telefon', (tester) async {
    await _zPolicznonaTrasa(
      tester,
      const core.RouteSource(
        engine: 'valhalla',
        offline: true,
        corridorNames: ['Przełęcz Salomona', 'Serpentyny'],
      ),
    );

    expect(find.textContaining('Policzone na telefonie'), findsOneWidget);
    expect(find.textContaining('Przełęcz Salomona'), findsOneWidget);
  });

  testWidgets('brak korytarzy jest powiedziany wprost, nie przemilczany',
      (tester) async {
    await _zPolicznonaTrasa(
      tester,
      const core.RouteSource(engine: 'valhalla', offline: true),
    );

    // Bez bazy korytarzy silnik nie ma czym premiować zakrętów - trasa
    // wychodzi wyraźnie prostsza i użytkownik ma prawo wiedzieć dlaczego.
    expect(
      find.textContaining('bez bazy korytarzy'),
      findsOneWidget,
    );
    expect(find.textContaining('prostsza'), findsOneWidget);
  });

  testWidgets('zejście profilu nie jest ciche', (tester) async {
    await _zPolicznonaTrasa(
      tester,
      const core.RouteSource(
        engine: 'valhalla',
        offline: true,
        corridorNames: ['Przełęcz'],
        degradedFrom: 'curvy_hills',
      ),
    );

    // Użytkownik prosił o góry, dostał zakręty.
    expect(find.textContaining('nie zna nachyleń'), findsOneWidget);
  });

  testWidgets('przejście na telefon po awarii sieci jest wytłumaczone',
      (tester) async {
    await _zPolicznonaTrasa(
      tester,
      const core.RouteSource(
        engine: 'valhalla',
        offline: true,
        note: core.RouteNote.instanceUnreachableUsedPhone,
      ),
    );

    expect(find.textContaining('Instancja nieosiągalna'), findsOneWidget);
  });

  testWidgets('trasa bez opisu źródła nie wywraca ekranu', (tester) async {
    // Starsze wywołania nie ustawiają RouteSource - pole jest opcjonalne.
    await _zPolicznonaTrasa(tester, null);

    expect(find.textContaining('Policzone na telefonie'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
