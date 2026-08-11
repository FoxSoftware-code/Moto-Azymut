import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/src/data/instance_config.dart';
import 'package:moto_router/src/map/map_style.dart';
import 'package:moto_router/src/navigation/position_source.dart';
import 'package:moto_router/src/planner/planner_model.dart';
import 'package:moto_router/src/planner/planner_page.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

/// Testy układu na **ekranie telefonu**, nie na domyślnych 800×600 z testów
/// widgetowych. Przy 411 dp paski poziome zaczynają wychodzić poza ekran,
/// a tego nie widać w żadnym teście logiki — wyszło dopiero na emulatorze
/// („A RenderFlex overflowed by 220 pixels on the right”).
///
/// Overflow wywala test sam z siebie, więc asercją jest samo narysowanie.
class _Routing implements core.RoutingProvider {
  @override
  bool get isOffline => false;

  @override
  bool get supportsRoundTrip => true;

  @override
  Future<core.Route> route(List<core.Waypoint> points, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral}) async =>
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

MapStyle _curvyStyle() => MapStyle(
      theme: vtr.ThemeReader().read(
        jsonDecode(File('assets/style/curvy-overlay.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
      providers: TileProviders({MapStyle.curvySourceName: _EmptyTiles()}),
    );

PlannerModel _model() => PlannerModel(
      routing: _Routing(),
      profiles: [
        core.RouteProfile.fromJsonString('curvy',
            '{"_comment":"Maksimum zakrętów","distance_influence":15,"priority":[]}'),
      ],
    );

final _instance = InstanceConfig(
  baseUrl: Uri.parse('http://instancja.test'),
  name: 'moto-router (swietokrzyskie, lokalnie)',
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

  testWidgets('legenda mapy krętości mieści się nad paskiem akcji',
      (tester) async {
    phone(tester);
    await tester.pumpWidget(MaterialApp(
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
}
