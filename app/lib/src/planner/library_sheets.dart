import 'dart:async';

import 'package:flutter/material.dart';
import 'package:moto_router/l10n/app_localizations.dart';
import 'package:moto_core/moto_core.dart' as core;

import '../data/route_library_store.dart';
import '../ui/ui.dart';
import 'planner_model.dart';
import 'poi_layer.dart';

/// Import GPX: plan (punkty) albo ślad (geometria).
enum GpxImportMode { plan, track }

Future<GpxImportMode?> showGpxImportSheet(BuildContext context) {
  return showModalBottomSheet<GpxImportMode>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetTitle(AppLocalizations.of(context).gpxImportTitle),
          ListTile(
            leading: const Icon(Icons.route_outlined),
            title: Text(AppLocalizations.of(context).waypointsSheetTitle),
            subtitle: Text(AppLocalizations.of(context).gpxImportPlanHint),
            onTap: () => Navigator.of(context).pop(GpxImportMode.plan),
          ),
          ListTile(
            leading: const Icon(Icons.timeline),
            title: Text(AppLocalizations.of(context).gpxImportTrack),
            subtitle: Text(AppLocalizations.of(context).gpxImportTrackHint),
            onTap: () => Navigator.of(context).pop(GpxImportMode.track),
          ),
        ],
      ),
    ),
  );
}

Future<void> showRouteLibrarySheet(
  BuildContext context, {
  required RouteLibraryStore library,
  required PlannerModel model,
  required void Function(core.SavedRoute route) onLoad,
  VoidCallback? onImportGpx,
  VoidCallback? onOpenLink,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            MotoSpace.md, 0, MotoSpace.md, MotoSpace.md),
        child: _RouteLibraryBody(
          library: library,
          model: model,
          onLoad: onLoad,
          onImportGpx: onImportGpx,
          onOpenLink: onOpenLink,
        ),
      ),
    ),
  );
}

class _RouteLibraryBody extends StatefulWidget {
  const _RouteLibraryBody({
    required this.library,
    required this.model,
    required this.onLoad,
    this.onImportGpx,
    this.onOpenLink,
  });

  final RouteLibraryStore library;
  final PlannerModel model;
  final void Function(core.SavedRoute route) onLoad;
  final VoidCallback? onImportGpx;
  final VoidCallback? onOpenLink;

  @override
  State<_RouteLibraryBody> createState() => _RouteLibraryBodyState();
}

class _RouteLibraryBodyState extends State<_RouteLibraryBody> {
  List<core.SavedRoute> _routes = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final routes = await widget.library.list();
    if (!mounted) return;
    setState(() {
      _routes = routes;
      _loading = false;
    });
  }

  Future<void> _saveCurrent() async {
    final nameController = TextEditingController(
      text: widget.model.toSavedRoute(id: 'x')?.name,
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context).librarySaveTitle),
        content: TextField(
          controller: nameController,
          autofocus: true,
          decoration: InputDecoration(labelText: AppLocalizations.of(context).nameLabel),
          onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(AppLocalizations.of(context).actionCancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(nameController.text.trim()),
            child: Text(AppLocalizations.of(context).actionSave),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    final saved = widget.model.toSavedRoute(
      id: newRouteId(),
      name: name.isEmpty ? null : name,
    );
    if (saved == null) return;
    await widget.library.save(saved);
    if (!mounted) return;
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).librarySaved)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final starred = [
      for (final r in _routes)
        if (r.starred) r,
    ];
    final recent = [
      for (final r in _routes)
        if (!r.starred) r,
    ];

    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(l.menuLibrary),
        if (widget.onImportGpx != null || widget.onOpenLink != null)
          Wrap(
            spacing: MotoSpace.sm,
            runSpacing: MotoSpace.xs,
            children: [
              if (widget.onImportGpx != null)
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onImportGpx!();
                  },
                  icon: const Icon(Icons.upload_file_outlined),
                  label: Text(l.libraryImportGpx),
                ),
              if (widget.onOpenLink != null)
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onOpenLink!();
                  },
                  icon: const Icon(Icons.link),
                  label: Text(l.libraryOpenLink),
                ),
            ],
          ),
        if (widget.model.waypoints.length >= 2)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: widget.model.busy ? null : _saveCurrent,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(l.librarySaveCurrent),
            ),
          ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(MotoSpace.lg),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_routes.isEmpty)
          Padding(
            padding: const EdgeInsets.all(MotoSpace.md),
            child: Text(l.libraryEmpty),
          )
        else ...[
          if (starred.isNotEmpty) ...[
            Text(l.libraryStarred, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: MotoSpace.sm),
            for (final route in starred) _RouteTile(
              route: route,
              onOpen: () {
                Navigator.of(context).pop();
                widget.onLoad(route);
              },
              onStar: () async {
                await widget.library.setStarred(route.id, false);
                await _reload();
              },
              onDelete: () async {
                await widget.library.delete(route.id);
                await _reload();
              },
            ),
            const SizedBox(height: MotoSpace.md),
          ],
          if (recent.isNotEmpty) ...[
            Text(l.libraryRecent, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: MotoSpace.sm),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.45,
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: recent.length,
                itemBuilder: (context, i) {
                  final route = recent[i];
                  return _RouteTile(
                    route: route,
                    onOpen: () {
                      Navigator.of(context).pop();
                      widget.onLoad(route);
                    },
                    onStar: () async {
                      await widget.library.setStarred(route.id, true);
                      await _reload();
                    },
                    onDelete: () async {
                      await widget.library.delete(route.id);
                      await _reload();
                    },
                  );
                },
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _RouteTile extends StatelessWidget {
  const _RouteTile({
    required this.route,
    required this.onOpen,
    required this.onStar,
    required this.onDelete,
  });

  final core.SavedRoute route;
  final VoidCallback onOpen;
  final VoidCallback onStar;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final date = route.savedAt.toLocal();
    final l = AppLocalizations.of(context);
    final subtitle = [
      l.libraryPoints(route.waypoints.length),
      if (route.hasGeometry) l.libraryWithGeometry,
      '${date.day}.${date.month}.${date.year}',
    ].join(' · ');
    return ListTile(
      leading: Icon(route.isLoop ? Icons.loop : Icons.route_outlined),
      title: Text(route.name),
      subtitle: Text(subtitle),
      onTap: onOpen,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: onStar,
            icon: Icon(
              route.starred ? Icons.star : Icons.star_border,
              color: route.starred ? Colors.amber.shade700 : null,
            ),
            tooltip: route.starred ? l.libraryUnstar : l.libraryStar,
          ),
          IconButton(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline),
            tooltip: l.waypointDelete,
          ),
        ],
      ),
    );
  }
}

Future<void> showPoiLayerSheet(
  BuildContext context, {
  required Set<String> selected,
  required List<String> available,
  required ValueChanged<Set<String>> onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      final current = Set<String>.from(selected);
      return SafeArea(
        child: StatefulBuilder(
          builder: (context, setState) {
            final categories = available.isEmpty
                ? PoiLayerController.defaultCategories.toList()
                : available;
            return Padding(
              padding: const EdgeInsets.fromLTRB(
                  MotoSpace.md, 0, MotoSpace.md, MotoSpace.md),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetTitle(AppLocalizations.of(context).poiSheetTitle),
                  Text(
                    AppLocalizations.of(context).poiSheetHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: MotoSpace.sm),
                  Wrap(
                    spacing: MotoSpace.sm,
                    runSpacing: MotoSpace.sm,
                    children: [
                      for (final cat in categories)
                        FilterChip(
                          label: Text(poiCategoryLabel(AppLocalizations.of(context), cat)),
                          selected: current.contains(cat),
                          onSelected: (on) {
                            setState(() {
                              if (on) {
                                current.add(cat);
                              } else {
                                current.remove(cat);
                              }
                            });
                            onChanged(Set<String>.from(current));
                          },
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      );
    },
  );
}
