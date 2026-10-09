import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/src/settings/offline_routing_page.dart';
import 'l10n_helpers.dart';

Widget _ekran({
  RoutingMode mode = RoutingMode.auto,
  bool hasEngine = true,
  List<String> regions = const ['Świętokrzyskie'],
  bool hasCorridors = true,
  bool hasElevation = false,
  ValueChanged<RoutingMode>? onModeChanged,
}) =>
    MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      home: OfflineRoutingPage(
        mode: mode,
        hasEngine: hasEngine,
        regionsWithGraph: regions,
        hasCorridors: hasCorridors,
        hasElevation: hasElevation,
        onModeChanged: onModeChanged ?? (_) {},
      ),
    );

void main() {
  testWidgets('ekran mówi wprost, czym trasa z telefonu się różni',
      (tester) async {
    await tester.pumpWidget(_ekran());

    // To jest sedno: silnik offline nie zna krętości, a krętość jest tym,
    // po co ta aplikacja istnieje.
    expect(find.textContaining('nie zna krętości dróg'), findsOneWidget);

    // Reszta listy różnic leży poniżej zgięcia, ale ekran ustawień buduje
    // sekcje w całości — także to, czego jeszcze nie widać.
    expect(find.textContaining('Serpentyny górskie'), findsOneWidget);
    expect(find.textContaining('Przewyższeń'), findsOneWidget);
    expect(find.textContaining('Pętle nadal układa'), findsOneWidget);
  });

  testWidgets('bez rastra wysokości ekran mówi, że przewyższeń nie ma',
      (tester) async {
    await tester.pumpWidget(_ekran());

    expect(find.textContaining('nie podaje w ogóle'), findsOneWidget);
    expect(find.textContaining('rastra'), findsOneWidget);
  });

  testWidgets('z rastrem wysokości ekran mówi, że liczba jest przybliżona',
      (tester) async {
    // Różnica wobec instancji nie znika przez to, że przewyższenia się
    // pojawiły — zmienia się tylko na „zgrubniej”. To ma być powiedziane.
    await tester.pumpWidget(_ekran(hasElevation: true));

    expect(find.textContaining('280 m'), findsOneWidget);
    expect(find.textContaining('nie zmyślona'), findsOneWidget);
    expect(find.textContaining('nie podaje w ogóle'), findsNothing);
  });

  testWidgets('brak silnika i brak grafu to dwa różne zdania', (tester) async {
    await tester.pumpWidget(_ekran(hasEngine: false));
    expect(find.textContaining('nie ma silnika routingu'), findsOneWidget);

    await tester.pumpWidget(_ekran(regions: const []));
    await tester.pumpAndSettle();
    // Brak grafu to jedno pobranie, brak silnika to sprawa wersji aplikacji.
    expect(find.textContaining('nie ma pliku routingu'), findsOneWidget);
  });

  testWidgets('gotowy stan wymienia regiony, które policzą trasę',
      (tester) async {
    await tester.pumpWidget(_ekran(regions: const ['Świętokrzyskie', 'Małopolskie']));

    expect(
      find.textContaining('Świętokrzyskie, Małopolskie'),
      findsOneWidget,
    );
  });

  testWidgets('brak bazy korytarzy jest ostrzeżeniem, nie drobiazgiem',
      (tester) async {
    await tester.pumpWidget(_ekran(hasCorridors: false));

    // Bez korytarzy trasy offline sa wyraznie prostsze - to glowny nosnik
    // kretosci bez zasiegu, wiec ekran mowi, gdzie to naprawic.
    expect(find.textContaining('Bazy korytarzy nie ma'), findsOneWidget);
    // Pełna fraza, nie samo „ekranie regionów”: na ten sam ekran odsyła
    // też brakujący raster wysokości.
    expect(find.textContaining('Dobierz ją na ekranie regionów'), findsOneWidget);
  });

  testWidgets('baza korytarzy na telefonie jest potwierdzona', (tester) async {
    await tester.pumpWidget(_ekran(hasCorridors: true));

    expect(find.textContaining('Baza korytarzy jest na telefonie'), findsOneWidget);
  });

  testWidgets('wybór trybu melduje zmianę na zewnątrz', (tester) async {
    RoutingMode? wybrany;
    await tester.pumpWidget(_ekran(onModeChanged: (m) => wybrany = m));

    await tester.tap(find.text('Zawsze telefon, gdy ma dane'));
    await tester.pumpAndSettle();

    expect(wybrany, RoutingMode.preferOffline);
  });

  testWidgets('zaznaczony jest tryb z ustawień', (tester) async {
    await tester.pumpWidget(_ekran(mode: RoutingMode.onlineOnly));

    final zaznaczone = tester
        .widgetList<RadioListTile<RoutingMode>>(find.byType(RadioListTile<RoutingMode>));
    expect(zaznaczone, hasLength(3));

    final grupa = tester.widget<RadioGroup<RoutingMode>>(
        find.byType(RadioGroup<RoutingMode>));
    expect(grupa.groupValue, RoutingMode.onlineOnly);
  });

  testWidgets('tryb „tylko instancja” zapowiada, że bez sieci nie policzy',
      (tester) async {
    await tester.pumpWidget(_ekran());

    expect(find.textContaining('trasa się nie policzy'), findsOneWidget);
  });
}
