import 'package:flutter/material.dart';

import '../tokens.dart';

/// Nagłówek arkusza. Jedna wysokość i jeden odstęp na wszystkie arkusze —
/// wcześniej każdy miał własne.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            MotoSpace.lg, MotoSpace.sm, MotoSpace.sm, MotoSpace.sm),
        child: Row(
          children: [
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.titleLarge),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}
