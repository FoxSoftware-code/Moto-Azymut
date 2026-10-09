import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_router/l10n/app_localizations.dart';

import '../text/phrases.dart';

import '../map/map_style.dart';
import '../ui/ui.dart';
import 'planner_model.dart';

/// Górna nakładka planera: gdzie liczymy, czego szukamy, czym jedziemy.
class PlannerTopBar extends StatelessWidget {
  const PlannerTopBar({
    super.key,
    required this.model,
    required this.onOpenProfile,
    required this.onOpenAvoid,
    this.onSearch,
    this.onOpenSettings,
    this.onOpenRegions,
    this.onOpenOfflineRouting,
    this.onOpenAppearance,
    this.onOpenLibrary,
    this.onOpenTracks,
    this.onOpenGroup,
    this.groupCount,
    this.onPlanWithAi,
    this.onLoop,
    this.enforcementWarnings = true,
    this.onEnforcementWarnings,
    this.offline = false,
    this.reconnecting = false,
    this.onReconnect,
    this.versionWarning,
  });

  final PlannerModel model;

  final bool offline;
  final bool reconnecting;
  final VoidCallback? onReconnect;
  final String? versionWarning;

  final VoidCallback onOpenProfile;
  final VoidCallback onOpenAvoid;
  final VoidCallback? onSearch;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenRegions;
  final VoidCallback? onOpenOfflineRouting;
  final VoidCallback? onOpenAppearance;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenTracks;
  final VoidCallback? onOpenGroup;
  final int? groupCount;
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
          if (versionWarning != null && !offline) ...[
            StatusBanner(
              tone: StatusTone.warning,
              message: versionWarning!,
            ),
            const SizedBox(height: MotoSpace.sm),
          ],
          _PasekSzukania(
            offline: offline,
            reconnecting: reconnecting,
            onReconnect: onReconnect,
            onTap: onSearch,
            menu: PlannerMenu(
              enforcementWarnings: enforcementWarnings,
              onEnforcementWarnings: onEnforcementWarnings,
              onOpenInstance: onOpenSettings,
              onOpenRegions: onOpenRegions,
              onOpenOfflineRouting: onOpenOfflineRouting,
              onOpenAppearance: onOpenAppearance,
              onOpenLibrary: onOpenLibrary,
              onOpenTracks: onOpenTracks,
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
                  label: Phrases.of(context)
                      .messages
                      .profileLabel(model.profile.id),
                  onTap: onOpenProfile,
                ),
                const SizedBox(width: MotoSpace.sm),
                Pill(
                  icon: Icons.block,
                  label: model.avoid.isEmpty
                      ? AppLocalizations.of(context).pillAvoid
                      : AppLocalizations.of(context).pillAvoidCount(model.avoid.count),
                  active: model.avoid.isNotEmpty,
                  onTap: onOpenAvoid,
                ),
                if (onLoop != null) ...[
                  const SizedBox(width: MotoSpace.sm),
                  Pill(
                      icon: Icons.loop,
                      label: AppLocalizations.of(context).actionLoop,
                      onTap: onLoop!),
                ],
                if (onPlanWithAi != null) ...[
                  const SizedBox(width: MotoSpace.sm),
                  Pill(
                    icon: Icons.auto_awesome,
                    label: AppLocalizations.of(context).pillAi,
                    onTap: onPlanWithAi!,
                  ),
                ],
                if (groupCount != null && onOpenGroup != null) ...[
                  const SizedBox(width: MotoSpace.sm),
                  Pill(
                    icon: Icons.groups,
                    label: groupCount == 0
                        ? AppLocalizations.of(context).pillGroup
                        : AppLocalizations.of(context).pillGroupCount(groupCount!),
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

class _PasekSzukania extends StatelessWidget {
  const _PasekSzukania({
    required this.onTap,
    required this.menu,
    this.offline = false,
    this.reconnecting = false,
    this.onReconnect,
  });

  final VoidCallback? onTap;
  final Widget menu;
  final bool offline;
  final bool reconnecting;
  final VoidCallback? onReconnect;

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
                        child: Text(
                          available
                              ? AppLocalizations.of(context).searchPlace
                              : AppLocalizations.of(context).searchUnavailable,
                          style: TextStyle(color: scheme.onSurface),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (offline) ...[
                        const SizedBox(width: MotoSpace.sm),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            AppLocalizations.of(context).offlineChip,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                          padding: EdgeInsets.zero,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (offline)
            IconButton(
              onPressed: reconnecting ? null : onReconnect,
              tooltip: AppLocalizations.of(context).reconnect,
              icon: reconnecting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_off),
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

/// Menu pod zębatką — krótka lista; reszta siedzi w arkuszach (trasy, profil).
class PlannerMenu extends StatelessWidget {
  const PlannerMenu({
    super.key,
    required this.enforcementWarnings,
    required this.onEnforcementWarnings,
    required this.onOpenInstance,
    this.onOpenRegions,
    this.onOpenOfflineRouting,
    this.onOpenAppearance,
    this.onOpenLibrary,
    this.onOpenTracks,
    this.onOpenGroup,
  });

  final bool enforcementWarnings;
  final ValueChanged<bool>? onEnforcementWarnings;
  final VoidCallback? onOpenInstance;
  final VoidCallback? onOpenRegions;
  final VoidCallback? onOpenOfflineRouting;
  final VoidCallback? onOpenAppearance;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenTracks;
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
    final l = AppLocalizations.of(context);
    return PopupMenuButton<void>(
      icon: const Icon(Icons.settings_outlined),
      tooltip: l.menuSettings,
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
                Expanded(child: Text(l.menuEnforcementWarnings)),
              ],
            ),
          ),
        if (onOpenLibrary != null)
          _pozycja(Icons.folder_outlined, l.menuLibrary, onOpenLibrary),
        if (onOpenTracks != null)
          _pozycja(Icons.timeline, l.menuTracks, onOpenTracks),
        if (onOpenRegions != null)
          _pozycja(Icons.download_for_offline_outlined, l.menuRegions,
              onOpenRegions),
        if (onOpenOfflineRouting != null)
          _pozycja(Icons.signal_cellular_off_outlined, l.menuOfflineRouting,
              onOpenOfflineRouting),
        if (onOpenGroup != null)
          _pozycja(Icons.groups_outlined, l.menuGroup, onOpenGroup),
        if (onOpenAppearance != null)
          _pozycja(Icons.palette_outlined, l.appearanceTitle, onOpenAppearance),
        _pozycja(Icons.dns_outlined, l.menuInstance, onOpenInstance),
      ],
    );
  }
}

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
            ? AppLocalizations.of(context).waypointPinMoving
            : AppLocalizations.of(context).waypointPinTap,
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

class CurvyLegend extends StatefulWidget {
  const CurvyLegend({super.key});

  @override
  State<CurvyLegend> createState() => _CurvyLegendState();
}

class _CurvyLegendState extends State<CurvyLegend> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.tokens.onMapSurface,
      borderRadius: MotoRadius.md,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: MotoSpace.md, vertical: MotoSpace.sm),
          child: _expanded
              ? Wrap(
                  spacing: MotoSpace.md,
                  runSpacing: MotoSpace.xs,
                  alignment: WrapAlignment.start,
                  children: [
                    for (final band in MapStyle.curvyLegend)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _BandSwatch(color: band.color),
                          const SizedBox(width: MotoSpace.sm),
                          Text(
                              switch (band.level) {
                                CurvyLevel.high =>
                                  AppLocalizations.of(context).curvyHigh,
                                CurvyLevel.medium =>
                                  AppLocalizations.of(context).curvyMedium,
                                CurvyLevel.low =>
                                  AppLocalizations.of(context).curvyLow,
                              },
                              style: Theme.of(context).textTheme.labelSmall),
                        ],
                      ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < MapStyle.curvyLegend.length; i++) ...[
                      if (i > 0) const SizedBox(width: MotoSpace.xs),
                      _BandSwatch(color: MapStyle.curvyLegend[i].color),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class _BandSwatch extends StatelessWidget {
  const _BandSwatch({required this.color});

  final int color;

  @override
  Widget build(BuildContext context) => Container(
        width: 18,
        height: 4,
        decoration: BoxDecoration(
          color: Color(color),
          borderRadius: MotoRadius.sm,
        ),
      );
}
