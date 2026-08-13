import 'package:flutter/material.dart';

import '../map/map_style.dart';
import '../ui/ui.dart';

/// Wygląd aplikacji: paleta i jasność.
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
  });

  final MotoPalette palette;
  final ThemeMode themeMode;
  final ValueChanged<MotoPalette> onPalette;
  final ValueChanged<ThemeMode> onThemeMode;

  @override
  Widget build(BuildContext context) {
    return SettingsScaffold(
      title: 'Wygląd',
      subtitle: 'Kolory aplikacji i linii trasy. Zmiana działa od razu.',
      children: [
        SectionCard(
          title: 'Paleta',
          description: 'Dwie, bo na mapie wyglądają inaczej niż na opisie.',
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
          title: 'Jasność',
          description: 'Ekran jazdy i tak przełącza się sam wraz z zachodem '
              'słońca — to ustawienie dotyczy planowania.',
          child: SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('System')),
              ButtonSegment(value: ThemeMode.light, label: Text('Jasny')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Ciemny')),
            ],
            selected: {themeMode},
            onSelectionChanged: (s) => onThemeMode(s.first),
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

  @override
  Widget build(BuildContext context) {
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
                    Text(palette.label,
                        style: Theme.of(context).textTheme.titleSmall),
                    Text(
                      palette.description,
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
