import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/src/data/instance_config.dart';
import 'package:moto_router/src/planner/planner_model.dart';
import 'package:moto_router/src/navigation/position_source.dart';
import 'package:moto_router/src/map/map_style.dart';
import 'package:moto_router/src/planner/planner_page.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

class _StubRouting implements core.RoutingProvider {
  @override
  bool get isOffline => false;

  @override
  bool get supportsRoundTrip => false;

  @override
  Future<core.Route> route(List<core.Waypoint> points, core.RouteProfile profile,
          {core.ProfileTuning tuning = core.ProfileTuning.neutral}) async =>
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

void main() {
  testWidgets('planer startuje z podpowiedzią, a nie z pustym ekranem',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PlannerPage(
          model: _model(),
          instance: _instance,
          positions: StreamPositionSource(const Stream.empty()),
        ),
    ));
    expect(find.text('Instancja testowa'), findsOneWidget);
    expect(find.text('Dotknij mapy, by dodać punkty'), findsOneWidget);
  });

  testWidgets('atrybucja OSM jest widoczna na mapie — wymóg ODbL',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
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
  });

  testWidgets('przycisk nawigacji jest nieaktywny, dopóki nie ma trasy',
      (tester) async {
    final model = _model();
    await tester.pumpWidget(MaterialApp(
      home: PlannerPage(
        model: model,
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    // Przycisk ma teraz podpis „Jedź" zamiast samej ikony - tooltip na
    // ekranie dotykowym nie istnieje.
    // `FilledButton.tonalIcon` tworzy prywatna podklase, a byType dopasowuje
    // typ dokladnie - stad szukanie przodka po predykacie.
    final navigate = tester.widget<ButtonStyleButton>(
      find
          .ancestor(
            of: find.text('Jedź'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          )
          .first,
    );
    expect(navigate.onPressed, isNull);
  });

  testWidgets('ostrzeżenie profilu szutrowego pokazuje się przed jazdą',
      (tester) async {
    final model = _model();
    await tester.pumpWidget(MaterialApp(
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
      home: PlannerPage(
        model: _model(),
        instance: _instance,
        positions: StreamPositionSource(const Stream.empty()),
      ),
    ));
    expect(find.text('Pętla'), findsOneWidget);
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

  testWidgets('ostrzeżenia pokazują się dopiero przy policzonej trasie',
      (tester) async {
    final model = _model()
      ..addWaypoint(const core.LatLng(50, 20))
      ..addWaypoint(const core.LatLng(50.1, 20.1));

    await tester.pumpWidget(MaterialApp(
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

  testWidgets('bez geokodera pasek wyszukiwania mówi to wprost',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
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

  group('mapa krętości', () {
    testWidgets('instancja bez tej warstwy nie pokazuje przełącznika',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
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

    testWidgets('włączona warstwa tłumaczy swoje kolory', (tester) async {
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
      // Warstwa kafli nastawia po starcie jednorazowy timer (grid_layer),
      // wiec bez przewiniecia czasu test konczy sie z wiszacym timerem.
      await tester.pump(const Duration(seconds: 4));

      for (final band in MapStyle.curvyLegend) {
        expect(find.text(band.label), findsOneWidget);
      }
      expect(find.byTooltip('Ukryj mapę krętości'), findsOneWidget);
    });
  });
}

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

/// Nakładka „mapa krętości” z prawdziwym stylem z assetów i pustym źródłem.
MapStyle _curvyStyle() => MapStyle(
      theme: vtr.ThemeReader().read(
        jsonDecode(File('assets/style/curvy-overlay.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
      providers: TileProviders({MapStyle.curvySourceName: _EmptyTiles()}),
    );
