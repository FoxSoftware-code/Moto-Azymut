import 'package:flutter/material.dart';
import 'package:moto_router/l10n/app_localizations.dart';

import '../tokens.dart';

/// Waga komunikatu. Kolor bierze się stąd, a nie z miejsca wywołania —
/// dzięki temu „brak grafu offline” wygląda tak samo w planerze i w
/// ustawieniach, choć pisze o tym inny ekran.
enum StatusTone { info, success, warning, error }

/// Komunikat, który **zostaje na ekranie**.
///
/// Powstał z trzech osobnych kawałków: `_ErrorRow` w planerze, `_OfflineNote`
/// w regionach i `_Stan` w routingu offline. Wszystkie mówiły to samo w trzech
/// stylach. Trwałość jest tu sednem: „Punkt 2 leży poza pobranym regionem”
/// znikające po trzech sekundach jako SnackBar to komunikat, którego nie da
/// się powiązać z punktem.
class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.tone,
    required this.message,
    this.icon,
    this.hint,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
  });

  final StatusTone tone;
  final String message;
  final IconData? icon;

  /// Druga linia: co z tym zrobić. Sam komunikat mówi, że coś jest nie tak;
  /// wskazówka mówi, w co dotknąć.
  final String? hint;

  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;

  ({Color background, Color foreground, IconData icon}) _skin(
      BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (tone) {
      StatusTone.error => (
          background: scheme.errorContainer,
          foreground: scheme.onErrorContainer,
          icon: Icons.error_outline,
        ),
      StatusTone.warning => (
          background: scheme.tertiaryContainer,
          foreground: scheme.onTertiaryContainer,
          icon: Icons.warning_amber,
        ),
      StatusTone.success => (
          background: scheme.primaryContainer,
          foreground: scheme.onPrimaryContainer,
          icon: Icons.check_circle_outline,
        ),
      StatusTone.info => (
          background: scheme.surfaceContainerHighest,
          foreground: scheme.onSurfaceVariant,
          icon: Icons.info_outline,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final skin = _skin(context);
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: skin.background,
        borderRadius: MotoRadius.md,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            MotoSpace.md, MotoSpace.sm, MotoSpace.sm, MotoSpace.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon ?? skin.icon, color: skin.foreground, size: 20),
            const SizedBox(width: MotoSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      message,
                      style: text.bodyMedium?.copyWith(color: skin.foreground),
                    ),
                  ),
                  if (hint != null)
                    Text(
                      hint!,
                      style: text.bodySmall?.copyWith(
                        color: skin.foreground.withValues(alpha: 0.8),
                      ),
                    ),
                ],
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(foregroundColor: skin.foreground),
                child: Text(actionLabel!),
              ),
            if (onDismiss != null)
              IconButton(
                onPressed: onDismiss,
                icon: const Icon(Icons.close, size: 18),
                color: skin.foreground,
                tooltip: AppLocalizations.of(context).actionClose,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ),
    );
  }
}
