import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart' as core;

import '../map/map_style.dart';
import '../ui/ui.dart';
import 'planner_model.dart';

/// Górna nakładka planera: gdzie liczymy, czego szukamy, czym jedziemy.
///
/// Trzy pływające rzędy zamiast karty z ramką. Karta zabierała mapie pas
/// przez całą szerokość ekranu także tam, gdzie nic nie było napisane —
/// teraz tło ma tylko to, co naprawdę trzeba odczytać.
class PlannerTopBar extends StatelessWidget {
  const PlannerTopBar({
    super.key,
    required this.model,
    required this.instanceName,
    required this.onOpenProfile,
    required this.onOpenAvoid,
    this.onSearch,
    this.onOpenSettings,
    this.onOpenRegions,
    this.onOpenOfflineRouting,
    this.onOpenAppearance,
    this.onOpenLink,
    this.onOpenAi,
    this.onOpenGroup,
    this.groupCount,
    this.onPlanWithAi,
    this.onLoop,
    this.enforcementWarnings = true,
    this.onEnforcementWarnings,
  });

  final PlannerModel model;
  final String instanceName;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenAvoid;

  /// `null`, gdy instancja nie ma geokodera.
  final VoidCallback? onSearch;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenRegions;
  final VoidCallback? onOpenOfflineRouting;
  final VoidCallback? onOpenAppearance;
  final VoidCallback? onOpenLink;
  final VoidCallback? onOpenAi;

  /// Wejście do jazdy w grupie. `null`, gdy instancja tej zdolności nie ma —
  /// czego instancja nie umie, tego nie ma w menu.
  final VoidCallback? onOpenGroup;

  /// Ilu kolegów widać teraz. `null`, gdy nie jesteśmy w żadnej grupie —
  /// wtedy pigułki nie ma w ogóle.
  final int? groupCount;

  /// `null`, gdy warstwa AI jest wyłączona — wejścia po prostu nie ma,
  /// zamiast martwego przycisku.
  final VoidCallback? onPlanWithAi;
  final VoidCallback? onLoop;
  final bool enforcementWarnings;
  final ValueChanged<bool>? onEnforcementWarnings;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          MotoSpace.md, MotoSpace.sm, MotoSpace.md, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PasekSzukania(
            instanceName: instanceName,
            onTap: onSearch,
            menu: PlannerMenu(
              enforcementWarnings: enforcementWarnings,
              onEnforcementWarnings: onEnforcementWarnings,
              onOpenInstance: onOpenSettings,
              onOpenRegions: onOpenRegions,
              onOpenOfflineRouting: onOpenOfflineRouting,
              onOpenAppearance: onOpenAppearance,
              onOpenLink: onOpenLink,
              onOpenAi: onOpenAi,
              onOpenGroup: onOpenGroup,
            ),
          ),
          const SizedBox(height: MotoSpace.sm),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Pill(
                  icon: Icons.moving,
                  label: model.profile.label,
                  onTap: onOpenProfile,
                ),
                const SizedBox(width: MotoSpace.sm),
                Pill(
                  icon: Icons.block,
                  label: model.avoid.isEmpty
                      ? 'Unikaj'
                      : 'Unikaj (${model.avoid.count})',
                  active: model.avoid.isNotEmpty,
                  onTap: onOpenAvoid,
                ),
                if (onLoop != null) ...[
                  const SizedBox(width: MotoSpace.sm),
                  Pill(icon: Icons.loop, label: 'Pętla', onTap: onLoop!),
                ],
                if (onPlanWithAi != null) ...[
                  const SizedBox(width: MotoSpace.sm),
                  Pill(
                    icon: Icons.auto_awesome,
                    label: 'Zdaniem',
                    onTap: onPlanWithAi!,
                  ),
                ],
                // Grupa dostaje pigułkę dopiero wtedy, gdy jakaś stoi:
                // liczba uczestników jest stanem, o który pyta się w trakcie
                // jazdy, a nie ustawieniem do wyklikania.
                if (groupCount != null && onOpenGroup != null) ...[
                  const SizedBox(width: MotoSpace.sm),
                  Pill(
                    icon: Icons.groups,
                    label: groupCount == 0
                        ? 'Grupa'
                        : 'Grupa ($groupCount)',
                    active: true,
                    onTap: onOpenGroup!,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pasek wyszukiwania z nazwą instancji i zębatką.
///
/// Wygląda jak pole tekstowe, ale jest przyciskiem: klawiatura otwiera się
/// dopiero w arkuszu wyników, gdzie jest na nią miejsce. Nazwa instancji
/// jest drobnym podpisem pod polem, bo czyta się ją raz — ale musi być
/// widoczna, bo od niej zależy, skąd biorą się trasy.
class _PasekSzukania extends StatelessWidget {
  const _PasekSzukania({
    required this.instanceName,
    required this.onTap,
    required this.menu,
  });

  final String instanceName;
  final VoidCallback? onTap;
  final Widget menu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final available = onTap != null;
    return Container(
      decoration: BoxDecoration(
        color: context.tokens.onMapSurface,
        borderRadius: MotoRadius.pill,
        boxShadow: [
          BoxShadow(
            blurRadius: 10,
            offset: const Offset(0, 3),
            color: context.tokens.markerShadow.withValues(alpha: 0.22),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Material(
              color: Colors.transparent,
              borderRadius: MotoRadius.pill,
              child: InkWell(
                onTap: onTap,
                borderRadius: MotoRadius.pill,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                      MotoSpace.lg, MotoSpace.sm, MotoSpace.sm, MotoSpace.sm),
                  child: Row(
                    children: [
                      Icon(
                        available ? Icons.search : Icons.search_off,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: MotoSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              available
                                  ? 'Szukaj miejsca'
                                  : 'Ta instancja nie ma wyszukiwarki',
                              style: TextStyle(color: scheme.onSurface),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              instanceName,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: MotoSpace.xs),
            child: menu,
          ),
        ],
      ),
    );
  }
}

/// Menu pod zębatką.
///
/// Ostrzeżenia o kontroli prędkości są przełącznikiem, a nie ustawieniem
/// zakopanym gdzieś głębiej: w części krajów (Niemcy, §23 ust. 1c StVO)
/// kierowcy nie wolno z nich korzystać w czasie jazdy i musi je wyłączyć
/// przed przekroczeniem granicy, w rękawicy, jednym ruchem.
class PlannerMenu extends StatelessWidget {
  const PlannerMenu({
    super.key,
    required this.enforcementWarnings,
    required this.onEnforcementWarnings,
    required this.onOpenInstance,
    this.onOpenRegions,
    this.onOpenOfflineRouting,
    this.onOpenAppearance,
    this.onOpenLink,
    this.onOpenAi,
    this.onOpenGroup,
  });

  final bool enforcementWarnings;
  final ValueChanged<bool>? onEnforcementWarnings;
  final VoidCallback? onOpenInstance;
  final VoidCallback? onOpenRegions;
  final VoidCallback? onOpenOfflineRouting;
  final VoidCallback? onOpenAppearance;
  final VoidCallback? onOpenLink;
  final VoidCallback? onOpenAi;
  final VoidCallback? onOpenGroup;

  PopupMenuItem<void> _pozycja(IconData icon, String label, VoidCallback? tap) =>
      PopupMenuItem<void>(
        onTap: tap,
        child: Row(
          children: [
            Icon(icon),
            const SizedBox(width: MotoSpace.md),
            Expanded(child: Text(label)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<void>(
      icon: const Icon(Icons.settings_outlined),
      tooltip: 'Ustawienia',
      itemBuilder: (context) => [
        if (onEnforcementWarnings != null)
          PopupMenuItem<void>(
            onTap: () => onEnforcementWarnings!(!enforcementWarnings),
            child: Row(
              children: [
                Icon(enforcementWarnings
                    ? Icons.check_box
                    : Icons.check_box_outline_blank),
                const SizedBox(width: MotoSpace.md),
                const Expanded(child: Text('Ostrzegaj o kontroli prędkości')),
              ],
            ),
          ),
        if (onOpenRegions != null)
          _pozycja(Icons.download_for_offline_outlined, 'Regiony offline',
              onOpenRegions),
        if (onOpenOfflineRouting != null)
          _pozycja(Icons.signal_cellular_off_outlined, 'Routing bez zasięgu',
              onOpenOfflineRouting),
        if (onOpenAppearance != null)
          _pozycja(Icons.palette_outlined, 'Wygląd', onOpenAppearance),
        if (onOpenLink != null)
          _pozycja(Icons.link, 'Otwórz link z trasą', onOpenLink),
        if (onOpenAi != null)
          _pozycja(Icons.auto_awesome_outlined, 'Planowanie zdaniem', onOpenAi),
        if (onOpenGroup != null)
          _pozycja(Icons.groups_outlined, 'Jazda w grupie', onOpenGroup),
        _pozycja(Icons.dns_outlined, 'Zmień instancję', onOpenInstance),
      ],
    );
  }
}

/// Kropka „jesteś tu”. Bez niej pętla startująca „z Twojej lokalizacji”
/// startowała z miejsca, którego nie było widać na mapie.
class HereDot extends StatelessWidget {
  const HereDot({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.hereDot,
        shape: BoxShape.circle,
        border: Border.all(color: tokens.hereHalo, width: 3),
        boxShadow: [BoxShadow(blurRadius: 4, color: tokens.markerShadow)],
      ),
    );
  }
}

/// Punkt trasy: kształt mówi o roli, numer o kolejności.
///
/// Pinezka wskakuje na mapę z animacją, bo przy dotknięciu mapy w rękawicy
/// łatwo nie zauważyć, że coś w ogóle przybyło — a jedyną informacją
/// zwrotną było przeliczenie trasy sekundę później.
class WaypointPin extends StatelessWidget {
  const WaypointPin({
    super.key,
    required this.waypoint,
    required this.number,
    required this.onTap,
    this.moving = false,
  });

  final core.Waypoint waypoint;
  final int number;
  final VoidCallback onTap;

  /// Punkt czeka na nowe miejsce: następne dotknięcie mapy go tam przeniesie.
  /// Obwódka mówi o tym na samej mapie — pasek z podpowiedzią siedzi u
  /// góry ekranu, a wzrok w tej chwili jest przy pinezce.
  final bool moving;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final (color, icon) = switch (waypoint.kind) {
      core.WaypointKind.start => (tokens.startPin, Icons.trip_origin),
      core.WaypointKind.finish => (scheme.primary, Icons.flag),
      core.WaypointKind.via => (scheme.secondary, null),
    };
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MotoMotion.normal,
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Transform.scale(scale: t, child: child),
      child: Tooltip(
        message: moving
            ? 'Dotknij mapy, by przenieść ten punkt'
            : 'Dotknij, by zobaczyć punkt',
        child: GestureDetector(
          onTap: onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: moving ? scheme.tertiary : scheme.onPrimary,
                width: moving ? 4 : 2,
              ),
              boxShadow: [BoxShadow(blurRadius: 4, color: tokens.markerShadow)],
            ),
            child: Center(
              child: icon != null
                  ? Icon(icon, size: 20, color: scheme.onPrimary)
                  : Text(
                      '$number',
                      style: TextStyle(
                        color: scheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Legenda nakładki „mapa krętości”.
///
/// Bez niej kolorowe kreski są ozdobą: nikt nie zgadnie, czy różowy znaczy
/// „kręte”, czy „zamknięte”. Progi biorą się z tej samej miary, co encoded
/// value `curvature` w GraphHopperze (beeline/długość), więc warstwa
/// i profile mówią o tym samym.
class CurvyLegend extends StatelessWidget {
  const CurvyLegend({super.key});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.tokens.onMapSurface,
        borderRadius: MotoRadius.md,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: MotoSpace.md, vertical: MotoSpace.sm),
        // Wrap, a nie Row: trzy podpisy nie mieszczą się w jednym rzędzie
        // na wąskim telefonie, a przy powiększonej czcionce systemowej tym
        // bardziej. Drugi rząd kosztuje kilkanaście pikseli mapy —
        // ścieśniony do nieczytelności podpis kosztuje całą legendę.
        child: Wrap(
          spacing: MotoSpace.md,
          runSpacing: MotoSpace.xs,
          alignment: WrapAlignment.center,
          children: [
            for (final band in MapStyle.curvyLegend)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 18,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Color(band.color),
                      borderRadius: MotoRadius.sm,
                    ),
                  ),
                  const SizedBox(width: MotoSpace.sm),
                  Text(band.label,
                      style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
