import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/l10n/app_localizations.dart';

import '../text/phrases.dart';
import '../ui/ui.dart';
import 'planner_model.dart';
import 'route_profile_chart.dart';

/// Dolny arkusz planera: wszystko, co robi się z trasą.
///
/// Zastąpił cztery osobne nakładki układane w kolumnie nad mapą (pasek akcji,
/// warianty pętli, karta AI, ostrzeżenia). Tamten układ rósł z każdą funkcją
/// i przy pętli z opisem od AI zjadał ponad połowę ekranu — a mapa jest tu
/// najważniejsza.
///
/// Trzy stany: *peek* (akcja i jedna linia podsumowania), *mid* (pełne
/// podsumowanie i przyciski), *full* (punkty, warianty, opis). Treść jest
/// **jedna** i cała zbudowana — arkusz tylko odsłania jej więcej, więc
/// przeciąganie nie dokłada ani jednej klatki pracy.
class PlannerSheet extends StatelessWidget {
  const PlannerSheet({
    super.key,
    required this.model,
    required this.scroll,
    required this.attribution,
    required this.hazardCount,
    required this.onCalculate,
    required this.onOpenWaypoints,
    this.onNavigate,
    this.onShare,
    this.onSearch,
    this.onLocate,
    this.onLoop,
    this.onSelectVariant,
    this.coverageWarning,
    this.onOpenRegions,
    this.onDismissCoverage,
    this.aiVisible = false,
    this.onCloseAi,
    this.elevation,
    this.onOpenHazards,
    this.onSelectAlternative,
    this.fuelRangeKm = 0,
    this.routePois = const [],
    this.onClearBlocks,
    this.sidePanel = false,
  });

  final PlannerModel model;
  final ScrollController scroll;

  /// Treść stoi w panelu bocznym układu poziomego, a nie w arkuszu.
  /// Panel jest wąski, ale wolno mu rosnąć w dół (przewija się), więc
  /// liczby i pigułki **zawijają się**, zamiast kurczyć do jednej linii
  /// albo uciekać za krawędź w poziomej liście.
  final bool sidePanel;
  final String attribution;
  final int hazardCount;

  final VoidCallback onCalculate;
  final VoidCallback onOpenWaypoints;
  final VoidCallback? onNavigate;
  final VoidCallback? onShare;
  final VoidCallback? onSearch;
  final VoidCallback? onLocate;
  final VoidCallback? onLoop;
  final ValueChanged<int>? onSelectVariant;

  /// Trasa wychodzi poza pobrane regiony. Zostaje na ekranie zamiast lecieć
  /// SnackBarem: to jest decyzja do podjęcia **przed** wyjazdem, a nie
  /// zdarzenie sprzed trzech sekund.
  final String? coverageWarning;
  final VoidCallback? onOpenRegions;
  final VoidCallback? onDismissCoverage;

  final bool aiVisible;
  final VoidCallback? onCloseAi;

  /// Raster wysokości z pobranego regionu — do profilu w arkuszu.
  final core.ElevationSource? elevation;

  /// Lista ostrzeżeń na trasie. `null`, gdy brak trasy lub brak hitów.
  final VoidCallback? onOpenHazards;

  final ValueChanged<int>? onSelectAlternative;
  final double fuelRangeKm;
  final List<core.Poi> routePois;
  final VoidCallback? onClearBlocks;

  String? _darknessWarning(core.Route route, Phrases phrases) {
    if (route.points.isEmpty) return null;
    final now = DateTime.now();
    final end = route.points.last;
    if (!core.SolarClock.arrivesAfterDark(end, now, route.durationS)) {
      return null;
    }
    return phrases.messages.darkness(core.SolarClock.sunsetLocal(end, now));
  }

  String? _fuelWarning(core.Route route, AppLocalizations l) {
    if (fuelRangeKm <= 0) return null;
    final fuels = routePois.where((p) => p.category == 'paliwo').toList();
    if (fuels.isEmpty) return null;
    final along = core.poisAlongRoute(route.points, fuels);
    final last = core.lastFuelBefore(along, 0, fuelRangeKm * 1000);
    if (last != null) return null;
    if (route.distanceM <= fuelRangeKm * 1000) return null;
    return l.sheetNoFuelInRange(fuelRangeKm.round());
  }

  @override
  Widget build(BuildContext context) {
    final route = model.route;
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final phrases = Phrases.of(context);
    final darkness = route == null ? null : _darknessWarning(route, phrases);
    final fuel = route == null ? null : _fuelWarning(route, l);

    return SingleChildScrollView(
      controller: scroll,
      // Cała treść jest budowana zawsze (a nie leniwie, jak w ListView):
      // arkusz w stanie *peek* ma już wiedzieć, jak jest wysoki, a przycisk
      // „Jedź” ma istnieć, zanim ktoś przeciągnie arkusz w górę.
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            MotoSpace.lg, 0, MotoSpace.lg, MotoSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _Podsumowanie(
              model: model,
              wrap: sidePanel,
              hazardCount: hazardCount,
              onTap: onOpenWaypoints,
              onRecalculate:
                  model.canRoute && !model.busy ? onCalculate : null,
              onOpenHazards:
                  hazardCount > 0 ? onOpenHazards : null,
            ),
            if (route?.source case final source?) ZrodloTrasy(source: source),
            // Stan pusty **przed** akcjami: przy pierwszym uruchomieniu
            // w złożonym arkuszu ma być widać, od czego zacząć, a nie
            // wyszarzony przycisk mówiący „nie wolno”.
            if (model.waypoints.isEmpty) ...[
              const SizedBox(height: MotoSpace.md),
              EmptyState(
                icon: Icons.touch_app_outlined,
                title: l.sheetEmptyTitle,
                message: l.sheetEmptyMessage,
                actions: [
                  if (onSearch != null)
                    EmptyAction(
                      onPressed: onSearch!,
                      icon: Icons.search,
                      label: l.actionSearch,
                    ),
                  if (onLocate != null)
                    EmptyAction(
                      onPressed: onLocate!,
                      icon: Icons.my_location,
                      label: l.actionMyLocation,
                    ),
                  if (onLoop != null)
                    EmptyAction(
                      onPressed: onLoop!,
                      icon: Icons.loop,
                      label: l.actionLoop,
                    ),
                ],
              ),
            ],
            const SizedBox(height: MotoSpace.md),

            if (route == null)
              FilledButton.icon(
                onPressed: model.canRoute && !model.busy ? onCalculate : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, MotoTouch.target),
                ),
                icon: const Icon(Icons.route),
                label: Text(l.sheetCalculate),
              )
            else ...[
              FilledButton.icon(
                onPressed: onNavigate,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, MotoTouch.target),
                ),
                icon: const Icon(Icons.navigation),
                label: Text(l.sheetRide),
              ),
              const SizedBox(height: MotoSpace.sm),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: onShare,
                      icon: const Icon(Icons.ios_share),
                      label: Text(l.sheetShare),
                    ),
                  ),
                ],
              ),
            ],

            // Komunikaty pod akcją, a nie nad nią: najpierw to, co się robi,
            // potem to, o czym trzeba wiedzieć.
            if (model.error != null) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(
                tone: StatusTone.error,
                message: model.error!,
                hint: _wskazowka(model.errorKind, l),
              ),
            ],
            if (coverageWarning != null) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(
                tone: StatusTone.warning,
                icon: Icons.wifi_off,
                message: coverageWarning!,
                actionLabel: onOpenRegions == null ? null : l.sheetRegions,
                onAction: onOpenRegions,
                onDismiss: onDismissCoverage,
              ),
            ],
            if (phrases.messages.profileWarning(model.profile)
                case final warning?) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(
                tone: StatusTone.warning,
                message: warning,
              ),
            ],
            if (model.loopWarning case final warning?) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(tone: StatusTone.info, message: warning),
            ],
            if (darkness != null) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(
                tone: StatusTone.warning,
                icon: Icons.nightlight_round,
                message: darkness,
              ),
            ],
            if (fuel != null) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(
                tone: StatusTone.warning,
                icon: Icons.local_gas_station,
                message: fuel,
              ),
            ],
            if (model.blockedAreas.isNotEmpty) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(
                tone: StatusTone.info,
                icon: Icons.block,
                message: l.sheetBlockedAreas(model.blockedAreas.length),
                actionLabel: onClearBlocks == null ? null : l.sheetClear,
                onAction: onClearBlocks,
              ),
            ],

            if (model.waypoints.isNotEmpty) ...[
              const SizedBox(height: MotoSpace.md),
              _PunktyWSkrocie(
                  model: model, onTap: onOpenWaypoints, wrap: sidePanel),
            ],

            if (route != null) ...[
              const SizedBox(height: MotoSpace.lg),
              RouteProfileCharts(route: route, elevation: elevation),
            ],

            if (model.loopVariants.length > 1 && onSelectVariant != null) ...[
              const SizedBox(height: MotoSpace.lg),
              WariantyPetli(
                wrap: sidePanel,
                variants: model.loopVariants,
                selected: model.loopVariant,
                onSelect: onSelectVariant!,
              ),
            ],

            if (model.hasAlternatives && onSelectAlternative != null) ...[
              const SizedBox(height: MotoSpace.lg),
              _WariantyTrasy(
                routes: model.alternatives,
                selected: model.alternativeIndex,
                onSelect: onSelectAlternative!,
              ),
            ],

            if (aiVisible) ...[
              const SizedBox(height: MotoSpace.lg),
              OpisOdAi(
                description: model.route?.description,
                notes: model.aiNotes,
                stops: model.aiStops,
                onClose: onCloseAi,
              ),
            ],

            const SizedBox(height: MotoSpace.md),
            // ODbL wymaga widocznej atrybucji przy mapie.
            Text(
              attribution,
              textAlign: TextAlign.right,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: scheme.outline),
            ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }

  /// Co zrobić z błędem. Sam komunikat mówi, że się nie udało; wskazówka
  /// mówi, w co dotknąć.
  static String? _wskazowka(
          core.RoutingErrorKind? kind, AppLocalizations l) =>
      switch (kind) {
        core.RoutingErrorKind.pointOutOfBounds => l.hintPointOutOfBounds,
        core.RoutingErrorKind.pointNotFound => l.hintPointNotFound,
        core.RoutingErrorKind.network => l.hintNetwork,
        _ => null,
      };
}

/// Pierwsza linia arkusza: ile punktów, jaka trasa, ile ostrzeżeń.
/// Widoczna w każdym stanie — to jest ta informacja, dla której w ogóle
/// zerka się na dół ekranu.
class _Podsumowanie extends StatelessWidget {
  const _Podsumowanie({
    required this.model,
    required this.hazardCount,
    required this.onTap,
    this.onRecalculate,
    this.onOpenHazards,
    this.wrap = false,
  });

  final PlannerModel model;
  final int hazardCount;
  final bool wrap;
  final VoidCallback onTap;
  final VoidCallback? onRecalculate;
  final VoidCallback? onOpenHazards;

  @override
  Widget build(BuildContext context) {
    final route = model.route;
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    // W panelu bocznym liczby idą do osobnej linii pod rzędem akcji: obok
    // licznika punktów, odświeżenia i ostrzeżeń zostawało im ~100 dp
    // i nawet pojedyncze „2 h 39 min” się nie mieściło.
    final osobno = wrap && route != null;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: MotoSpace.sm),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onTap,
              borderRadius: MotoRadius.md,
              child: Row(
                children: [
                  Icon(Icons.place_outlined,
                      size: 20, color: scheme.onSurfaceVariant),
                  const SizedBox(width: MotoSpace.xs),
                  Text(
                    '${model.waypoints.length}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(width: MotoSpace.md),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: MotoMotion.normal,
                      switchInCurve: MotoMotion.curve,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, if (current != null) current],
                      ),
                      child: switch ((route, osobno)) {
                        (_, true) => const SizedBox.shrink(),
                        (null, _) => Text(
                            l.sheetNoRoute,
                            key: const ValueKey('brak'),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        (final route?, _) => PodsumowanieTrasy(
                            key: ValueKey(route),
                            route: route,
                            loop: model.isLoop,
                          ),
                      },
                    ),
                  ),
                  Icon(Icons.expand_more,
                      size: 20, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          if (onRecalculate != null)
            IconButton(
              onPressed: onRecalculate,
              tooltip: l.sheetRecalculate,
              icon: const Icon(Icons.refresh),
            ),
          if (hazardCount > 0 && onOpenHazards != null)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onOpenHazards,
                borderRadius: MotoRadius.md,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: MotoSpace.sm, vertical: MotoSpace.xs),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.warning_amber,
                          size: 18, color: context.tokens.hazard),
                      const SizedBox(width: 2),
                      Text('$hazardCount',
                          style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (!osobno) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        InkWell(
          onTap: onTap,
          borderRadius: MotoRadius.md,
          child: PodsumowanieTrasy(
            key: ValueKey(route),
            route: route,
            loop: model.isLoop,
            wrap: true,
          ),
        ),
      ],
    );
  }
}

/// Dystans, czas i udział zakrętów.
class PodsumowanieTrasy extends StatelessWidget {
  const PodsumowanieTrasy({
    super.key,
    required this.route,
    this.loop = false,
    this.wrap = false,
  });

  final core.Route route;
  final bool loop;

  /// W panelu bocznym liczby zawijają się w drugą linię zamiast zmniejszać.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final km = (route.distanceM / 1000).toStringAsFixed(1);
    final h = route.durationS ~/ 3600;
    final min = (route.durationS % 3600) ~/ 60;
    // Trzy liczby z ikonami nie mieszczą się w karcie na wąskim telefonie
    // (a przy powiększonej czcionce systemowej tym bardziej). Wolę odrobinę
    // mniejszy tekst niż żółto-czarną tapetę i uciętą wartość.
    final stats = <Widget>[
      Tooltip(
        message: l.statDistance,
        child: StatInline(icon: Icons.straighten, value: '$km km'),
      ),
      Tooltip(
        message: l.statDuration,
        child: StatInline(
          icon: Icons.schedule,
          value: h > 0 ? '$h h $min min' : '$min min',
        ),
      ),
      // Krętość pokazujemy odwróconą, bo „0.62” nic nie mówi,
      // a „38% zakrętów” już tak. Przy pętli w ogóle jej nie pokazujemy:
      // start pokrywa się z metą, więc iloraz „linia prosta / droga”
      // degeneruje się do zera i każda pętla wychodzi „100% zakrętów”.
      if (!loop)
        Tooltip(
          message: l.statCurves,
          child: StatInline(
            icon: Icons.turn_sharp_right,
            value: '${((1 - route.curvatureRatio) * 100).round()}%',
          ),
        ),
      // Przewyższenia bywają nieznane: instancja bez danych
      // wysokościowych ich nie liczy, a trasa z telefonu potrzebuje
      // pobranego rastra. `null` znika z paska — zero udawałoby
      // płaską trasę.
      if (route.ascendM != null)
        Tooltip(
          message: l.statAscent,
          child: StatInline(
            icon: Icons.trending_up,
            value: '${route.ascendM!.round()} m',
          ),
        ),
    ];
    const loopIcon = Icon(Icons.loop, size: 18);

    if (wrap) {
      return Wrap(
        spacing: MotoSpace.md,
        runSpacing: MotoSpace.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [if (loop) loopIcon, ...stats],
      );
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          if (loop) ...[loopIcon, const SizedBox(width: MotoSpace.sm)],
          for (final (i, stat) in stats.indexed) ...[
            if (i > 0) const SizedBox(width: MotoSpace.md),
            stat,
          ],
        ],
      ),
    );
  }
}

/// Punkty trasy w jednej linii, do przejrzenia bez otwierania listy.
///
/// Kolejność przejazdu jest tu widoczna od razu; dotknięcie otwiera arkusz,
/// w którym da się ją zmienić i skasować punkt.
class _PunktyWSkrocie extends StatelessWidget {
  const _PunktyWSkrocie({
    required this.model,
    required this.onTap,
    this.wrap = false,
  });

  final PlannerModel model;
  final VoidCallback onTap;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget chip(int i) => ActionChip(
          onPressed: onTap,
          visualDensity: VisualDensity.compact,
          avatar: CircleAvatar(
            backgroundColor: scheme.secondaryContainer,
            child:
                Text('${i + 1}', style: Theme.of(context).textTheme.labelSmall),
          ),
          label: Text(Phrases.of(context)
              .messages
              .waypointLabel(model.waypoints[i], i + 1)),
        );
    // W panelu bocznym wszystkie punkty naraz: przewijana w bok lista
    // w wąskim panelu pokazywała półtora punktu z ośmiu.
    if (wrap) {
      return Wrap(
        spacing: MotoSpace.xs,
        runSpacing: MotoSpace.xs,
        children: [for (var i = 0; i < model.waypoints.length; i++) chip(i)],
      );
    }
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: model.waypoints.length,
        separatorBuilder: (_, __) => const Padding(
          padding: EdgeInsets.symmetric(horizontal: MotoSpace.xs),
          child: Icon(Icons.arrow_right_alt, size: 16),
        ),
        itemBuilder: (context, i) => chip(i),
      ),
    );
  }
}

/// Warianty pętli do porównania.
///
/// Generator zwraca kilka różnych tras — pokazanie tylko najlepszej
/// marnowałoby kilkanaście zapytań do silnika i odbierało wybór temu, kto
/// zna okolicę lepiej niż scoring.
class WariantyPetli extends StatelessWidget {
  const WariantyPetli({
    super.key,
    required this.variants,
    required this.selected,
    required this.onSelect,
    this.wrap = false,
  });

  final List<core.LoopCandidate> variants;
  final int selected;
  final ValueChanged<int> onSelect;

  /// W panelu bocznym warianty jeden pod drugim, każdy w całości.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.sheetLoopVariants,
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: MotoSpace.sm),
        if (wrap)
          Wrap(
            spacing: MotoSpace.sm,
            runSpacing: MotoSpace.xs,
            children: [
              for (var i = 0; i < variants.length; i++) _chip(context, i, l),
            ],
          )
        else
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: variants.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(width: MotoSpace.sm),
              itemBuilder: (context, i) => _chip(context, i, l),
            ),
          ),
      ],
    );
  }

  Widget _chip(BuildContext context, int i, AppLocalizations l) => ChoiceChip(
        selected: i == selected,
        onSelected: (_) => onSelect(i),
        // Wariant ponad progiem powtórek nosi ostrzeżenie zamiast
        // strzałki: jest na liście tylko dlatego, że nie było nic
        // lepszego, i nie ma udawać zwykłej propozycji.
        avatar: variants[i].overRepeatLimit
            ? Icon(Icons.warning_amber,
                size: 18, color: Theme.of(context).colorScheme.error)
            : (i == selected
                ? null
                : const Icon(Icons.turn_sharp_right, size: 18)),
        label: Text(_label(variants[i], l)),
        tooltip: _details(variants[i], l),
      );

  /// Na pigułce dystans i udział powtórzonych odcinków — to one różnicują
  /// pętle. Krętości tu **nie ma** i nie może być: liczy się ją jako
  /// „linia prosta / długość”, a przy pętli start pokrywa się z metą, więc
  /// każdy wariant wychodzi „100% zakrętów”.
  String _label(core.LoopCandidate c, AppLocalizations l) {
    final km = (c.route.distanceM / 1000).round();
    final repeats = (c.score.repeatShare * 100).round();
    return repeats == 0 ? '$km km' : l.loopVariantRepeats(km, repeats);
  }

  String _details(core.LoopCandidate c, AppLocalizations l) {
    final major = (c.score.majorRoadShare * 100).round();
    // Pętla przez miejscowości opisuje się nazwami wsi, pętla przez
    // korytarze — nazwami dróg. Jedno albo drugie, nigdy oba naraz.
    final names = [...c.placeNames, ...c.corridorNames].take(2).join(', ');
    return [
      l.loopVariantScore((c.score.total * 100).round()),
      l.loopVariantMajorRoads(major),
      if (names.isNotEmpty) l.loopVariantVia(names),
      if (c.overRepeatLimit) l.loopVariantManyRepeats,
    ].join(' · ');
  }
}

class _WariantyTrasy extends StatelessWidget {
  const _WariantyTrasy({
    required this.routes,
    required this.selected,
    required this.onSelect,
  });

  final List<core.Route> routes;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(AppLocalizations.of(context).sheetRouteVariants,
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: MotoSpace.sm),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: routes.length,
            separatorBuilder: (_, __) => const SizedBox(width: MotoSpace.sm),
            itemBuilder: (context, i) {
              final r = routes[i];
              final km = (r.distanceM / 1000).toStringAsFixed(0);
              final min = (r.durationS / 60).round();
              return ChoiceChip(
                selected: i == selected,
                onSelected: (_) => onSelect(i),
                label: Text('${i + 1}. $km km · $min min'),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Opis i zastrzeżenia od warstwy AI.
///
/// Opis siedzi **pod** liczbami, nie zamiast nich: liczby pochodzą z silnika
/// i to one są wiążące. Zastrzeżenia są tu po to, żeby „prosiłeś o wodospady,
/// nie ma tu żadnego” nie zniknęło razem ze SnackBarem po trzech sekundach.
class OpisOdAi extends StatelessWidget {
  const OpisOdAi({
    super.key,
    required this.description,
    required this.notes,
    required this.stops,
    this.onClose,
  });

  final String? description;
  final List<String> notes;
  final List<core.Poi> stops;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(
          MotoSpace.md, MotoSpace.sm, MotoSpace.sm, MotoSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 18, color: scheme.primary),
              const SizedBox(width: MotoSpace.sm),
              Expanded(
                child: Text(l.aiRouteTitle, style: text.titleSmall),
              ),
              if (onClose != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: l.actionClose,
                  onPressed: onClose,
                ),
            ],
          ),
          if (description != null)
            Text(description!, style: text.bodyMedium),
          if (stops.isNotEmpty) ...[
            const SizedBox(height: MotoSpace.xs),
            Text(
              l.aiRouteVia(stops.map((s) => s.label).join(' → ')),
              style: text.bodySmall,
            ),
          ],
          for (final note in notes)
            InfoRow(icon: Icons.info_outline, text: note),
        ],
      ),
    );
  }
}

/// Jednoliniowy pasek: czym policzono tę trasę i co z tego wynika.
///
/// Zostaje na ekranie, a nie znika jak SnackBar — to nie jest zdarzenie,
/// tylko właściwość leżącej przed użytkownikiem trasy. Trasa z telefonu
/// jest INNA niż ta z instancji, a nie gorszą wersją tej samej.
///
/// Trasa z instancji nie pokazuje niczego: to jest stan domyślny i pasek
/// przy każdej trasie byłby szumem.
class ZrodloTrasy extends StatelessWidget {
  const ZrodloTrasy({super.key, required this.source});

  final core.RouteSource source;

  @override
  Widget build(BuildContext context) {
    final zdania = _zdania(
        AppLocalizations.of(context), Phrases.of(context).messages);
    if (zdania.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: MotoSpace.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            source.offline
                ? Icons.signal_cellular_off_outlined
                : Icons.cloud_outlined,
            size: 15,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(width: MotoSpace.sm),
          Expanded(
            child: Text(
              zdania.join(' '),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        ],
      ),
    );
  }

  List<String> _zdania(AppLocalizations l, MessagePhrases messages) {
    final out = <String>[];

    // Notatka o okolicznościach idzie pierwsza: „instancja nieosiągalna”
    // tłumaczy, dlaczego w ogóle czytamy resztę.
    final note = source.note;
    if (note != null) out.add(messages.routeNote(note));

    if (source.offline) {
      if (source.usedCorridors) {
        out.add(l.sourcePhoneWithCorridors(
            source.corridorNames.take(3).join(', ')));
      } else {
        // Brak korytarzy to nie drobiazg: bez nich silnik nie ma czym
        // premiować zakrętów i trasa wychodzi wyraźnie prostsza.
        out.add(l.sourcePhoneWithoutCorridors);
      }
      if (source.degradedFrom != null) {
        out.add(l.sourceDegradedProfile(messages.profileLabel('curvy')));
      }
    }
    return out;
  }
}
