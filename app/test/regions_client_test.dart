import 'package:flutter_test/flutter_test.dart';
import 'package:moto_core/moto_core.dart' as core;
import 'package:moto_azymut/src/data/instance_config.dart';
import 'package:moto_azymut/src/data/regions_client.dart';

/// Odpowiedź `scripts/regions_index.py` przycięta do pól, których używamy.
const _body = '''
{"generated":"2026-08-11","regions":[
 {"id":"swietokrzyskie","name":"Świętokrzyskie",
  "bounds":{"min_lat":50.17974,"min_lon":19.69901,
            "max_lat":51.3482399,"max_lon":21.8758},
  "min_zoom":0,"max_zoom":14,"data_built":"2026-08-11",
  "files":[{"kind":"tiles","url":"/tiles/swietokrzyskie.pmtiles","size_bytes":72536850},
           {"kind":"curvy","url":"/tiles/curvy.pmtiles","size_bytes":4200000}],
  "total_bytes":76736850}
]}
''';

class _Transport implements core.HttpTransport {
  Uri? lastUrl;
  int status = 200;
  String body = _body;

  @override
  Future<core.HttpReply> get(Uri url, {Map<String, String> headers = const {}}) async {
    lastUrl = url;
    return core.HttpReply(status, body);
  }

  @override
  Future<core.HttpReply> post(Uri url, String body,
          {Map<String, String> headers = const {}}) async =>
      throw UnimplementedError();
}

InstanceConfig _instance({bool offlineRegions = true}) => InstanceConfig(
      baseUrl: Uri.parse('http://192.168.1.10:8080'),
      capabilities: {'offline_regions': offlineRegions},
      endpoints: const {'regions': '/regions.json'},
    );

void main() {
  late _Transport transport;
  late RegionsClient client;

  setUp(() {
    transport = _Transport();
    client = RegionsClient(transport: transport);
  });

  test('parsuje region razem z plikami i zakresem', () async {
    final regions = await client.load(_instance());

    expect(regions.length, 1);
    final listing = regions.single;
    expect(listing.region.id, 'swietokrzyskie');
    expect(listing.region.name, 'Świętokrzyskie');
    expect(listing.region.bounds.maxLon, 21.8758);
    expect(listing.region.dataBuilt, '2026-08-11');
    expect(listing.files.map((f) => f.kind), ['tiles', 'curvy']);
    expect(listing.totalBytes, 72536850 + 4200000);
  });

  test('adresy plików są względne wobec instancji', () async {
    // Ten sam plik bywa pobierany spod 192.168.x.x w domu i spod nazwy
    // domenowej z zewnątrz — instancja nie wie, jak ją widzi telefon.
    final regions = await client.load(_instance());

    expect(regions.single.files.first.url.toString(),
        'http://192.168.1.10:8080/tiles/swietokrzyskie.pmtiles');
  });

  test('instancja bez tej zdolności nie jest nawet pytana', () async {
    final regions = await client.load(_instance(offlineRegions: false));

    expect(regions, isEmpty);
    expect(transport.lastUrl, isNull);
  });

  test('błąd HTTP daje pustą listę, a nie wyjątek', () async {
    transport.status = 500;
    expect(await client.load(_instance()), isEmpty);
  });

  test('śmieci zamiast JSON-a dają pustą listę', () async {
    transport.body = '<html>404</html>';
    expect(await client.load(_instance()), isEmpty);
  });

  group('rekordy nie do użytku wypadają', () {
    Future<List<RegionListing>> parse(String body) async {
      transport.body = body;
      return client.load(_instance());
    }

    test('bez zakresu', () async {
      expect(await parse('{"regions":[{"id":"x","files":[{"url":"/a"}]}]}'), isEmpty);
    });

    test('z zdegenerowanym zakresem', () async {
      expect(
        await parse('{"regions":[{"id":"x","bounds":'
            '{"min_lat":50,"min_lon":20,"max_lat":50,"max_lon":20},'
            '"files":[{"url":"/a"}]}]}'),
        isEmpty,
      );
    });

    test('bez plików do pobrania', () async {
      expect(
        await parse('{"regions":[{"id":"x","bounds":'
            '{"min_lat":50,"min_lon":19,"max_lat":51,"max_lon":21},'
            '"files":[]}]}'),
        isEmpty,
      );
    });
  });
}
