import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moto_router/src/settings/appearance_page.dart';
import 'package:moto_router/src/ui/ui.dart';
import 'l10n_helpers.dart';

/// Motyw jest jedyną rzeczą, którą widać na **każdym** ekranie, więc jego
/// awaria nie jest awarią jednego widoku. Test pilnuje tego, co łatwo
/// zepsuć niezauważenie: brakującego tokenu w jednej z palet i tokenu
/// przezroczystego, który na mapie znaczy „nie ma go wcale”.
void main() {
  test('każda paleta daje komplet tokenów w obu jasnościach', () {
    for (final palette in MotoPalette.values) {
      for (final brightness in Brightness.values) {
        final theme = motoTheme(palette, brightness);
        final tokens = theme.extension<MotoTokens>();
        expect(tokens, isNotNull,
            reason: '${palette.name}/${brightness.name} bez tokenów');
        expect(theme.colorScheme.brightness, brightness);

        // Kolory rysowane na mapie muszą być kryjące: półprzezroczysta
        // linia trasy na kaflach OSM znika przy każdym skrzyżowaniu.
        for (final kolor in [
          tokens!.routeLine,
          tokens.routeCasing,
          tokens.hereDot,
          tokens.hazard,
          tokens.hazardSurface,
          tokens.startPin,
        ]) {
          expect(kolor.a, 1.0, reason: 'przezroczysty token w ${palette.name}');
        }
      }
    }
  });

  test('linia trasy odcina się od swojej obwódki', () {
    // Obwódka istnieje po to, żeby oddzielić trasę od tła. Gdyby oba kolory
    // były podobne, cała robota szłaby na marne — a taki błąd widać dopiero
    // na mapie, nie w kodzie.
    for (final palette in MotoPalette.values) {
      for (final brightness in Brightness.values) {
        final t = palette.tokens(brightness);
        final roznica = (t.routeLine.r - t.routeCasing.r).abs() +
            (t.routeLine.g - t.routeCasing.g).abs() +
            (t.routeLine.b - t.routeCasing.b).abs();
        expect(roznica, greaterThan(0.5),
            reason: '${palette.name}/${brightness.name}: trasa zlewa się '
                'z obwódką');
      }
    }
  });

  test('nieznana nazwa palety wraca do domyślnej, zamiast wywracać start', () {
    expect(MotoPalette.byName('nie ma takiej'), MotoPalette.ziemia);
    expect(MotoPalette.byName(null), MotoPalette.ziemia);
    expect(MotoPalette.byName('azymut'), MotoPalette.azymut);
  });

  testWidgets('ekran wyglądu melduje wybór palety i jasności', (tester) async {
    MotoPalette? wybrana;
    ThemeMode? tryb;

    await tester.pumpWidget(MaterialApp(
        locale: testLocale,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
      theme: motoTheme(MotoPalette.ziemia, Brightness.light),
      home: AppearancePage(
        palette: MotoPalette.ziemia,
        themeMode: ThemeMode.system,
        onPalette: (p) => wybrana = p,
        onThemeMode: (m) => tryb = m,
      ),
    ));

    await tester.tap(find.text('Azymut'));
    await tester.pumpAndSettle();
    expect(wybrana, MotoPalette.azymut);

    await tester.tap(find.text('Ciemny'));
    await tester.pumpAndSettle();
    expect(tryb, ThemeMode.dark);
  });
}
