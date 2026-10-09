import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:moto_router/l10n/app_localizations.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/track_store.dart';
import '../track/track_recording_controller.dart';
import '../ui/ui.dart';

String formatTrackDuration(int seconds) {
  final h = seconds ~/ 3600;
  final min = (seconds % 3600) ~/ 60;
  if (h > 0) return '$h h ${min.toString().padLeft(2, '0')} min';
  return '$min min';
}

Future<void> showTrackSavedDialog(
  BuildContext context, {
  required core.RecordedTrack track,
  required TrackStore store,
}) async {
  final km = (track.computedDistanceM / 1000).toStringAsFixed(0);
  final time = formatTrackDuration(track.durationS);
  final action = await showDialog<_TrackSavedAction>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(AppLocalizations.of(context).trackSaved),
      content: Text('$km km, $time'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(_TrackSavedAction.delete),
          child: Text(AppLocalizations.of(context).waypointDelete),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_TrackSavedAction.export),
          child: Text(AppLocalizations.of(context).trackExportGpx),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_TrackSavedAction.ok),
          child: const Text('OK'),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case _TrackSavedAction.delete:
      await store.delete(track.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).trackDeleted)),
        );
      }
    case _TrackSavedAction.export:
      await _exportTrackGpx(track);
    case _TrackSavedAction.ok:
    case null:
      break;
  }
}

enum _TrackSavedAction { ok, export, delete }

Future<void> _exportTrackGpx(core.RecordedTrack track) async {
  const exporter = core.GpxExporter();
  final dir = await getTemporaryDirectory();
  final safeName = track.name.replaceAll(RegExp(r'[^\w\s-]'), '').trim();
  final file = File('${dir.path}/${safeName.isEmpty ? track.id : safeName}.gpx');
  await file.writeAsString(exporter.exportRecordedTrack(track));
  await Share.shareXFiles([XFile(file.path)], subject: track.name);
}

Future<void> showTrackListSheet(
  BuildContext context, {
  required TrackStore store,
  required TrackRecordingController? recording,
  VoidCallback? onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            MotoSpace.md, 0, MotoSpace.md, MotoSpace.md),
        child: _TrackListBody(
          store: store,
          recording: recording,
          onChanged: onChanged,
        ),
      ),
    ),
  );
}

class _TrackListBody extends StatefulWidget {
  const _TrackListBody({
    required this.store,
    required this.recording,
    this.onChanged,
  });

  final TrackStore store;
  final TrackRecordingController? recording;
  final VoidCallback? onChanged;

  @override
  State<_TrackListBody> createState() => _TrackListBodyState();
}

class _TrackListBodyState extends State<_TrackListBody> {
  List<RecordedTrackMeta> _tracks = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    final tracks = await widget.store.list();
    if (!mounted) return;
    setState(() {
      _tracks = tracks;
      _loading = false;
    });
  }

  Future<void> _rename(RecordedTrackMeta meta) async {
    final controller = TextEditingController(text: meta.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context).trackRename),
        content: TextField(
          controller: controller,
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
                Navigator.of(context).pop(controller.text.trim()),
            child: Text(AppLocalizations.of(context).actionSave),
          ),
        ],
      ),
    );
    if (name == null || !mounted) return;
    await widget.store.rename(meta.id, name);
    widget.onChanged?.call();
    await _reload();
  }

  Future<void> _delete(RecordedTrackMeta meta) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context).trackDeleteTitle),
        content: Text(meta.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(AppLocalizations.of(context).waypointDelete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.store.delete(meta.id);
    widget.onChanged?.call();
    await _reload();
  }

  Future<void> _export(RecordedTrackMeta meta) async {
    final track = await widget.store.byId(meta.id);
    if (track == null || !mounted) return;
    await _exportTrackGpx(track);
  }

  Future<void> _toggleRecording() async {
    final rec = widget.recording;
    if (rec == null) return;
    if (rec.isActive) {
      final track = await rec.stop();
      widget.onChanged?.call();
      if (!mounted) return;
      if (track != null) {
        await showTrackSavedDialog(context, track: track, store: widget.store);
        widget.onChanged?.call();
      }
      await _reload();
    } else {
      final ok = await rec.start();
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).navNoLocationAccess)),
        );
      }
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final rec = widget.recording;
    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(l.menuTracks),
        if (rec != null)
          ListTile(
            leading: Icon(
              rec.isActive ? Icons.stop_circle_outlined : Icons.fiber_manual_record,
              color: rec.isActive ? Theme.of(context).colorScheme.error : null,
            ),
            title: Text(rec.isActive ? l.navStopRecording : l.navRecord),
            subtitle: rec.isActive
                ? Text(
                    l.trackLive((rec.liveDistanceM / 1000).toStringAsFixed(1),
                        rec.pointCount),
                  )
                : Text(l.trackLocalOnly),
            onTap: _toggleRecording,
          ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(MotoSpace.lg),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_tracks.isEmpty)
          Padding(
            padding: const EdgeInsets.all(MotoSpace.lg),
            child: Text(l.trackNone),
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.45,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _tracks.length,
              itemBuilder: (context, i) {
                final meta = _tracks[i];
                final d = meta.startedAt.toLocal();
                final date =
                    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
                final km = (meta.distanceM / 1000).toStringAsFixed(1);
                return ListTile(
                  title: Text(meta.name),
                  subtitle: Text('$date · $km km'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      switch (v) {
                        case 'rename':
                          await _rename(meta);
                        case 'export':
                          await _export(meta);
                        case 'delete':
                          await _delete(meta);
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(value: 'rename', child: Text(l.trackRename)),
                      PopupMenuItem(
                          value: 'export', child: Text(l.trackExportGpx)),
                      PopupMenuItem(
                          value: 'delete', child: Text(l.waypointDelete)),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

