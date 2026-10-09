import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_router/l10n/app_localizations.dart';

import '../text/phrases.dart';
import '../ui/ui.dart';

/// Ustawienia routingu bez zasięgu.
///
/// Ekran ma jedno zadanie poza przełącznikiem: **powiedzieć wprost, czym
/// trasa z telefonu różni się od tej z instancji**. Silnik na telefonie nie
/// zna krętości dróg — to jest różnica dotykająca rdzenia tego, po co ta
/// aplikacja istnieje, i odkrycie jej po fakcie byłoby gorsze niż kilka
/// zdań tutaj. Ten sam ton, co ekran warstwy AI, który wymienia dosłownie,
/// co wychodzi z telefonu.
class OfflineRoutingPage extends StatefulWidget {
  const OfflineRoutingPage({
    super.key,
    required this.mode,
    required this.onModeChanged,
    required this.hasEngine,
    required this.regionsWithGraph,
    required this.hasCorridors,
    required this.hasElevation,
  });

  final RoutingMode mode;
  final ValueChanged<RoutingMode> onModeChanged;

  /// Czy biblioteka silnika w ogóle wstała na tym urządzeniu.
  final bool hasEngine;

  /// Nazwy regionów, które mają pobrany plik routingu.
  final List<String> regionsWithGraph;

  /// Czy baza krętych korytarzy jest na telefonie. Bez niej trasy offline
  /// są wyraźnie prostsze — to nie jest drobiazg, tylko główny nośnik
  /// krętości bez zasięgu.
  final bool hasCorridors;

  /// Czy raster wysokości jest na telefonie. Bez niego trasa offline nie
  /// podaje przewyższeń w ogóle — z nim podaje przybliżone.
  final bool hasElevation;

  @override
  State<OfflineRoutingPage> createState() => _OfflineRoutingPageState();
}

class _OfflineRoutingPageState extends State<OfflineRoutingPage> {
  bool get _ready => widget.hasEngine && widget.regionsWithGraph.isNotEmpty;

  ({StatusTone tone, String message}) _stan(AppLocalizations l) {
    // Dwie różne przyczyny „nie policzy”, dwa różne zdania: brak silnika to
    // sprawa wersji aplikacji, brak grafu to jedno pobranie.
    return switch ((widget.hasEngine, widget.regionsWithGraph.isEmpty)) {
      (false, _) => (
          tone: StatusTone.error,
          message: l.offlineNoEngine,
        ),
      (true, true) => (
          tone: StatusTone.info,
          message: l.offlineNoGraph,
        ),
      (true, false) => (
          tone: StatusTone.success,
          message: l.offlineReady(widget.regionsWithGraph.join(', ')),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final profile = Phrases.of(context).messages.profileLabel;
    final stan = _stan(l);
    return SettingsScaffold(
      title: l.menuOfflineRouting,
      children: [
        StatusBanner(tone: stan.tone, message: stan.message),
        SectionCard(
          title: l.offlineModeTitle,
          child: RadioGroup<RoutingMode>(
            groupValue: widget.mode,
            onChanged: (v) => v == null ? null : widget.onModeChanged(v),
            child: Column(
              children: [
                _Tryb(
                  value: RoutingMode.auto,
                  selected: widget.mode,
                  title: l.offlineModeAuto,
                  subtitle: l.offlineModeAutoHint,
                ),
                _Tryb(
                  value: RoutingMode.preferOffline,
                  selected: widget.mode,
                  title: l.offlineModePrefer,
                  subtitle: l.offlineModePreferHint,
                  disabled: !_ready,
                ),
                _Tryb(
                  value: RoutingMode.onlineOnly,
                  selected: widget.mode,
                  title: l.offlineModeOnline,
                  subtitle: l.offlineModeOnlineHint,
                ),
              ],
            ),
          ),
        ),
        SectionCard(
          title: l.offlineDiffTitle,
          // Rozwijana ta sekcja nie jest i nie będzie: to jest **powód
          // istnienia tego ekranu**. Schowanie jej za dotknięciem znaczyłoby,
          // że różnice odkrywa się dopiero na trasie.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InfoRow(
                icon: Icons.turn_sharp_right,
                text: l.offlineDiffCurves,
              ),
              InfoRow(
                icon: widget.hasCorridors
                    ? Icons.check_circle_outline
                    : Icons.warning_amber,
                highlight: !widget.hasCorridors,
                text: widget.hasCorridors
                    ? l.offlineCorridorsPresent
                    : l.offlineCorridorsMissing,
              ),
              InfoRow(
                icon: Icons.terrain,
                text: l.offlineDiffHills(
                    profile('curvy_hills'), profile('curvy')),
              ),
              InfoRow(
                icon: Icons.alt_route,
                text: l.offlineDiffBackroads(profile('backroads')),
              ),
              InfoRow(
                icon: Icons.trending_up,
                text: widget.hasElevation
                    ? l.offlineElevationPresent
                    : l.offlineElevationMissing,
              ),
              InfoRow(
                icon: Icons.loop,
                text: l.offlineDiffLoops,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tryb jako karta wyboru, a nie surowe radio.
///
/// Wybór jest tu decyzją o jakości tras na całą wyprawę, więc zajmuje tyle
/// miejsca, ile trzeba, żeby dało się go podjąć raz i świadomie.
class _Tryb extends StatelessWidget {
  const _Tryb({
    required this.value,
    required this.selected,
    required this.title,
    required this.subtitle,
    this.disabled = false,
  });

  final RoutingMode value;
  final RoutingMode selected;
  final String title;
  final String subtitle;

  /// Tryb, którego ten telefon i tak nie wykona (brak silnika albo grafu).
  /// Zostaje widoczny, bo tłumaczy, po co pobierać dane.
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = value == selected;
    return Padding(
      padding: const EdgeInsets.only(bottom: MotoSpace.sm),
      child: AnimatedContainer(
        duration: MotoMotion.fast,
        curve: MotoMotion.curve,
        decoration: BoxDecoration(
          borderRadius: MotoRadius.md,
          color: active ? scheme.secondaryContainer : null,
          border: Border.all(
            color: active ? scheme.primary : scheme.outlineVariant,
            width: active ? 2 : 1,
          ),
        ),
        child: RadioListTile<RoutingMode>(
          value: value,
          enabled: !disabled,
          title: Text(title),
          subtitle: Text(subtitle),
          shape: const RoundedRectangleBorder(borderRadius: MotoRadius.md),
        ),
      ),
    );
  }
}
