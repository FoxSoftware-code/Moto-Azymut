import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:moto_core/moto_core.dart';
import 'package:moto_azymut/l10n/app_localizations.dart';

import '../ui/ui.dart';
import 'qr_decode.dart';

/// Skanowanie zaproszenia z cudzego ekranu.
///
/// Kamera jest **drogą wygodniejszą, a nie jedyną**: potrafi nie wstać (brak
/// zgody, zajęta przez inną aplikację, telefon bez aparatu), a dołączenie do
/// grupy nie może się wtedy kończyć. Dlatego wklejenie linku stoi obok
/// podglądu przez cały czas, a nie dopiero po awarii.
class GroupScannerPage extends StatefulWidget {
  const GroupScannerPage({super.key, this.cameras});

  /// Wstrzykiwane w testach — `availableCameras()` sięga do platformy.
  final Future<List<CameraDescription>> Function()? cameras;

  @override
  State<GroupScannerPage> createState() => _GroupScannerPageState();
}

class _GroupScannerPageState extends State<GroupScannerPage> {
  CameraController? _camera;
  /// Komunikat jako przepis — `initState` nie ma jeszcze dostępu do tekstów.
  String Function(AppLocalizations l)? _blad;
  bool _zajete = false;

  /// Klatki lecą 30 razy na sekundę, a dekoder potrzebuje jednej na jakieś
  /// 300 ms. Reszta jest wyrzucana od razu — bez tego kolejka klatek rośnie
  /// szybciej, niż izolata je przerabia, i podgląd zamiera.
  DateTime _ostatnia = DateTime.fromMillisecondsSinceEpoch(0);
  static const _odstep = Duration(milliseconds: 320);

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final dostepne = await (widget.cameras ?? availableCameras)();
      if (dostepne.isEmpty) {
        setState(() => _blad = (l) => l.scanNoCamera);
        return;
      }
      final tylna = dostepne.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => dostepne.first,
      );
      final camera = CameraController(
        tylna,
        // Wyżej niż `medium` nie poprawia odczytu (kadrujemy do 480 px),
        // a kosztuje pamięć na każdej klatce.
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );
      await camera.initialize();
      if (!mounted) {
        await camera.dispose();
        return;
      }
      await camera.startImageStream(_onKlatka);
      setState(() => _camera = camera);
    } on CameraException catch (e) {
      setState(() => _blad = switch (e.code) {
            'CameraAccessDenied' => (l) => l.scanCameraDenied,
            _ => (l) => l.scanCameraFailed(e.code),
          });
    } on Object catch (e) {
      setState(() => _blad = (l) => l.scanCameraFailed('$e'));
    }
  }

  Future<void> _onKlatka(CameraImage image) async {
    if (_zajete) return;
    final teraz = DateTime.now();
    if (teraz.difference(_ostatnia) < _odstep) return;
    _ostatnia = teraz;
    _zajete = true;
    try {
      final plane = image.planes.first;
      final jasnosc = image.format.group == ImageFormatGroup.bgra8888
          ? luminanceFromBgra(plane.bytes, image.width, image.height)
          : Int8List.view(plane.bytes.buffer, plane.bytes.offsetInBytes,
              plane.bytes.length);
      final tekst = await compute(
        decodeQrFrame,
        QrFrame(
          jasnosc,
          image.width,
          image.height,
          stride: image.format.group == ImageFormatGroup.bgra8888
              ? image.width
              : plane.bytesPerRow,
        ),
      );
      if (tekst != null) _znaleziono(tekst);
    } on Object catch (_) {
      // Pojedyncza klatka nie do odczytania to stan normalny, nie awaria.
    } finally {
      _zajete = false;
    }
  }

  void _znaleziono(String tekst) {
    final invite = GroupInvite.tryParse(tekst);
    if (invite == null) {
      // Kod odczytany, ale nie nasz. Mówimy o tym wprost, zamiast dalej
      // udawać, że nic nie widać — inaczej ktoś celuje w bilet parkingowy
      // przez minutę i myśli, że skaner nie działa.
      setState(() => _blad = (l) => l.scanNotInvite);
      return;
    }
    Navigator.of(context).pop(invite);
  }

  Future<void> _wklej() async {
    final invite = await showDialog<GroupInvite>(
      context: context,
      builder: (_) => const _WklejLink(),
    );
    if (invite != null && mounted) Navigator.of(context).pop(invite);
  }

  @override
  void dispose() {
    final camera = _camera;
    _camera = null;
    if (camera != null) {
      unawaited(camera.stopImageStream().catchError((Object _) {}));
      unawaited(camera.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).scanTitle)),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (camera != null && camera.value.isInitialized)
            FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: camera.value.previewSize?.height ?? 1,
                height: camera.value.previewSize?.width ?? 1,
                child: CameraPreview(camera),
              ),
            )
          else
            const ColoredBox(color: Colors.black),
          const Center(child: _Celownik()),
          Positioned(
            left: MotoSpace.lg,
            right: MotoSpace.lg,
            bottom: MotoSpace.lg,
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_blad != null)
                    StatusBanner(
                        tone: StatusTone.warning,
                        message: _blad!(AppLocalizations.of(context)))
                  else
                    StatusBanner(
                      tone: StatusTone.info,
                      message: AppLocalizations.of(context).scanAim,
                    ),
                  const SizedBox(height: MotoSpace.md),
                  FilledButton.tonalIcon(
                    onPressed: _wklej,
                    icon: const Icon(Icons.content_paste),
                    label: Text(AppLocalizations.of(context).scanPasteInstead),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ramka celownika. Kadrujemy klatkę do środkowego kwadratu, więc ekran musi
/// pokazać, gdzie ten kwadrat jest — inaczej ktoś celuje rogiem i nie wie,
/// dlaczego nic się nie dzieje.
class _Celownik extends StatelessWidget {
  const _Celownik();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: 240,
          height: 240,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white70, width: 3),
            borderRadius: MotoRadius.lg,
          ),
        ),
      );
}

class _WklejLink extends StatefulWidget {
  const _WklejLink();

  @override
  State<_WklejLink> createState() => _WklejLinkState();
}

class _WklejLinkState extends State<_WklejLink> {
  final _pole = TextEditingController();
  /// Komunikat jako przepis — `initState` nie ma jeszcze dostępu do tekstów.
  String Function(AppLocalizations l)? _blad;

  @override
  void dispose() {
    _pole.dispose();
    super.dispose();
  }

  void _zatwierdz() {
    final invite = GroupInvite.tryParse(_pole.text);
    if (invite == null) {
      setState(() => _blad = (l) => l.scanPasteInvalid);
      return;
    }
    Navigator.of(context).pop(invite);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(AppLocalizations.of(context).scanPasteTitle),
        content: TextField(
          controller: _pole,
          autofocus: true,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: 'motoazymut://grupa#…',
            errorText: _blad?.call(AppLocalizations.of(context)),
          ),
          onSubmitted: (_) => _zatwierdz(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(AppLocalizations.of(context).actionCancel),
          ),
          FilledButton(
              onPressed: _zatwierdz, child: Text(AppLocalizations.of(context).scanJoin)),
        ],
      );
}
