import 'package:flutter/material.dart';

import '../tokens.dart';

/// Wiersz „ikona + zdanie”. Fakt do przeczytania, nie pozycja do dotknięcia.
///
/// Wyróżnienie ([highlight]) jest dla tych faktów, które **dotyczą tego
/// telefonu teraz** — np. „nie masz bazy korytarzy”. Reszta jest opisem
/// świata i nie ma po co krzyczeć.
class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.icon,
    required this.text,
    this.highlight = false,
  });

  final IconData icon;
  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = highlight ? scheme.tertiary : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MotoSpace.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: MotoSpace.md),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: highlight ? scheme.onSurface : scheme.onSurfaceVariant,
                    fontWeight: highlight ? FontWeight.w600 : null,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
