import 'dart:io';

import 'package:moto_core/moto_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Zapis trasy do GPX i podanie jej dalej.
///
/// Plik powstaje w katalogu tymczasowym — aplikacja nie prowadzi własnej
/// biblioteki tras i nie zbiera historii przejazdów.
class RouteExport {
  const RouteExport({this.exporter = const GpxExporter()});

  final GpxExporter exporter;

  /// Nazwa pliku z datą i profilem, np. `2026-08-10_curvy_187km.gpx`.
  /// Bez znaków, które psują transfer na Windowsa i do chmury.
  String fileNameFor(Route route, {DateTime? now}) {
    final d = (now ?? DateTime.now());
    final date = '${d.year}-${_two(d.month)}-${_two(d.day)}';
    final km = (route.distanceM / 1000).round();
    final profile = (route.profileId ?? 'trasa').replaceAll(RegExp(r'[^a-z_]'), '');
    return '${date}_${profile}_${km}km.gpx';
  }

  Future<File> writeToTemp(Route route,
      {String? name, List<Waypoint> waypoints = const [], Directory? directory}) async {
    final dir = directory ?? await getTemporaryDirectory();
    final file = File('${dir.path}/${fileNameFor(route)}');
    await file.writeAsString(
      exporter.export(route, name: name, waypoints: waypoints),
    );
    return file;
  }

  Future<void> share(Route route,
      {String? name, List<Waypoint> waypoints = const []}) async {
    final file = await writeToTemp(route, name: name, waypoints: waypoints);
    await Share.shareXFiles([XFile(file.path)], subject: name ?? 'Trasa');
  }

  /// Podanie trasy dalej linkiem. Leci **tekst**, nie plik: link ma się
  /// dać wkleić na czacie, w mailu i w SMS-ie, a nie tylko tam, gdzie
  /// przechodzi załącznik.
  ///
  /// Link nie wskazuje na żaden serwer — cały plan siedzi w nim samym
  /// (patrz [SharedPlan]). Nie ma czego hostować i nie ma czego wygaszać.
  Future<void> shareLink(SharedPlan plan, {String? name}) async {
    await Share.share(plan.toUri().toString(), subject: name ?? 'Trasa');
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}
