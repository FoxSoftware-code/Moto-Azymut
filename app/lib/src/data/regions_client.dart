import 'dart:convert';

import 'package:moto_core/moto_core.dart';

import 'instance_config.dart';

/// Rodzaje plików regionu, tak jak nazywa je `scripts/regions_index.py`.
///
/// Każdy rodzaj to osobne pobranie i osobna zdolność bez zasięgu:
/// [tiles] daje mapę, [graph] trasy, [corridors] snap do krętych dróg,
/// [elevation] przewyższenia.
/// Rozdzielenie jest celowe — graf waży kilkakrotnie więcej niż reszta
/// i użytkownik ma prawo wziąć samą mapę.
abstract final class RegionKind {
  /// Mapa wektorowa (PMTiles).
  static const tiles = 'tiles';

  /// Nakładka „mapa krętości” (PMTiles).
  static const curvy = 'curvy';

  /// Kafle routingu Valhalli — jeden `.tar` z indeksem, czytany przez mmap.
  static const graph = 'graph';

  /// Baza krętych korytarzy (SQLite + R-tree) w wersji mobilnej.
  static const corridors = 'corridors';

  /// Raster wysokości terenu (`scripts/elevation_index.py`). Bez niego
  /// trasa liczy się tak samo, tylko bez przewyższeń.
  static const elevation = 'elevation';

  /// Rozszerzenie pliku na dysku. Rodzaj spoza tej mapy jest **pomijany**,
  /// a nie zapisywany pod zgadniętą nazwą: instancja nowsza od aplikacji
  /// może ogłosić rodzaj, którego ta wersja nie umie użyć.
  static const extensions = <String, String>{
    tiles: '.pmtiles',
    curvy: '.pmtiles',
    graph: '.tar',
    corridors: '.sqlite',
    elevation: '.bin',
  };

  static bool known(String kind) => extensions.containsKey(kind);
}

/// Pojedynczy plik regionu — patrz [RegionKind].
class RegionFile {
  const RegionFile({
    required this.kind,
    required this.url,
    required this.sizeBytes,
  });

  final String kind;
  final Uri url;
  final int sizeBytes;
}

/// Region z katalogu instancji (`GET /regions.json`), gotowy do pobrania.
///
/// [region] to model z rdzenia — ten sam, którym [RegionCoverage] sprawdza,
/// czy trasa mieści się w pobranych danych. Zakres bierze się z nagłówka
/// PMTiles, więc katalog nie może obiecać czegoś, czego plik nie zawiera.
class RegionListing {
  const RegionListing({required this.region, required this.files});

  final OfflineRegion region;
  final List<RegionFile> files;

  int get totalBytes {
    var sum = 0;
    for (final f in files) {
      sum += f.sizeBytes;
    }
    return sum;
  }

  /// Plik danego rodzaju albo `null`, gdy region go nie ma.
  RegionFile? fileOf(String kind) {
    for (final f in files) {
      if (f.kind == kind) return f;
    }
    return null;
  }

  bool has(String kind) => fileOf(kind) != null;

  /// Rozmiar wybranych rodzajów. Ekran regionów pokazuje rozbicie, bo
  /// „420 MB” i „420 MB mapy + 180 MB routingu” to dwie różne decyzje.
  int bytesOf(Set<String> kinds) {
    var sum = 0;
    for (final f in files) {
      if (kinds.contains(f.kind)) sum += f.sizeBytes;
    }
    return sum;
  }

  /// Rodzaje, które ta wersja aplikacji umie pobrać, w kolejności z katalogu.
  List<String> get kinds => [for (final f in files) f.kind];
}

/// Katalog regionów instancji.
class RegionsClient {
  const RegionsClient({required this.transport});

  final HttpTransport transport;

  /// Zwraca pustą listę, gdy instancja nie deklaruje zdolności
  /// `offline_regions` albo katalog jest nieczytelny. Brak regionów to
  /// normalny stan instancji, nie awaria aplikacji.
  Future<List<RegionListing>> load(InstanceConfig instance) async {
    if (!instance.can('offline_regions')) return const [];
    final url = instance.endpointUri('regions');
    if (url == null) return const [];
    try {
      final reply = await transport.get(url);
      if (!reply.ok) return const [];
      return parse(reply.body, base: instance.baseUrl);
    } on Object catch (_) {
      return const [];
    }
  }

  /// Wystawione osobno, żeby dało się testować bez sieci.
  ///
  /// URL-e w katalogu są względne (`/tiles/x.pmtiles`), bo instancja nie
  /// wie, pod jakim adresem widzi ją telefon — ten sam plik bywa pobierany
  /// spod `192.168.x.x` w domu i spod nazwy domenowej z zewnątrz.
  static List<RegionListing> parse(String body, {required Uri base}) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) return const [];
    final items = decoded['regions'];
    if (items is! List) return const [];

    final out = <RegionListing>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final id = raw['id'] as String?;
      final bounds = _bounds(raw['bounds']);
      if (id == null || bounds == null) continue;

      final files = <RegionFile>[];
      final rawFiles = raw['files'];
      if (rawFiles is List) {
        for (final f in rawFiles) {
          if (f is! Map) continue;
          final url = f['url'] as String?;
          final kind = f['kind'] as String?;
          if (url == null || kind == null) continue;
          // Rodzaj, którego ta wersja nie zna, wypada tutaj — nie ma dla
          // niego rozszerzenia pliku, a zgadywanie zapisałoby graf jako
          // kafle. Instancja bywa nowsza od aplikacji.
          if (!RegionKind.known(kind)) continue;
          files.add(RegionFile(
            kind: kind,
            url: base.resolve(url),
            sizeBytes: (f['size_bytes'] as num?)?.toInt() ?? 0,
          ));
        }
      }
      // Region bez plików nie jest do pobrania — nie ma po co go pokazywać.
      if (files.isEmpty) continue;

      out.add(RegionListing(
        region: OfflineRegion(
          id: id,
          name: raw['name'] as String? ?? id,
          bounds: bounds,
          sizeBytes: (raw['total_bytes'] as num?)?.toInt(),
          dataBuilt: raw['data_built'] as String?,
        ),
        files: files,
      ));
    }
    return out;
  }

  static BBox? _bounds(Object? raw) {
    if (raw is! Map) return null;
    final minLat = (raw['min_lat'] as num?)?.toDouble();
    final minLon = (raw['min_lon'] as num?)?.toDouble();
    final maxLat = (raw['max_lat'] as num?)?.toDouble();
    final maxLon = (raw['max_lon'] as num?)?.toDouble();
    if (minLat == null || minLon == null || maxLat == null || maxLon == null) {
      return null;
    }
    if (minLat >= maxLat || minLon >= maxLon) return null;
    return BBox(minLat, minLon, maxLat, maxLon);
  }
}
