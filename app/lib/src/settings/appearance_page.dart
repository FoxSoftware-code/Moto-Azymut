import 'package:flutter/material.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';

import '../map/map_style.dart';
import '../ui/ui.dart';

/// Wygląd aplikacji: paleta, jasność, język i orientacja ekranu.
///
/// Paleta jest ustawieniem, a nie decyzją zapadłą w kodzie, bo rozstrzyga
/// się ją patrząc na mapę: te same kolory na próbce i na kaflach
/// `moto-basic` w słońcu to dwie różne rzeczy. Podgląd obok nazwy pokazuje
/// dokładnie to, co widać potem na trasie — linię trasy na tle mapy.
class AppearancePage extends StatelessWidget {
  const AppearancePage({
    super.key,
    required this.palette,
    required this.themeMode,
    required this.onPalette,
    required this.onThemeMode,
    this.languageCode,
    this.onLanguage,
    this.orientation = ScreenOrientation.auto,
    this.onOrientation,
  });

  final MotoPalette palette;
  final ThemeMode themeMode;
  final ValueChanged<MotoPalette> onPalette;
  final ValueChanged<ThemeMode> onThemeMode;

  /// Wymuszony język (`pl`, `en`) albo `null` — za systemem.
  final String? languageCode;

  /// `null` chowa wybór języka (testy ekranu bez ustawień).
  final ValueChanged<String?>? onLanguage;

  final ScreenOrientation orientation;

  /// `null` chowa wybór orientacji.
  final ValueChanged<ScreenOrientation>? onOrientation;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final onLanguage = this.onLanguage;
    final onOrientation = this.onOrientation;
    return SettingsScaffold(
      title: l.appearanceTitle,
      subtitle: l.appearanceSubtitle,
      children: [
        SectionCard(
          title: l.appearancePalette,
          description: l.appearancePaletteDescription,
          child: Column(
            children: [
              for (final option in MotoPalette.values)
                _PaletteTile(
                  palette: option,
                  selected: option == palette,
                  onTap: () => onPalette(option),
                ),
            ],
          ),
        ),
        SectionCard(
          title: l.appearanceBrightness,
          description: l.appearanceBrightnessDescription,
          child: SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(
                  value: ThemeMode.system, label: Text(l.appearanceSystem)),
              ButtonSegment(
                  value: ThemeMode.light, label: Text(l.appearanceLight)),
              ButtonSegment(
                  value: ThemeMode.dark, label: Text(l.appearanceDark)),
            ],
            selected: {themeMode},
            onSelectionChanged: (s) => onThemeMode(s.first),
          ),
        ),
        if (onLanguage != null)
          SectionCard(
            title: l.appearanceLanguage,
            description: l.appearanceLanguageDescription,
            // Pusty napis zamiast `null`, bo SegmentedButton nie przyjmuje
            // `null` jako wartości segmentu.
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(value: '', label: Text(l.appearanceSystem)),
                // Nazwy języków w nich samych: kto nie rozumie bieżącego
                // języka, ma znaleźć swój.
                const ButtonSegment(value: 'pl', label: Text('Polski')),
                const ButtonSegment(value: 'en', label: Text('English')),
              ],
              selected: {languageCode ?? ''},
              onSelectionChanged: (s) =>
                  onLanguage(s.first.isEmpty ? null : s.first),
            ),
          ),
        if (onOrientation != null)
          SectionCard(
            title: l.appearanceOrientation,
            description: l.appearanceOrientationDescription,
            child: SegmentedButton<ScreenOrientation>(
              segments: [
                ButtonSegment(
                    value: ScreenOrientation.auto,
                    label: Text(l.appearanceOrientationAuto)),
                ButtonSegment(
                    value: ScreenOrientation.landscape,
                    label: Text(l.appearanceOrientationLandscape)),
                ButtonSegment(
                    value: ScreenOrientation.portrait,
                    label: Text(l.appearanceOrientationPortrait)),
              ],
              selected: {orientation},
              onSelectionChanged: (s) => onOrientation(s.first),
            ),
          ),
      ],
    );
  }
}

/// Wiersz palety z podglądem.
///
/// Podgląd rysuje to, co naprawdę różnicuje palety w użyciu: kolor akcentu
/// i kolor linii trasy na tle mapy. Nazwa („Ziemia”, „Azymut”) sama z
/// siebie nie mówi nic o tym, jak trasa będzie widoczna w słońcu.
class _PaletteTile extends StatelessWidget {
  const _PaletteTile({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final MotoPalette palette;
  final bool selected;
  final VoidCallback onTap;

  String _label(AppLocalizations l) => switch (palette) {
        MotoPalette.ziemia => l.paletteEarth,
        MotoPalette.azymut => l.paletteAzimuth,
      };

  String _description(AppLocalizations l) => switch (palette) {
        MotoPalette.ziemia => l.paletteEarthDescription,
        MotoPalette.azymut => l.paletteAzimuthDescription,
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final brightness = Theme.of(context).brightness;
    final scheme = palette.scheme(brightness);
    final tokens = palette.tokens(brightness);
    final outline = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: MotoSpace.sm),
      child: InkWell(
        onTap: onTap,
        borderRadius: MotoRadius.md,
        child: AnimatedContainer(
          duration: MotoMotion.fast,
          curve: MotoMotion.curve,
          padding: const EdgeInsets.all(MotoSpace.md),
          decoration: BoxDecoration(
            borderRadius: MotoRadius.md,
            color: selected ? outline.secondaryContainer : null,
            border: Border.all(
              color: selected ? outline.primary : outline.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              _Podglad(
                scheme: scheme,
                tokens: tokens,
                background: MapStyle.background(brightness),
              ),
              const SizedBox(width: MotoSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_label(l),
                        style: Theme.of(context).textTheme.titleSmall),
                    Text(
                      _description(l),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: outline.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              AnimatedOpacity(
                duration: MotoMotion.fast,
                opacity: selected ? 1 : 0,
                child: Icon(Icons.check_circle, color: outline.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Miniatura: prostokąt w kolorze akcentu, a przez niego linia trasy —
/// dokładnie ta para, którą widać potem na mapie.
class _Podglad extends StatelessWidget {
  const _Podglad({
    required this.scheme,
    required this.tokens,
    required this.background,
  });

  final ColorScheme scheme;
  final MotoTokens tokens;

  /// Tło z **prawdziwego** stylu mapy, nie z palety interfejsu: linia trasy
  /// ma być oceniana na tym, na czym naprawdę zostanie narysowana.
  final Color background;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 52,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                color: background,
                borderRadius: MotoRadius.sm,
                border: Border.all(color: scheme.primary, width: 3),
              ),
            ),
            Container(
              width: 52,
              height: 8,
              decoration: BoxDecoration(
                color: tokens.routeLine,
                borderRadius: MotoRadius.sm,
                border: Border.all(color: tokens.routeCasing, width: 2),
              ),
            ),
          ],
        ),
      );
}
