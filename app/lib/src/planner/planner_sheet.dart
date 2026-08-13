import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart' as core;

import '../ui/ui.dart';
import 'planner_model.dart';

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
  });

  final PlannerModel model;
  final ScrollController scroll;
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

  @override
  Widget build(BuildContext context) {
    final route = model.route;
    final scheme = Theme.of(context).colorScheme;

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
              hazardCount: hazardCount,
              onTap: onOpenWaypoints,
            ),
            if (route?.source case final source?) ZrodloTrasy(source: source),
            // Stan pusty **przed** akcjami: przy pierwszym uruchomieniu
            // w złożonym arkuszu ma być widać, od czego zacząć, a nie
            // wyszarzony przycisk mówiący „nie wolno”.
            if (model.waypoints.isEmpty) ...[
              const SizedBox(height: MotoSpace.md),
              EmptyState(
                icon: Icons.touch_app_outlined,
                title: 'Dotknij mapy, by dodać punkty',
                message: 'Albo zacznij od wyszukania celu, od swojej pozycji '
                    'lub od pętli spod domu.',
                actions: [
                  if (onSearch != null)
                    OutlinedButton.icon(
                      onPressed: onSearch,
                      icon: const Icon(Icons.search, size: 18),
                      label: const Text('Szukaj'),
                    ),
                  if (onLocate != null)
                    OutlinedButton.icon(
                      onPressed: onLocate,
                      icon: const Icon(Icons.my_location, size: 18),
                      label: const Text('Tu jestem'),
                    ),
                  if (onLoop != null)
                    OutlinedButton.icon(
                      onPressed: onLoop,
                      icon: const Icon(Icons.loop, size: 18),
                      label: const Text('Pętla spod domu'),
                    ),
                ],
              ),
            ],
            const SizedBox(height: MotoSpace.md),

            // Akcja główna dostaje całą szerokość — w rękawicy trafia się
            // w nią bez celowania.
            FilledButton.icon(
              onPressed: model.canRoute && !model.busy ? onCalculate : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, MotoTouch.target),
              ),
              icon: Icon(route == null ? Icons.route : Icons.refresh),
              label: Text(
                route == null ? 'Wyznacz trasę' : 'Przelicz',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: MotoSpace.sm),
            Row(
              children: [
                // Podpisy zamiast gołych ikon: tooltip na ekranie dotykowym
                // nie istnieje, więc ikona bez słowa to zagadka.
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: onNavigate,
                    icon: const Icon(Icons.navigation),
                    label: const Text('Jedź'),
                  ),
                ),
                const SizedBox(width: MotoSpace.sm),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: onShare,
                    icon: const Icon(Icons.ios_share),
                    label: const Text('Udostępnij'),
                  ),
                ),
              ],
            ),

            // Komunikaty pod akcją, a nie nad nią: najpierw to, co się robi,
            // potem to, o czym trzeba wiedzieć.
            if (model.error != null) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(
                tone: StatusTone.error,
                message: model.error!,
                hint: _wskazowka(model.errorKind),
              ),
            ],
            if (coverageWarning != null) ...[
              const SizedBox(height: MotoSpace.md),
              StatusBanner(
                tone: StatusTone.warning,
                icon: Icons.wifi_off,
                message: coverageWarning!,
                actionLabel: onOpenRegions == null ? null : 'Regiony',
                onAction: onOpenRegions,
                onDismiss: onDismissCoverage,
              ),
            ],
            if (model.profile.warning case final warning?) ...[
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

            if (model.waypoints.isNotEmpty) ...[
              const SizedBox(height: MotoSpace.md),
              _PunktyWSkrocie(model: model, onTap: onOpenWaypoints),
            ],

            if (model.loopVariants.length > 1 && onSelectVariant != null) ...[
              const SizedBox(height: MotoSpace.lg),
              WariantyPetli(
                variants: model.loopVariants,
                selected: model.loopVariant,
                onSelect: onSelectVariant!,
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
  static String? _wskazowka(core.RoutingErrorKind? kind) => switch (kind) {
        core.RoutingErrorKind.pointOutOfBounds =>
          'Przesuń punkt w obszar, dla którego instancja ma dane.',
        core.RoutingErrorKind.pointNotFound =>
          'Dotknij bliżej drogi — w tym miejscu nie ma nic przejezdnego.',
        core.RoutingErrorKind.network => 'Sprawdź, czy instancja jest osiągalna.',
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
  });

  final PlannerModel model;
  final int hazardCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final route = model.route;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: MotoRadius.md,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MotoSpace.sm),
        child: Row(
          children: [
            Icon(Icons.place_outlined, size: 20, color: scheme.onSurfaceVariant),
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
                // Do lewej, jak reszta wiersza: domyślnie AnimatedSwitcher
                // centruje dziecko i podpis przeskakiwał w bok w chwili
                // policzenia trasy.
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [...previous, if (current != null) current],
                ),
                child: route == null
                    ? Text(
                        'Trasa niepoliczona',
                        key: const ValueKey('brak'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      )
                    : PodsumowanieTrasy(
                        key: ValueKey(route),
                        route: route,
                        loop: model.isLoop,
                      ),
              ),
            ),
            if (hazardCount > 0) ...[
              Icon(Icons.warning_amber, size: 18, color: context.tokens.hazard),
              const SizedBox(width: 2),
              Text('$hazardCount',
                  style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(width: MotoSpace.sm),
            ],
            Icon(Icons.expand_more, size: 20, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// Dystans, czas i udział zakrętów.
class PodsumowanieTrasy extends StatelessWidget {
  const PodsumowanieTrasy({super.key, required this.route, this.loop = false});

  final core.Route route;
  final bool loop;

  @override
  Widget build(BuildContext context) {
    final km = (route.distanceM / 1000).toStringAsFixed(1);
    final h = route.durationS ~/ 3600;
    final min = (route.durationS % 3600) ~/ 60;
    // Trzy liczby z ikonami nie mieszczą się w karcie na wąskim telefonie
    // (a przy powiększonej czcionce systemowej tym bardziej). Wolę odrobinę
    // mniejszy tekst niż żółto-czarną tapetę i uciętą wartość.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          if (loop)
            const Padding(
              padding: EdgeInsets.only(right: MotoSpace.sm),
              child: Icon(Icons.loop, size: 18),
            ),
          StatInline(icon: Icons.straighten, value: '$km km'),
          const SizedBox(width: MotoSpace.md),
          StatInline(
            icon: Icons.schedule,
            value: h > 0 ? '$h h $min min' : '$min min',
          ),
          // Krętość pokazujemy odwróconą, bo „0.62” nic nie mówi,
          // a „38% zakrętów” już tak. Przy pętli w ogóle jej nie pokazujemy:
          // start pokrywa się z metą, więc iloraz „linia prosta / droga”
          // degeneruje się do zera i każda pętla wychodzi „100% zakrętów”.
          if (!loop) ...[
            const SizedBox(width: MotoSpace.md),
            StatInline(
              icon: Icons.turn_sharp_right,
              value: '${((1 - route.curvatureRatio) * 100).round()}%',
            ),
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
  const _PunktyWSkrocie({required this.model, required this.onTap});

  final PlannerModel model;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: model.waypoints.length,
        separatorBuilder: (_, __) => const Padding(
          padding: EdgeInsets.symmetric(horizontal: MotoSpace.xs),
          child: Icon(Icons.arrow_right_alt, size: 16),
        ),
        itemBuilder: (context, i) {
          final w = model.waypoints[i];
          return ActionChip(
            onPressed: onTap,
            visualDensity: VisualDensity.compact,
            avatar: CircleAvatar(
              backgroundColor: scheme.secondaryContainer,
              child: Text('${i + 1}',
                  style: Theme.of(context).textTheme.labelSmall),
            ),
            label: Text(
              w.name ?? '${w.position.lat.toStringAsFixed(3)}, '
                  '${w.position.lon.toStringAsFixed(3)}',
            ),
          );
        },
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
  });

  final List<core.LoopCandidate> variants;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Warianty pętli', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: MotoSpace.sm),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: variants.length,
            separatorBuilder: (_, __) => const SizedBox(width: MotoSpace.sm),
            itemBuilder: (context, i) => ChoiceChip(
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
              label: Text(_label(variants[i])),
              tooltip: _details(variants[i]),
            ),
          ),
        ),
      ],
    );
  }

  /// Na pigułce dystans i udział powtórzonych odcinków — to one różnicują
  /// pętle. Krętości tu **nie ma** i nie może być: liczy się ją jako
  /// „linia prosta / długość”, a przy pętli start pokrywa się z metą, więc
  /// każdy wariant wychodzi „100% zakrętów”.
  String _label(core.LoopCandidate c) {
    final km = (c.route.distanceM / 1000).round();
    final repeats = (c.score.repeatShare * 100).round();
    return repeats == 0 ? '$km km · bez powtórek' : '$km km · $repeats% powtórek';
  }

  String _details(core.LoopCandidate c) {
    final major = (c.score.majorRoadShare * 100).round();
    // Pętla przez miejscowości opisuje się nazwami wsi, pętla przez
    // korytarze — nazwami dróg. Jedno albo drugie, nigdy oba naraz.
    final names = [...c.placeNames, ...c.corridorNames].take(2).join(', ');
    return [
      'ocena ${(c.score.total * 100).round()}/100',
      'drogi główne $major%',
      if (names.isNotEmpty) 'przez $names',
      if (c.overRepeatLimit) 'powyżej progu powtórek',
    ].join(' · ');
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
                child: Text('Trasa ułożona ze zdania', style: text.titleSmall),
              ),
              if (onClose != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: 'Zamknij',
                  onPressed: onClose,
                ),
            ],
          ),
          if (description != null)
            Text(description!, style: text.bodyMedium),
          if (stops.isNotEmpty) ...[
            const SizedBox(height: MotoSpace.xs),
            Text(
              'Przez: ${stops.map((s) => s.label).join(' → ')}',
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
    final zdania = _zdania();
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

  List<String> _zdania() {
    final out = <String>[];

    // Notatka o okolicznościach idzie pierwsza: „instancja nieosiągalna”
    // tłumaczy, dlaczego w ogóle czytamy resztę.
    final note = source.note;
    if (note != null && note.isNotEmpty) out.add(note);

    if (source.offline) {
      if (source.usedCorridors) {
        out.add('Policzone na telefonie; zakręty z bazy korytarzy '
            '(przez: ${source.corridorNames.take(3).join(', ')}).');
      } else {
        // Brak korytarzy to nie drobiazg: bez nich silnik nie ma czym
        // premiować zakrętów i trasa wychodzi wyraźnie prostsza.
        out.add('Policzone na telefonie, bez bazy korytarzy — trasa jest '
            'prostsza niż ta z instancji.');
      }
      if (source.degradedFrom != null) {
        out.add('Offline nie zna nachyleń — użyto profilu „Maksimum zakrętów”.');
      }
    }
    return out;
  }
}
