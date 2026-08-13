import 'package:flutter/material.dart';

import 'tokens.dart';

/// Szkielet ekranu ustawień.
///
/// Cztery ekrany (instancja, regiony, routing offline, AI) powstawały
/// w czterech fazach i każdy miał inny tytuł, inny margines i inny sposób
/// przewijania. Tutaj jest jeden: duży tytuł zwijający się przy przewijaniu,
/// sekcje w jednakowych odstępach, treść ograniczona do szerokości czytelnej
/// także na tablecie.
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.bottom,
  });

  final String title;

  /// Zdanie pod tytułem: po co tu w ogóle wchodzić.
  final String? subtitle;

  final List<Widget> children;

  /// Pasek przyklejony do dołu (np. „Połącz”), gdy ekran ma jedną akcję
  /// kończącą — przewijanie do niej byłoby karą za długi opis.
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: Text(title),
            backgroundColor: scheme.surface,
          ),
          if (subtitle != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    MotoSpace.lg, 0, MotoSpace.lg, MotoSpace.lg),
                child: Text(
                  subtitle!,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          // Sekcje budujemy w całości, a nie leniwie: ekran ustawień ma ich
          // kilka, a leniwa lista znaczy „tego, co pod ekranem, nie ma
          // w drzewie” — czyli także dla czytnika ekranu i dla wyszukiwania.
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
                MotoSpace.lg, 0, MotoSpace.lg, MotoSpace.xl),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final child in children) ...[
                    child,
                    if (child != children.last)
                      const SizedBox(height: MotoSpace.md),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(MotoSpace.lg),
                child: bottom,
              ),
            ),
    );
  }
}
