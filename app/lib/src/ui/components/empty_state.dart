import 'package:flutter/material.dart';

import '../tokens.dart';

/// Stan pusty: co tu będzie i co zrobić, żeby było.
///
/// Zastępuje wyszarzony przycisk z instrukcją w podpisie („Dotknij mapy,
/// by dodać punkty”) — wyłączony przycisk mówi „nie wolno”, a chodziło
/// o „zacznij tutaj”.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String? message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, color: scheme.primary),
            const SizedBox(width: MotoSpace.md),
            Expanded(child: Text(title, style: text.titleMedium)),
          ],
        ),
        if (message != null) ...[
          const SizedBox(height: MotoSpace.xs),
          Text(
            message!,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: MotoSpace.md),
          LayoutBuilder(
            builder: (context, constraints) {
              // Trzy równe kolumny ściskają etykiety na wąskim telefonie
              // („Szuk aj", „Pętla spod do mu"). Wrap daje każdemu przyciskowi
              // tyle miejsca, ile potrzebuje, bez łamania w środku słowa.
              if (constraints.maxWidth < 420) {
                return Wrap(
                  spacing: MotoSpace.sm,
                  runSpacing: MotoSpace.sm,
                  children: actions,
                );
              }
              return Row(
                children: [
                  for (final action in actions) ...[
                    Expanded(child: action),
                    if (action != actions.last)
                      const SizedBox(width: MotoSpace.sm),
                  ],
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
