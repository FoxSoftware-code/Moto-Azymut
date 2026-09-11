import 'package:flutter/material.dart';

import '../tokens.dart';

/// Okrągły przycisk leżący na mapie.
///
/// Jeden na całą aplikację — wcześniej były dwa, w planerze i w nawigacji,
/// i zdążyły się rozjechać (planer miał stan wybrania, nawigacja
/// przezroczystość). Cel dotykowy jest większy od domyślnego Materiala:
/// celuje w niego palec w rękawicy.
class MapButton extends StatelessWidget {
  const MapButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.onLongPress,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  /// Przycisk-przełącznik (mapa krętości, wyciszenie) musi pokazywać stan.
  /// Sama ikona tego nie niesie, a w słońcu i w rękawicy nikt nie będzie
  /// zgadywał po kolorze kresek na mapie.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: MotoMotion.fast,
      curve: MotoMotion.curve,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? scheme.primary : context.tokens.onMapSurface,
        boxShadow: [
          BoxShadow(
            blurRadius: 6,
            offset: const Offset(0, 2),
            color: context.tokens.markerShadow.withValues(alpha: 0.25),
          ),
        ],
      ),
      child: IconButton(
        onPressed: onPressed,
        onLongPress: onLongPress,
        icon: Icon(icon, color: selected ? scheme.onPrimary : null),
        tooltip: tooltip,
        iconSize: 26,
        padding: const EdgeInsets.all(MotoSpace.md),
        constraints: const BoxConstraints(
          minWidth: MotoTouch.target,
          minHeight: MotoTouch.target,
        ),
      ),
    );
  }
}
