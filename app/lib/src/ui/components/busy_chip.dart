import 'package:flutter/material.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';

/// „Liczę…” na mapie. Zwykła trasa wraca w sekundę, pętla to kilkanaście
/// zapytań — bez licznika ekran wygląda na zawieszony i ludzie zabijają
/// aplikację.
class BusyChip extends StatelessWidget {
  const BusyChip({super.key, this.progress});

  /// (policzone, wszystkie) wariantów pętli.
  final (int, int)? progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Chip(
      backgroundColor: Theme.of(context).colorScheme.surface,
      avatar: SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: p == null ? null : p.$1 / p.$2,
        ),
      ),
      label: Text(
        p == null
            ? AppLocalizations.of(context).busyRoute
            : AppLocalizations.of(context).busyLoop(p.$1, p.$2),
      ),
    );
  }
}
