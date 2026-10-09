import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/src/data/instance_config.dart';
import 'package:moto_router/src/data/route_library_store.dart';
import 'package:moto_router/src/navigation/position_source.dart';
import 'package:moto_router/src/planner/planner_model.dart';
import 'package:moto_router/src/planner/planner_page.dart';
import 'package:moto_router/src/planner/route_export.dart';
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
        points: [for (final p in points) p.position],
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

/// Podmienia systemowe okno „udostępnij” — testy nie mają jak go zamknąć.
class _SpyExport extends RouteExport {
  const _SpyExport(this.links, this.files);

  final List<core.SharedPlan> links;
  final List<core.Route> files;

  @override
  Future<void> shareLink(core.SharedPlan plan, {String? name}) async {
    links.add(plan);
  }

  @override
  Future<void> share(core.Route route,
      {String? name, List<core.Waypoint> waypoints = const []}) async {
    files.add(route);
  }
}

PlannerModel _model() => PlannerModel(
      routing: _StubRouting(),
      profiles: [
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

Future<GlobalKey<State<PlannerPage>>> _pump(
  WidgetTester tester,
  PlannerModel model, {
  RouteExport export = const RouteExport(),
  Stream<String>? incomingLinks,
  RouteLibraryStore? routeLibrary,
}) async {
  final key = GlobalKey<State<PlannerPage>>();
  await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
    home: PlannerPage(
      key: key,
      model: model,
      instance: _instance,
      export: export,
      incomingLinks: incomingLinks,
      routeLibrary: routeLibrary,
      positions: StreamPositionSource(const Stream.empty()),
    ),
  ));
  return key;
}

void main() {
  testWidgets('udostępnianie daje wybór: link albo plik', (tester) async {
    final links = <core.SharedPlan>[];
    final files = <core.Route>[];
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.5, 20.5));
    await model.calculate();
    await _pump(tester, model, export: _SpyExport(links, files));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Udostępnij'));
    await tester.pumpAndSettle();

    expect(find.text('Link do trasy'), findsOneWidget);
    expect(find.text('Plik GPX'), findsOneWidget);

    await tester.tap(find.text('Link do trasy'));
    await tester.pumpAndSettle();

    expect(files, isEmpty);
    expect(links, hasLength(1));
    expect(links.single.waypoints, hasLength(2));
    expect(links.single.profileId, 'curvy');
  });

  testWidgets('link niesie ustawienia, nie samą geometrię', (tester) async {
    final links = <core.SharedPlan>[];
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.5, 20.5))
      ..selectProfile('gravel')
      ..setTuning(const core.ProfileTuning(curviness: 0.9, detourTolerance: 0.2))
      ..setAvoid(const Avoidances(motorways: true));
    await model.calculate();
    await _pump(tester, model, export: _SpyExport(links, []));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Udostępnij'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link do trasy'));
    await tester.pumpAndSettle();

    final plan = links.single;
    expect(plan.profileId, 'gravel');
    expect(plan.tuning.curviness, closeTo(0.9, 0.001));
    expect(plan.avoid, contains('motorways'));
  });

  testWidgets('wklejony link ląduje na mapie jako punkty do przeliczenia',
      (tester) async {
    final model = _model();
    final key = await _pump(tester, model);
    await tester.pumpAndSettle();

    const plan = core.SharedPlan(
      waypoints: [core.LatLng(49.6, 22.0), core.LatLng(49.3, 22.4)],
      profileId: 'gravel',
      avoid: ['unpaved'],
      name: 'Bieszczady',
    );
    (key.currentState! as dynamic).openSharedLink(
      'jedziemy: ${plan.toUri()}',
    );
    await tester.pumpAndSettle();

    expect(model.waypoints, hasLength(2));
    expect(model.profile.id, 'gravel');
    expect(model.avoid.unpaved, isTrue);
    // Trasa NIE jest policzona: link potrafi przyjść tam, gdzie nie ma sieci.
    expect(model.route, isNull);
    expect(find.textContaining('Bieszczady'), findsOneWidget);
  });

  testWidgets('śmieci zamiast linku mówią o tym wprost', (tester) async {
    final model = _model();
    final key = await _pump(tester, model);
    await tester.pumpAndSettle();

    (key.currentState! as dynamic).openSharedLink('https://example.com/kot');
    await tester.pumpAndSettle();

    expect(find.text('To nie jest link z trasą.'), findsOneWidget);
    expect(model.waypoints, isEmpty);
  });

  testWidgets('profil z linku, którego ta instancja nie zna, nie podmienia trasy',
      (tester) async {
    final model = _model();
    final key = await _pump(tester, model);
    await tester.pumpAndSettle();

    const plan = core.SharedPlan(
      waypoints: [core.LatLng(50.0, 20.0), core.LatLng(50.4, 20.4)],
      profileId: 'enduro_2030',
    );
    (key.currentState! as dynamic).openSharedLink(plan.toUri().toString());
    await tester.pumpAndSettle();

    expect(model.profile.id, 'curvy', reason: 'zostaje profil z tej instancji');
    expect(model.waypoints, hasLength(2));
  });

  testWidgets('link z systemu otwiera się sam, bez wklejania', (tester) async {
    // Odpowiednik dotknięcia linku na czacie: intent z Androida wpada
    // strumieniem do planera.
    final incoming = StreamController<String>();
    addTearDown(incoming.close);
    final model = _model();
    await _pump(tester, model, incomingLinks: incoming.stream);
    await tester.pumpAndSettle();

    const plan = core.SharedPlan(
      waypoints: [core.LatLng(50.0, 20.0), core.LatLng(50.4, 20.4)],
    );
    incoming.add(plan.toUri().toString());
    await tester.pumpAndSettle();

    expect(model.waypoints, hasLength(2));
  });

  testWidgets('import i link nie są już w menu rozwijanym', (tester) async {
    await _pump(tester, _model());
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();

    expect(find.text('Importuj GPX'), findsNothing);
    expect(find.text('Otwórz link'), findsNothing);
  });
}
