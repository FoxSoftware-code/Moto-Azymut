// Kalibracja współczynnika `k` w generatorze pętli (`LoopPlanner.circleFactor`).
//
// `R = D / (2π) × k`. Współczynnik zbija promień okręgu kotwic, bo drogi nie
// biegną po okręgu — realna trasa jest dłuższa niż obwód. Wartość wyjściowa
// 0.65 była zgadnięta; ten skrypt ją zmierzył (dziś 0.55).
//
// Sposób pomiaru: dla każdego `k` z siatki liczymy pętle dla iloczynu
// (starty × dystanse docelowe) i patrzymy na `deviation` najlepszego wariantu,
// czyli |zmierzony − docelowy| / docelowy. Dobre `k` to takie, przy którym
// mediana jest najniższa, a p90 nie odjeżdża — pojedyncza pętla może wypaść
// źle z powodu topografii, więc średnia kłamałaby.
//
// Pomiar z 2026-10: snap skalowany, k = 0.55 (ARCHITECTURE.md → „Trasa
// pętlowa”). Instancja z jednym województwem nie policzy 250 km, więc tam
// trzeba podać własne starty i krótsze dystanse:
//
//     dart run tool/calibrate_loop.dart --instance http://localhost:8080 \
//         --starts starts.csv --distances 60,100,150 --k-min 0.30
//
// Narzędzie odpalane RĘCZNIE na żywej instancji, jak `scripts/build-data.sh`.
// Nie jest testem: potrzebuje sieci i liczy setki tras.
//
//     dart run tool/calibrate_loop.dart --instance http://localhost:8080
//     dart run tool/calibrate_loop.dart --instance ... --starts starts.csv --csv wynik.csv
//
// Licencja: GPL-3.0 (jak reszta pakietu).

import 'dart:convert';
import 'dart:io';

import 'package:moto_core/moto_core.dart';

/// Domyślne starty: rozrzucone po Polsce, żeby próbka nie opisywała jednej
/// topografii. Górski start ma inną gęstość dróg niż nizinny i to jest
/// dokładnie ta zmienność, którą `k` musi znieść.
const _defaultStarts = <(String, LatLng)>[
  ('Kielce', LatLng(50.8661, 20.6286)),
  ('Zakopane', LatLng(49.2992, 19.9496)),
  ('Wałbrzych', LatLng(50.7714, 16.2845)),
  ('Olsztyn', LatLng(53.7784, 20.4801)),
  ('Lublin', LatLng(51.2465, 22.5684)),
  ('Poznań', LatLng(52.4064, 16.9252)),
];

/// Dystanse docelowe. Krótka pętla ma inny stosunek objazdów do obwodu niż
/// długa, więc jedno `k` musi obsłużyć oba końce zakresu.
const _defaultDistancesKm = <int>[80, 150, 250];

/// Domyślna siatka współczynników. Dolną granicę da się zejść niżej
/// (`--k-min`): pierwszy pomiar na świętokrzyskim pokazał przestrzał już
/// przy 0.50, więc założenie „poniżej 0.50 pętla wraca tą samą drogą” trzeba
/// było sprawdzić, a nie przyjąć — stąd kolumna powtórek w tabeli.
const _kMin = 0.50;
const _kMax = 0.90;
const _kStep = 0.05;

/// Stały seed: warianty mają być te same dla każdego `k`, inaczej mierzylibyśmy
/// losowanie kotwic zamiast promienia.
const _seed = 20240601;

class _Transport implements HttpTransport {
  /// Hojniej niż w aplikacji: kalibracja liczy setki tras pod rząd i pojedynczy
  /// wolny przelicz nie ma powodu wywalać całego przebiegu.
  static const timeout = Duration(seconds: 60);

  final HttpClient _client = HttpClient();

  @override
  Future<HttpReply> get(Uri url, {Map<String, String>? headers}) async {
    final request = await _client.getUrl(url).timeout(timeout);
    headers?.forEach(request.headers.set);
    final response = await request.close().timeout(timeout);
    return HttpReply(response.statusCode, await response.transform(utf8.decoder).join());
  }

  @override
  Future<HttpReply> post(Uri url, String body, {Map<String, String>? headers}) async {
    final request = await _client.postUrl(url).timeout(timeout);
    headers?.forEach(request.headers.set);
    request.write(body);
    final response = await request.close().timeout(timeout);
    return HttpReply(response.statusCode, await response.transform(utf8.decoder).join());
  }

  void close() => _client.close(force: true);
}

/// Jeden pomiar. Trzymamy też dystans zmierzony, bo znak odchyłki mówi, czy
/// `k` jest za małe (trasy krótsze od celu) czy za duże — sama wartość
/// bezwzględna tego nie pokaże.
class _Sample {
  const _Sample({
    required this.k,
    required this.start,
    required this.targetM,
    required this.actualM,
    required this.repeatShare,
  });

  final double k;
  final String start;
  final int targetM;
  final double actualM;

  /// Kara za ciasną pętlę: przy małym `k` dystans się zgadza, bo trasa
  /// jedzie tam i z powrotem tą samą drogą. Bez tej kolumny kalibracja
  /// nagrodziłaby właśnie to.
  final double repeatShare;

  double get deviation => (actualM - targetM).abs() / targetM;
  double get signed => (actualM - targetM) / targetM;
}

double _percentile(List<double> sorted, double p) {
  if (sorted.isEmpty) return double.nan;
  if (sorted.length == 1) return sorted.first;
  final pos = (sorted.length - 1) * p;
  final low = pos.floor();
  final high = pos.ceil();
  if (low == high) return sorted[low];
  return sorted[low] + (sorted[high] - sorted[low]) * (pos - low);
}

List<(String, LatLng)> _readStarts(String path) {
  final out = <(String, LatLng)>[];
  for (final line in File(path).readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final parts = trimmed.split(',');
    if (parts.length < 3) {
      throw FormatException('$path: oczekiwano "nazwa,lat,lon", jest "$trimmed"');
    }
    out.add((
      parts[0].trim(),
      LatLng(double.parse(parts[1].trim()), double.parse(parts[2].trim())),
    ));
  }
  if (out.isEmpty) throw FormatException('$path: ani jednego startu');
  return out;
}

String? _option(List<String> args, String name) {
  final i = args.indexOf('--$name');
  if (i < 0) return null;
  if (i + 1 >= args.length) throw FormatException('--$name bez wartości');
  return args[i + 1];
}

Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(
      'Kalibracja circleFactor generatora pętli.\n\n'
      'Użycie: dart run tool/calibrate_loop.dart --instance <url> [opcje]\n\n'
      '  --instance <url>   adres instancji (wymagane)\n'
      '  --profile <id>     profil, domyślnie curvy\n'
      '  --starts <plik>    CSV "nazwa,lat,lon"; bez tego wbudowana szóstka\n'
      '  --distances <lista> kilometry po przecinku, domyślnie 80,150,250\n'
      '  --candidates <n>   wariantów na pomiar, domyślnie 8 (produkcja: 16)\n'
      '  --k-min <x> --k-max <x>  zakres siatki k, domyślnie 0.50..0.90\n'
      '  --snap <m>         stały promień snapowania w metrach (np. 15000,\n'
      '                     jak do fazy 6); domyślnie skalowany jak w produkcji\n'
      '  --csv <plik>       zapis surowych pomiarów\n',
    );
    return;
  }

  final instance = _option(args, 'instance');
  if (instance == null) {
    stderr.writeln('Brakuje --instance. Zobacz --help.');
    exitCode = 2;
    return;
  }

  final baseUrl = Uri.parse(instance);
  final profileId = _option(args, 'profile') ?? 'curvy';
  final starts = switch (_option(args, 'starts')) {
    final path? => _readStarts(path),
    _ => _defaultStarts,
  };
  final distancesKm = switch (_option(args, 'distances')) {
    final list? => [for (final s in list.split(',')) int.parse(s.trim())],
    _ => _defaultDistancesKm,
  };
  // Mniej wariantów niż w produkcji: kalibracja liczy iloczyn siatki, więc
  // 16 kandydatów zamieniłoby przebieg w godziny. Promienia to nie zmienia —
  // mierzymy najlepszy wariant, a nie ich rozrzut.
  final candidateCount = int.parse(_option(args, 'candidates') ?? '8');

  final profileFile = File('../../profiles/$profileId.json');
  if (!profileFile.existsSync()) {
    stderr.writeln('Nie ma ${profileFile.path} — odpal skrypt z packages/moto_core.');
    exitCode = 2;
    return;
  }
  final profile = RouteProfile.fromJsonString(profileId, profileFile.readAsStringSync());

  final transport = _Transport();
  final routing = RemoteGraphHopper(baseUrl: baseUrl, transport: transport);
  final corridors = HttpCorridorSource(
    endpoint: baseUrl.resolve('/corridors'),
    transport: transport,
  );

  final kMin = double.parse(_option(args, 'k-min') ?? '$_kMin');
  final kMax = double.parse(_option(args, 'k-max') ?? '$_kMax');
  final snapOption = _option(args, 'snap');

  final ks = <double>[];
  for (var k = kMin; k <= kMax + 1e-9; k += _kStep) {
    ks.add(double.parse(k.toStringAsFixed(2)));
  }

  final total = ks.length * starts.length * distancesKm.length;
  stdout.writeln(
    'Kalibracja: ${ks.length} wartości k × ${starts.length} startów × '
    '${distancesKm.length} dystansów = $total pomiarów, '
    '$candidateCount wariantów każdy. Profil: $profileId. '
    'Snap: ${snapOption ?? 'skalowany'}.',
  );

  final samples = <_Sample>[];
  final failures = <String>[];
  var done = 0;

  for (final k in ks) {
    for (final (name, start) in starts) {
      for (final km in distancesKm) {
        final targetM = km * 1000;
        final planner = LoopPlanner(
          routing: routing,
          corridors: corridors,
          circleFactor: k,
          candidateCount: candidateCount,
          snapRadiusM: switch (snapOption) {
            null || 'auto' => null,
            final m => double.parse(m),
          },
        );
        done++;
        stdout.write('\r[$done/$total] k=$k $name ${km}km        ');
        try {
          final results = await planner.plan(
            start: start,
            distanceM: targetM,
            profile: profile,
            seed: _seed,
          );
          if (results.isEmpty) {
            failures.add('k=$k $name ${km}km: zero wariantów');
            continue;
          }
          samples.add(_Sample(
            k: k,
            start: name,
            targetM: targetM,
            actualM: results.first.route.distanceM,
            repeatShare: results.first.score.repeatShare,
          ));
        } on Object catch (e) {
          failures.add('k=$k $name ${km}km: $e');
        }
      }
    }
  }
  stdout.writeln();
  transport.close();

  if (samples.isEmpty) {
    stderr.writeln('Ani jednego pomiaru. Czy instancja odpowiada pod $baseUrl?');
    for (final f in failures.take(5)) {
      stderr.writeln('  $f');
    }
    exitCode = 1;
    return;
  }

  stdout.writeln(
      '\n     k  |  mediana  |    p90    |  śr. znak  | powtórki |  n');
  stdout.writeln(
      '  -----+-----------+-----------+------------+----------+-----');
  var best = ks.first;
  var bestMedian = double.infinity;
  for (final k in ks) {
    final forK = samples.where((s) => s.k == k).toList();
    if (forK.isEmpty) continue;
    final devs = [for (final s in forK) s.deviation]..sort();
    final median = _percentile(devs, 0.5);
    final p90 = _percentile(devs, 0.9);
    final signed =
        forK.map((s) => s.signed).reduce((a, b) => a + b) / forK.length;
    final repeats = [for (final s in forK) s.repeatShare]..sort();
    final repeatMedian = _percentile(repeats, 0.5);
    if (median < bestMedian) {
      bestMedian = median;
      best = k;
    }
    stdout.writeln(
      '  ${k.toStringAsFixed(2)} '
      '| ${(median * 100).toStringAsFixed(1).padLeft(7)}% '
      '| ${(p90 * 100).toStringAsFixed(1).padLeft(7)}% '
      '| ${(signed * 100).toStringAsFixed(1).padLeft(8)}% '
      '| ${(repeatMedian * 100).toStringAsFixed(1).padLeft(6)}% '
      '| ${forK.length.toString().padLeft(3)}',
    );
  }

  stdout.writeln(
    '\nNajniższa mediana: k = ${best.toStringAsFixed(2)} '
    '(${(bestMedian * 100).toStringAsFixed(1)}%).',
  );
  stdout.writeln(
    'Kolumna „śr. znak” mówi, w którą stronę pudłuje: minus = trasy krótsze '
    'od celu (k za małe), plus = dłuższe.',
  );

  if (failures.isNotEmpty) {
    stdout.writeln('\nNieudanych pomiarów: ${failures.length}.');
    for (final f in failures.take(10)) {
      stdout.writeln('  $f');
    }
  }

  final csvPath = _option(args, 'csv');
  if (csvPath != null) {
    final sink =
        StringBuffer('k,start,target_m,actual_m,deviation,repeat_share\n');
    for (final s in samples) {
      sink.writeln(
        '${s.k},${s.start},${s.targetM},${s.actualM.round()},'
        '${s.deviation.toStringAsFixed(4)},${s.repeatShare.toStringAsFixed(4)}',
      );
    }
    File(csvPath).writeAsStringSync(sink.toString());
    stdout.writeln('\nSurowe pomiary: $csvPath');
  }
}
