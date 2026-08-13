import 'package:flutter/material.dart';

import '../tokens.dart';

/// Sekcja ekranu ustawień: nagłówek, opcjonalne zdanie wyjaśniające, treść.
///
/// Ekrany ustawień powstawały osobno i każdy miał własny sposób na to samo
/// (raz `Card`, raz `Padding` z `Divider`, raz nic). Tutaj jest jeden.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.description,
    required this.child,
    this.padding = const EdgeInsets.all(MotoSpace.lg),
  });

  final String? title;
  final String? description;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null)
              Text(title!, style: text.titleMedium),
            if (description != null) ...[
              const SizedBox(height: MotoSpace.xs),
              Text(
                description!,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            if (title != null || description != null)
              const SizedBox(height: MotoSpace.md),
            child,
          ],
        ),
      ),
    );
  }
}
