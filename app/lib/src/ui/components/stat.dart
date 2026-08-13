import 'package:flutter/material.dart';

import '../tokens.dart';

/// Liczba z ikoną, w jednej linii. Podsumowanie trasy w planerze.
class StatInline extends StatelessWidget {
  const StatInline({super.key, required this.icon, required this.value});

  final IconData icon;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: MotoSpace.xs),
          Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ],
      );
}

/// Liczba nad podpisem. Pasek dolny ekranu jazdy — czyta się wartość,
/// podpis tylko za pierwszym razem.
///
/// Wartość zmienia się płynnie, bo w trakcie jazdy przeskakujące cyfry
/// przyciągają wzrok mocniej niż powinny.
class StatBlock extends StatelessWidget {
  const StatBlock({
    super.key,
    required this.value,
    required this.label,
    this.emphasis = false,
  });

  final String value;
  final String label;

  /// Wyróżniona statystyka (prędkość) dostaje większy stopień pisma.
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: MotoMotion.fast,
          child: Text(
            value,
            key: ValueKey(value),
            style: emphasis
                ? text.headlineMedium?.copyWith(fontWeight: FontWeight.bold)
                : text.headlineSmall,
          ),
        ),
        Text(
          label,
          style: text.labelSmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
