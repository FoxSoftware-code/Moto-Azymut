import 'package:flutter/material.dart';

import 'palettes.dart';
import 'tokens.dart';

/// Motyw aplikacji.
///
/// Wcześniej były to dwie linijki z `colorSchemeSeed` w `main.dart`, a każdy
/// widget dobierał sobie elewację, promień i wysokość przycisku sam. Efekt
/// był taki, że ten sam przycisk miał 48 dp w jednym ekranie i 52 dp
/// w drugim, a arkusze różniły się promieniem. Tutaj ustala się to raz.
ThemeData motoTheme(MotoPalette palette, Brightness brightness) {
  final scheme = palette.scheme(brightness);
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);

  return base.copyWith(
    extensions: [palette.tokens(brightness)],
    scaffoldBackgroundColor: scheme.surface,

    // Akcja główna ma rozmiar celu z rękawicy, wszędzie ten sam.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, MotoTouch.action),
        shape: const RoundedRectangleBorder(borderRadius: MotoRadius.md),
        textStyle: base.textTheme.titleSmall,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, MotoTouch.action),
        shape: const RoundedRectangleBorder(borderRadius: MotoRadius.md),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
    ),

    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(borderRadius: MotoRadius.lg),
      clipBehavior: Clip.antiAlias,
    ),

    // Arkusze: jeden promień na całą aplikację (wcześniej `_sheetRadius`
    // w sheets.dart i osobne wartości w planerze).
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: MotoRadius.sheet),
      showDragHandle: true,
      dragHandleColor: scheme.outlineVariant,
    ),

    // Komunikat pływa nad paskiem akcji zamiast go zasłaniać.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.all(MotoSpace.md),
      shape: const RoundedRectangleBorder(borderRadius: MotoRadius.md),
      actionTextColor: scheme.inversePrimary,
    ),

    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: scheme.outlineVariant),
      padding: const EdgeInsets.symmetric(
        horizontal: MotoSpace.sm,
        vertical: MotoSpace.xs,
      ),
    ),

    listTileTheme: ListTileThemeData(
      shape: const RoundedRectangleBorder(borderRadius: MotoRadius.md),
      iconColor: scheme.onSurfaceVariant,
    ),

    dialogTheme: const DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: MotoRadius.lg),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      border: const OutlineInputBorder(
        borderRadius: MotoRadius.md,
        borderSide: BorderSide.none,
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: MotoRadius.md,
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: MotoRadius.md,
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),

    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      space: 1,
      thickness: 1,
    ),

    // Przejścia między ekranami: jedno zachowanie na obu platformach,
    // żeby ekran ustawień nie wjeżdżał raz z boku, raz z dołu.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}

/// Motyw trybu jazdy.
///
/// Osobny, bo ekran jazdy czyta się **jednym zerknięciem**, w kasku,
/// przy prędkości: liczby są większe, kontrast wyższy, a jasność bierze
/// się z pory doby, nie z ustawienia systemu (patrz `SolarClock`).
ThemeData motoDrivingTheme(MotoPalette palette, Brightness brightness) {
  final theme = motoTheme(palette, brightness);
  final text = theme.textTheme;
  return theme.copyWith(
    textTheme: text.copyWith(
      // Dystans do manewru i liczby w pasku dolnym. Reszta skali zostaje
      // bez zmian — powiększanie wszystkiego kończy się przycinaniem.
      displaySmall: text.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
        height: 1,
      ),
      headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
  );
}
