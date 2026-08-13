import 'package:flutter/material.dart';

import '../tokens.dart';

/// Pigułka ustawienia: nazwa tego, co jest ustawione **teraz**, a nie nazwa
/// kategorii. Widać stan bez otwierania panelu.
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = active ? scheme.primary : context.tokens.onMapSurface;
    final foreground = active ? scheme.onPrimary : scheme.onSurface;
    return AnimatedContainer(
      duration: MotoMotion.fast,
      curve: MotoMotion.curve,
      decoration: BoxDecoration(
        color: background,
        borderRadius: MotoRadius.pill,
        boxShadow: [
          BoxShadow(
            blurRadius: 6,
            offset: const Offset(0, 2),
            color: context.tokens.markerShadow.withValues(alpha: 0.22),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: MotoRadius.pill,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: foreground),
                const SizedBox(width: MotoSpace.sm),
                Text(label, style: TextStyle(color: foreground)),
                const SizedBox(width: MotoSpace.xs),
                Icon(Icons.arrow_drop_down, size: 20, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
