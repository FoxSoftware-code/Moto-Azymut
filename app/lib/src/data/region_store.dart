import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:moto_core/moto_core.dart';

import 'regions_client.dart';

/// Odpowiedź serwera na żądanie pobrania pliku — tyle, ile potrzebuje
/// [RegionStore]. Własny, wąski kontrakt zamiast `package:http` wprost,
/// żeby testy mogły podstawić strumień bez sieci i bez plików tymczasowych
/// w cudzych katalogach.
class DownloadResponse {
  const DownloadResponse({
    required this.statusCode,
    required this.stream,
    this.contentLength,
  });

  final int statusCode;
  final Stream<List<int>> stream;

  /// Długość **tej odpowiedzi**, a nie całego pliku: przy wznawianiu
  /// serwer odsyła 206 i tylko brakujący ogon.
  final int? contentLength;

  bool get ok => statusCode >= 200 && statusCode < 300;
  bool get isPartial => statusCode == 206;
}

abstract class FileDownloader {
  /// [offset] > 0 prosi o `Range: bytes=offset-`.
  Future<DownloadResponse> get(Uri url, {int offset = 0});

  void close();
}

/// Pobieranie po HTTP. Caddy serwuje kafle z obsługą Range, więc przerwane
/// 2 GB da się dociągnąć, a nie trzeba zaczynać od zera.
class HttpFileDownloader implements FileDownloader {
  HttpFileDownloader([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<DownloadResponse> get(Uri url, {int offset = 0}) async {
    final request = http.Request('GET', url);
    if (offset > 0) request.headers['Range'] = 'bytes=$offset-';
    final reply = await _client.send(request);
    return DownloadResponse(
      statusCode: reply.statusCode,
      stream: reply.stream,
      contentLength: reply.contentLength,
    );
  }

  @override
  void close() => _client.close();
}

/// Region pobrany na telefon.
class InstalledRegion {
  const InstalledRegion({
    required this.region,
    required this.paths,
    required this.bytes,
  });

  final OfflineRegion region;

  /// Rodzaj (patrz [RegionKind]) → ścieżka pliku na urządzeniu.
  ///
  /// Mapa bywa **niepełna** i to jest poprawny stan: użytkownik mógł wziąć
  /// samą mapę bez grafu routingu, który waży kilkakrotnie więcej.
  final Map<String, String> paths;
  final int bytes;

  String? get tilesPath => paths[RegionKind.tiles];
  String? get curvyPath => paths[RegionKind.curvy];

  /// Kafle routingu Valhalli. `null` = ten region **nie policzy trasy**
  /// bez zasięgu, choćby miał mapę.
  String? get graphPath => paths[RegionKind.graph];

  /// Baza krętych korytarzy na urządzeniu.
  String? get corridorsPath => paths[RegionKind.corridors];

  bool has(String kind) => paths.containsKey(kind);
}

/// Postęp pobierania. `total` bywa `null`, gdy serwer nie poda długości —
/// wtedy UI pokazuje kręciołek zamiast paska, zamiast zmyślać procenty.
class DownloadProgress {
  const DownloadProgress({
    required this.regionId,
    required this.received,
    this.total,
  });

  final String regionId;
  final int received;
  final int? total;

  double? get fraction =>
      (total == null || total! <= 0) ? null : (received / total!).clamp(0.0, 1.0);
}

/// Regiony pobrane na telefon: pobieranie, wznawianie, kasowanie.
///
/// Region składa się z **osobno pobieranych rodzajów** ([RegionKind]):
/// mapa, nakładka krętości, kafle routingu, baza korytarzy. Co z tego jest
/// na dysku, decyduje o tym, co działa bez zasięgu — i dlatego
/// [coverageFor] pyta o rodzaj, a nie o sam fakt pobrania regionu.
class RegionStore extends ChangeNotifier {
  RegionStore({
    required this.directory,
    FileDownloader? downloader,
  }) : _downloader = downloader ?? HttpFileDownloader();

  /// Katalog na dane offline. Wstrzykiwany, żeby testy nie sięgały po
  /// `path_provider` (kanał platformy nie istnieje w teście jednostkowym).
  final Directory directory;
  final FileDownloader _downloader;

  static const _manifest = 'installed.json';

  final Map<String, InstalledRegion> _installed = {};
  List<InstalledRegion> get installed => _installed.values.toList();

  /// Regiony w postaci, jakiej oczekuje [RegionCoverage] z rdzenia.
  ///
  /// Uwaga: to jest pokrycie **mapą**. Do pytania „czy tu policzę trasę bez
  /// zasięgu” służy [coverageFor] z rodzajem [RegionKind.graph].
  List<OfflineRegion> get coverage =>
      [for (final r in _installed.values) r.region];

  /// Pokrycie regionami, które mają pobrany plik danego rodzaju.
  ///
  /// Rozdzielenie nie jest kosmetyczne: region z samą mapą zgłaszałby przez
  /// [coverage] pokrycie, na podstawie którego wybór silnika sięgnąłby po
  /// routing offline, którego na dysku nie ma.
  List<OfflineRegion> coverageFor(String kind) => [
        for (final r in _installed.values)
          if (r.has(kind)) r.region,
      ];

  /// Czy którykolwiek pobrany region liczy trasy bez zasięgu.
  bool get hasOfflineRouting => coverageFor(RegionKind.graph).isNotEmpty;

  DownloadProgress? _progress;
  DownloadProgress? get progress => _progress;

  RegionError? _error;

  /// Powód ostatniej porażki, bez tekstu — zdanie składa warstwa `text/`.
  RegionError? get error => _error;

  bool _cancelled = false;
  bool get busy => _progress != null;

  /// Wczytuje spis pobranych regionów. Wpisy wskazujące na nieistniejące
  /// pliki wypadają — użytkownik mógł wyczyścić dane aplikacji z systemu,
  /// a wtedy „pobrany region” bez pliku kłamałby o pokryciu trasy.
  Future<void> load() async {
    _installed.clear();
    final file = File('${directory.path}/$_manifest');
    if (!await file.exists()) {
      notifyListeners();
      return;
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map && decoded['regions'] is List) {
        for (final raw in decoded['regions'] as List) {
          final entry = _entryFromJson(raw);
          if (entry == null) continue;
          final complete = entry.paths.isNotEmpty &&
              entry.paths.values.every((p) => File(p).existsSync());
          if (complete) _installed[entry.region.id] = entry;
        }
      }
    } on Object catch (_) {
      // Uszkodzony spis to nie powód, żeby aplikacja nie wstała.
      // Gorszy przypadek: pliki są, a spis nie — użytkownik pobierze raz jeszcze.
    }
    notifyListeners();
  }

  /// Pobiera pliki regionu. [kinds] zawęża do wybranych rodzajów
  /// ([RegionKind]); `null` bierze wszystko, co katalog wystawia.
  ///
  /// Rodzaje **dokładają się** do tego, co już jest na dysku: dobranie
  /// samego grafu do pobranej wcześniej mapy nie kasuje mapy. Zwraca
  /// `false`, gdy się nie udało albo pobieranie anulowano; powód siedzi
  /// w [error].
  Future<bool> download(RegionListing listing, {Set<String>? kinds}) async {
    if (busy) return false;
    final wanted = [
      for (final f in listing.files)
        if (kinds == null || kinds.contains(f.kind)) f,
    ];
    if (wanted.isEmpty) {
      _error = const RegionError(RegionErrorKind.nothingToDownload);
      notifyListeners();
      return false;
    }

    _cancelled = false;
    _error = null;
    var total = 0;
    for (final f in wanted) {
      total += f.sizeBytes;
    }
    var receivedBefore = 0;
    _progress = DownloadProgress(
      regionId: listing.region.id,
      received: 0,
      total: total > 0 ? total : null,
    );
    notifyListeners();

    // Start od tego, co już leży na dysku — pobieranie podzbioru nie może
    // zgubić rodzajów wziętych wcześniej.
    final existing = _installed[listing.region.id];
    final paths = <String, String>{...?existing?.paths};
    var bytes = existing?.bytes ?? 0;

    try {
      final dir = Directory('${directory.path}/${listing.region.id}');
      await dir.create(recursive: true);

      for (final file in wanted) {
        final target = File('${dir.path}/${file.kind}${_extensionOf(file.kind)}');
        // Powtórne pobranie tego samego rodzaju zastępuje starą wersję,
        // więc jego bajty nie mogą się doliczyć drugi raz.
        if (paths.containsKey(file.kind) && await target.exists()) {
          bytes -= await target.length();
        }
        await _fetch(
          file: file,
          target: target,
          regionId: listing.region.id,
          total: total > 0 ? total : null,
          receivedBefore: receivedBefore,
        );
        if (_cancelled) {
          _error = const RegionError(RegionErrorKind.interrupted);
          return false;
        }
        await _verify(kind: file.kind, target: target);
        final length = await target.length();
        receivedBefore += length;
        bytes += length;
        paths[file.kind] = target.path;
      }

      _installed[listing.region.id] = InstalledRegion(
        region: listing.region,
        paths: paths,
        bytes: bytes,
      );
      await _saveManifest();
      return true;
    } on Object catch (e) {
      _error = RegionError(RegionErrorKind.failed, e);
      return false;
    } finally {
      _progress = null;
      notifyListeners();
    }
  }

  /// Rozszerzenie pliku dla rodzaju. Rodzaje spoza [RegionKind.extensions]
  /// odsiewa już `RegionsClient.parse`, więc tutaj to tylko asekuracja.
  static String _extensionOf(String kind) =>
      RegionKind.extensions[kind] ?? '.bin';

  /// Sprawdzenie nagłówka pobranego pliku.
  ///
  /// Zgodny rozmiar to za mało: serwer bywa źle skonfigurowany i oddaje
  /// stronę błędu, a przerwane pobieranie potrafi się skleić z inną wersją
  /// pliku. Uszkodzony graf ma paść tutaj, a nie przy pierwszej próbie
  /// policzenia trasy bez zasięgu.
  ///
  /// Kafle map zostają bez kontroli świadomie — czyta je
  /// `vector_map_tiles_pmtiles`, który sam mówi o złym pliku, a brak tła
  /// mapy jest widoczny od razu i niczego nie psuje po cichu.
  Future<void> _verify({required String kind, required File target}) async {
    switch (kind) {
      case RegionKind.graph:
        // Nagłówek tara: pole `magic` to bajty 257..261 („ustar”).
        if (await target.length() < 512) {
          throw const FileSystemException('kafle routingu są za krótkie');
        }
        await _expectMagic(target, at: 257, magic: 'ustar',
            what: 'kafle routingu nie są archiwum tar');
      case RegionKind.corridors:
        // Sam nagłówek pliku. Czy baza ma tabele i R-tree, sprawdza dopiero
        // SqliteCorridorSource — tutaj nie chcemy ciągnąć sqlite3.
        await _expectMagic(target, at: 0, magic: 'SQLite format 3',
            what: 'baza korytarzy nie jest plikiem SQLite');
      case RegionKind.elevation:
        // Magic rastra wysokości. Reszta nagłówka (zakres, wymiary) idzie
        // przez RasterElevationSource.parse, które oddaje `null` zamiast
        // rzucać — tu chodzi tylko o złapanie obciętego pobrania.
        await _expectMagic(target, at: 0, magic: 'MOTOELEV',
            what: 'raster wysokości nie jest tym plikiem');
    }
  }

  static Future<void> _expectMagic(
    File target, {
    required int at,
    required String magic,
    required String what,
  }) async {
    final handle = await target.open();
    try {
      if (at > 0) await handle.setPosition(at);
      final head = await handle.read(magic.length);
      if (String.fromCharCodes(head) != magic) {
        throw FileSystemException(what, target.path);
      }
    } finally {
      await handle.close();
    }
  }

  /// Pobranie jednego pliku z wznowieniem. Plik rośnie jako `*.part`
  /// i dopiero kompletny jedzie na miejsce docelowe — inaczej przerwane
  /// pobieranie zostawiłoby ucięte kafle wyglądające na gotowe.
  Future<void> _fetch({
    required RegionFile file,
    required File target,
    required String regionId,
    required int? total,
    required int receivedBefore,
  }) async {
    final part = File('${target.path}.part');
    var offset = await part.exists() ? await part.length() : 0;
    // Ogon dłuższy niż cały plik znaczy, że po drugiej stronie zmieniły
    // się dane. Zaczynamy od zera zamiast sklejać dwie różne wersje.
    if (file.sizeBytes > 0 && offset >= file.sizeBytes) {
      await part.delete();
      offset = 0;
    }

    var reply = await _downloader.get(file.url, offset: offset);
    if (offset > 0 && !reply.isPartial) {
      // Serwer zignorował Range (albo plik się zmienił) — zaczynamy od nowa.
      if (await part.exists()) await part.delete();
      offset = 0;
      if (!reply.ok) reply = await _downloader.get(file.url);
    }
    if (!reply.ok) {
      throw HttpException('serwer odpowiedział ${reply.statusCode}', uri: file.url);
    }

    final sink = part.openWrite(mode: offset > 0 ? FileMode.append : FileMode.write);
    var received = offset;
    try {
      await for (final chunk in reply.stream) {
        if (_cancelled) break;
        sink.add(chunk);
        received += chunk.length;
        _progress = DownloadProgress(
          regionId: regionId,
          received: receivedBefore + received,
          total: total,
        );
        notifyListeners();
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    if (_cancelled) return;

    if (file.sizeBytes > 0 && await part.length() != file.sizeBytes) {
      throw const FileSystemException(
          'pobrany plik ma inny rozmiar niż zapowiadał katalog');
    }
    if (await target.exists()) await target.delete();
    await part.rename(target.path);
  }

  /// Przerywa pobieranie. Kawałek zostaje na dysku — „Wznów” dociągnie
  /// resztę zamiast zaczynać 2 GB od nowa.
  void cancel() {
    if (!busy) return;
    _cancelled = true;
  }

  Future<void> remove(String regionId) async {
    _installed.remove(regionId);
    final dir = Directory('${directory.path}/$regionId');
    if (await dir.exists()) await dir.delete(recursive: true);
    await _saveManifest();
    notifyListeners();
  }

  bool isInstalled(String regionId) => _installed.containsKey(regionId);

  InstalledRegion? operator [](String regionId) => _installed[regionId];

  Future<void> _saveManifest() async {
    await directory.create(recursive: true);
    final file = File('${directory.path}/$_manifest');
    await file.writeAsString(jsonEncode({
      'regions': [
        for (final entry in _installed.values)
          {
            'id': entry.region.id,
            'name': entry.region.name,
            'bounds': {
              'min_lat': entry.region.bounds.minLat,
              'min_lon': entry.region.bounds.minLon,
              'max_lat': entry.region.bounds.maxLat,
              'max_lon': entry.region.bounds.maxLon,
            },
            'data_built': entry.region.dataBuilt,
            'bytes': entry.bytes,
            'paths': entry.paths,
          },
      ],
    }));
  }

  static InstalledRegion? _entryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'] as String?;
    final bounds = raw['bounds'];
    if (id == null || bounds is! Map) return null;
    final minLat = (bounds['min_lat'] as num?)?.toDouble();
    final minLon = (bounds['min_lon'] as num?)?.toDouble();
    final maxLat = (bounds['max_lat'] as num?)?.toDouble();
    final maxLon = (bounds['max_lon'] as num?)?.toDouble();
    if (minLat == null || minLon == null || maxLat == null || maxLon == null) {
      return null;
    }
    final paths = <String, String>{
      if (raw['paths'] is Map)
        for (final e in (raw['paths'] as Map).entries) '${e.key}': '${e.value}',
    };
    return InstalledRegion(
      region: OfflineRegion(
        id: id,
        name: raw['name'] as String? ?? id,
        bounds: BBox(minLat, minLon, maxLat, maxLon),
        sizeBytes: (raw['bytes'] as num?)?.toInt(),
        dataBuilt: raw['data_built'] as String?,
      ),
      paths: paths,
      bytes: (raw['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  void dispose() {
    _downloader.close();
    super.dispose();
  }
}

/// Rodzaj porażki przy pobieraniu regionu.
enum RegionErrorKind { nothingToDownload, interrupted, failed }

/// Porażka przy pobieraniu regionu. [detail] to wyjątek przy
/// [RegionErrorKind.failed] — jedyny ślad po tym, co naprawdę poszło źle.
class RegionError {
  const RegionError(this.kind, [this.detail]);

  final RegionErrorKind kind;
  final Object? detail;
}
