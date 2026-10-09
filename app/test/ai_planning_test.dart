import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/src/data/instance_config.dart';
import 'package:moto_router/src/data/instance_compatibility.dart';
import 'package:moto_router/src/text/pl_phrases.dart';
import 'package:moto_router/src/navigation/position_source.dart';
import 'package:moto_router/src/planner/planner_model.dart';
import 'package:moto_router/src/planner/planner_page.dart';
import 'package:moto_router/src/settings/ai_page.dart';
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
        distanceM: 204000,
        durationS: 12600,
        profileId: profile.id,
      );

  @override
  Future<List<core.Route>> roundTrip(
          core.LatLng start, int distanceM, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral, int? seed}) async =>
      throw UnimplementedError();
}

class _StubAi implements core.AiProvider {
  _StubAi({this.intent = const core.TripIntent(maxKm: 200, roundTrip: true)});

  final core.TripIntent intent;

  @override
  bool get isEnabled => true;

  @override
  Future<core.TripIntent> parseIntent(String prompt) async => intent;

  @override
  Future<String> describeRoute(core.RouteSummary summary) async =>
      'Dwieście kilometrów po bocznych drogach, z dwoma zamkami po drodze.';
}

/// Model, który nie zrozumiał zdania. Ma dać komunikat, nie wywrotkę.
class _AngryAi implements core.AiProvider {
  @override
  bool get isEnabled => true;

  @override
  Future<core.TripIntent> parseIntent(String prompt) async =>
      throw core.AiException(const core.AiKeyRejected());

  @override
  Future<String> describeRoute(core.RouteSummary summary) async => '';
}

List<core.RouteProfile> _profiles() => [
      core.RouteProfile.fromJsonString(
          'curvy', '{"_comment":"c","distance_influence":15,"priority":[]}'),
      core.RouteProfile.fromJsonString(
          'gravel', '{"_comment":"g","distance_influence":25,"priority":[]}'),
    ];

PlannerModel _model({core.AiProvider? ai, List<core.Poi>? poi}) {
  final profiles = _profiles();
  return PlannerModel(
    routing: _StubRouting(),
    profiles: profiles,
    tripPlanner: ai == null
        ? null
        : core.TripPlanner(
            ai: ai,
            poi: core.InMemoryPoiSource(poi ??
                const [
                  core.Poi(
                      id: 1,
                      category: 'zamek',
                      name: 'Chęciny',
                      position: core.LatLng(50.1, 20.1)),
                  core.Poi(
                      id: 2,
                      category: 'zamek',
                      name: 'Bodzentyn',
                      position: core.LatLng(50.2, 20.2)),
                ]),
            routing: _StubRouting(),
            profiles: profiles,
          ),
  );
}

final _instance = InstanceConfig(
  baseUrl: Uri.parse('http://instancja.test'),
  name: 'Instancja testowa',
);

Future<void> _pump(
  WidgetTester tester,
  PlannerModel model, {
  InstanceConfig? instance,
}) async {
  await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
    home: PlannerPage(
      model: model,
      instance: instance ?? _instance,
      positions: StreamPositionSource(const Stream.empty()),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('bez warstwy AI nie ma po niej śladu w UI', (tester) async {
    await _pump(tester, _model());
    expect(find.text('Zdaniem'), findsNothing);
  });

  testWidgets('starsza instancja pokazuje baner zamiast Zdaniem', (tester) async {
    final blocked = PlannerModel(
      routing: _StubRouting(),
      profiles: _profiles(),
      tripPlanner: null,
      aiBlockReason: ApiCompatibility.serverTooOld,
    );
    await _pump(
      tester,
      blocked,
      instance: InstanceConfig(
        baseUrl: Uri.parse('http://stara.test'),
        apiVersion: 0,
      ),
    );
    expect(find.text('Zdaniem'), findsNothing);
    expect(
        find.text(const PlStatusPhrases()
            .compatibility(ApiCompatibility.serverTooOld)!),
        findsOneWidget);
  });

  testWidgets('zdanie zamienia się w trasę przez miejsca z bazy',
      (tester) async {
    final model = _model(ai: _StubAi());
    await _pump(tester, model);

    await tester.tap(find.text('Zdaniem'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'kręta pętla, zamki');
    await tester.tap(find.text('Planuj'));
    await tester.pumpAndSettle();

    expect(model.route, isNotNull);
    expect(model.aiStops.map((s) => s.name), ['Chęciny', 'Bodzentyn']);
    // Opis jest od modelu, liczby od silnika — i widać jedno i drugie.
    expect(find.textContaining('Dwieście kilometrów'), findsOneWidget);
    expect(find.textContaining('Chęciny → Bodzentyn'), findsOneWidget);
  });

  testWidgets('zastrzeżenia zostają na ekranie, a nie mrugają SnackBarem',
      (tester) async {
    final model = _model(
      ai: _StubAi(
        intent: const core.TripIntent(maxKm: 200, poiTags: ['wodospad']),
      ),
    );
    await _pump(tester, model);

    await tester.tap(find.text('Zdaniem'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'wodospady');
    await tester.tap(find.text('Planuj'));
    await tester.pumpAndSettle();

    expect(find.textContaining('wodospad'), findsWidgets);
    // Po zamknięciu karta znika i nie wraca sama.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.textContaining('Przez:'), findsNothing);
  });

  testWidgets('padnięta warstwa AI daje komunikat, nie wywrotkę',
      (tester) async {
    final model = _model(ai: _AngryAi());
    await _pump(tester, model);

    await tester.tap(find.text('Zdaniem'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'cokolwiek');
    await tester.tap(find.text('Planuj'));
    await tester.pumpAndSettle();

    expect(model.route, isNull);
    expect(model.error, contains('klucz'));
    expect(find.textContaining('klucz'), findsWidgets);
  });

  testWidgets('ustawienia AI mówią, co wychodzi z telefonu', (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: AiPage(
        settings: const AiSettings(),
        onChanged: (_) {},
        instanceEndpoint: Uri.parse('http://instancja.test/ai'),
        instanceName: 'Instancja testowa',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Co wychodzi z telefonu'), findsOneWidget);
    expect(find.textContaining('nie podaje współrzędnych'), findsOneWidget);
  });

  testWidgets('bez endpointu nie da się włączyć warstwy AI', (tester) async {
    var changes = 0;
    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: AiPage(
        settings: const AiSettings(),
        onChanged: (_) => changes++,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(changes, 0, reason: 'przełącznik bez adresu jest nieaktywny');
    expect(find.textContaining('nie ma czego włączać'), findsOneWidget);
  });

  testWidgets('warstwa AI jest domyślnie wyłączona', (tester) async {
    const settings = AiSettings();
    expect(settings.enabled, isFalse);
    expect(settings.baseUrl, isNull);
  });
}
