import 'package:flutter/material.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';

import '../data/region_store.dart';
import '../data/regions_client.dart';
import '../text/phrases.dart';
import '../ui/ui.dart';

/// Regiony offline: co instancja ma do pobrania, co już jest na telefonie
/// i z czego korzysta mapa.
///
/// Ekran mówi wprost, czego pobranie **nie** daje: trasy nadal liczy
/// instancja. Odkrycie tego w Bieszczadach, po zjechaniu z zasięgu, jest
/// gorsze niż jedno zdanie na ekranie.
class RegionsPage extends StatefulWidget {
  const RegionsPage({
    super.key,
    required this.store,
    required this.available,
    required this.activeRegionId,
    required this.onUseOffline,
  });

  final RegionStore store;

  /// Katalog z instancji. Pusty, gdy instancja nie wystawia regionów.
  final List<RegionListing> available;

  /// Region, z którego mapa czyta kafle. `null` = kafle z instancji.
  final String? activeRegionId;
  final ValueChanged<String?> onUseOffline;

  @override
  State<RegionsPage> createState() => _RegionsPageState();
}

class _RegionsPageState extends State<RegionsPage> {
  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStore);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStore);
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  Future<void> _download(RegionListing listing) async {
    final ok = await widget.store.download(listing);
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    final error = widget.store.error;
    final message = ok
        ? l.regionDownloaded(listing.region.name)
        : (error == null
            ? l.regionDownloadFailed
            : Phrases.of(context).messages.regionError(error));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _remove(InstalledRegion region) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context).regionRemoveTitle(region.region.name)),
        content: Text(
          AppLocalizations.of(context).regionRemoveBody(formatBytes(region.bytes)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).regionKeep),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(AppLocalizations.of(context).waypointDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (widget.activeRegionId == region.region.id) {
      widget.onUseOffline(null);
    }
    await widget.store.remove(region.region.id);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final progress = store.progress;
    final l = AppLocalizations.of(context);
    return SettingsScaffold(
      title: l.menuRegions,
      children: [
        _OfflineNote(hasGraph: store.hasOfflineRouting),
        if (widget.available.isEmpty)
          SectionCard(
            child: Text(l.regionsNoneAvailable),
          ),
        for (final listing in widget.available)
          _RegionTile(
            listing: listing,
            installed: store[listing.region.id],
            progress: progress?.regionId == listing.region.id ? progress : null,
            busyElsewhere: store.busy && progress?.regionId != listing.region.id,
            active: widget.activeRegionId == listing.region.id,
            onDownload: () => _download(listing),
            onCancel: store.cancel,
            onRemove: () {
              final installed = store[listing.region.id];
              if (installed != null) _remove(installed);
            },
            onUse: (use) => widget.onUseOffline(use ? listing.region.id : null),
          ),
      ],
    );
  }
}

/// Bez tego zdania „region pobrany” brzmi jak „aplikacja działa offline”.
///
/// Treść zależy od stanu, bo region składa się z osobno pobieranych
/// rodzajów ([RegionKind]) i każdy daje co innego: mapa daje tło, graf
/// daje trasy, korytarze dają zakręty. Jedno zdanie na wszystkie przypadki
/// musiałoby kłamać w co najmniej jednym.
class _OfflineNote extends StatelessWidget {
  const _OfflineNote({required this.hasGraph});

  /// Czy którykolwiek pobrany region liczy trasy bez zasięgu.
  final bool hasGraph;

  @override
  Widget build(BuildContext context) {
    return StatusBanner(
      tone: hasGraph ? StatusTone.success : StatusTone.info,
      message: hasGraph
          // Trasa z telefonu jest INNA, nie gorszą wersją tej samej. To zdanie
          // ma to powiedzieć, zanim ktoś odkryje różnicę w Bieszczadach.
          ? AppLocalizations.of(context).regionsNoteGraph(AppLocalizations.of(context).menuOfflineRouting)
          : AppLocalizations.of(context).regionsNoteMapOnly,
    );
  }
}

class _RegionTile extends StatelessWidget {
  const _RegionTile({
    required this.listing,
    required this.installed,
    required this.progress,
    required this.busyElsewhere,
    required this.active,
    required this.onDownload,
    required this.onCancel,
    required this.onRemove,
    required this.onUse,
  });

  final RegionListing listing;
  final InstalledRegion? installed;
  final DownloadProgress? progress;
  final bool busyElsewhere;
  final bool active;
  final VoidCallback onDownload;
  final VoidCallback onCancel;
  final VoidCallback onRemove;
  final ValueChanged<bool> onUse;

  @override
  Widget build(BuildContext context) {
    final region = listing.region;
    final downloading = progress != null;
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: MotoMotion.normal,
      curve: MotoMotion.curve,
      margin: const EdgeInsets.only(bottom: MotoSpace.md),
      decoration: BoxDecoration(
        borderRadius: MotoRadius.lg,
        color: scheme.surfaceContainerLow,
        // Aktywny region ma obwódkę, a nie tylko przełącznik w środku:
        // „skąd jest ta mapa” to pytanie zadawane z odległości ręki.
        border: Border.all(
          color: active ? scheme.primary : Colors.transparent,
          width: 2,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            MotoSpace.md, MotoSpace.md, MotoSpace.md, MotoSpace.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    region.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  formatBytes(listing.totalBytes),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ],
            ),
            if (region.dataBuilt != null)
              Text(
                AppLocalizations.of(context).regionDataFrom('${region.dataBuilt}'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            _RozbicieRozmiarow(listing: listing, installed: installed),
            if (downloading) ...[
              const SizedBox(height: MotoSpace.sm),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: progress!.fraction ?? 0),
                duration: MotoMotion.normal,
                builder: (context, value, _) => ClipRRect(
                  borderRadius: MotoRadius.sm,
                  child: LinearProgressIndicator(
                    value: progress!.fraction == null ? null : value,
                    minHeight: 6,
                  ),
                ),
              ),
              const SizedBox(height: MotoSpace.xs),
              Text(
                AppLocalizations.of(context).regionProgress(formatBytes(progress!.received),
                    formatBytes(progress!.total ?? listing.totalBytes)),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (installed != null && !downloading) ...[
                  // Przelacznik zrodla kafli: jeden region na raz, bo mapa
                  // czyta jeden plik. Wybor jest jawny - aplikacja nie
                  // zgaduje, ktory region ma teraz sens.
                  Expanded(
                    child: SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: active,
                      onChanged: onUse,
                      title: Text(AppLocalizations.of(context).regionUseMap),
                    ),
                  ),
                  IconButton(
                    onPressed: onRemove,
                    icon: const Icon(Icons.delete_outline),
                    tooltip: AppLocalizations.of(context).regionRemoveData,
                  ),
                ],
                if (downloading)
                  TextButton.icon(
                    onPressed: onCancel,
                    icon: const Icon(Icons.stop),
                    label: Text(AppLocalizations.of(context).regionCancel),
                  )
                else if (installed == null)
                  FilledButton.icon(
                    onPressed: busyElsewhere ? null : onDownload,
                    icon: const Icon(Icons.download),
                    label: Text(AppLocalizations.of(context).regionDownload),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Rozmiar po ludzku. Bajty przy 2 GB nikomu nic nie mówią.
String formatBytes(int bytes) {
  if (bytes >= 1000000000) return '${(bytes / 1e9).toStringAsFixed(1)} GB';
  if (bytes >= 1000000) return '${(bytes / 1e6).round()} MB';
  if (bytes >= 1000) return '${(bytes / 1e3).round()} kB';
  return '$bytes B';
}

/// Z czego składa się region i ile waży każda część.
///
/// „420 MB” i „420 MB mapy + 180 MB routingu + 6 MB korytarzy” to dwie
/// różne decyzje. Graf jest duży i nie każdy go potrzebuje — kto jeździ
/// w zasięgu, ma prawo wziąć samą mapę i wiedzieć, ile na tym oszczędza.
class _RozbicieRozmiarow extends StatelessWidget {
  const _RozbicieRozmiarow({required this.listing, required this.installed});

  final RegionListing listing;
  final InstalledRegion? installed;

  static Map<String, String> _etykiety(AppLocalizations l) => {
        RegionKind.tiles: l.regionKindTiles,
        RegionKind.curvy: l.regionKindCurvy,
        RegionKind.graph: l.regionKindGraph,
        RegionKind.corridors: l.regionKindCorridors,
        RegionKind.elevation: l.regionKindElevation,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final czesci = <Widget>[];
    final etykiety = _etykiety(AppLocalizations.of(context));

    for (final kind in etykiety.keys) {
      final file = listing.fileOf(kind);
      if (file == null) continue;
      final mam = installed?.has(kind) ?? false;
      czesci.add(Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              mam ? Icons.check_circle : Icons.circle_outlined,
              size: 13,
              color: mam ? theme.colorScheme.primary : theme.colorScheme.outline,
            ),
            const SizedBox(width: 3),
            Text(
              '${etykiety[kind]} ${formatBytes(file.sizeBytes)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ));
    }

    if (czesci.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(runSpacing: 2, children: czesci),
    );
  }
}
