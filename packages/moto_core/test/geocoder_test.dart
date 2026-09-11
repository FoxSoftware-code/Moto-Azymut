import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Odpowiedź Photona przycięta do pól, których używamy.
const _body = '''
{"type":"FeatureCollection","features":[
 {"type":"Feature","geometry":{"type":"Point","coordinates":[20.6286,50.8661]},
  "properties":{"name":"Kielce","osm_key":"place","osm_value":"city",
                "city":"Kielce","state":"świętokrzyskie","country":"Polska"}},
 {"type":"Feature","geometry":{"type":"Point","coordinates":[20.63,50.87]},
  "properties":{"street":"Sienkiewicza","housenumber":"12","city":"Kielce",
                "state":"świętokrzyskie","country":"Polska","osm_value":"house"}},
 {"type":"Feature","geometry":null,"properties":{"name":"Bez geometrii"}}
]}
''';

class _Transport implements HttpTransport {
  Uri? lastUrl;
  int status = 200;
  String body = _body;

  @override
  Future<HttpReply> get(Uri url, {Map<String, String> headers = const {}}) async {
    lastUrl = url;
    return HttpReply(status, body);
  }

  @override
  Future<HttpReply> post(Uri url, String body,
          {Map<String, String> headers = const {}}) async =>
      throw UnimplementedError();
}

void main() {
  late _Transport transport;
  late PhotonGeocoder geocoder;

  setUp(() {
    transport = _Transport();
    geocoder = PhotonGeocoder(
      endpoint: Uri.parse('http://instancja.test/geocode'),
      transport: transport,
    );
  });

  test('nazwane miejsce dostaje nazwę i kontekst', () async {
    final places = await geocoder.search('Kielce');
    expect(places.first.label, 'Kielce');
    expect(places.first.detail, contains('świętokrzyskie'));
    expect(places.first.position.lat, 50.8661);
    expect(places.first.kind, 'city');
  });

  test('adres bez nazwy składa się z ulicy i numeru', () async {
    final places = await geocoder.search('Sienkiewicza 12');
    expect(places[1].label, 'Sienkiewicza 12');
    expect(places[1].detail, 'Kielce, świętokrzyskie, Polska');
  });

  test('adres z geokodera instancji jest gotową etykietą', () async {
    // `geocode_index.py --addresses` zapisuje pelna nazwe („Ulica 12"),
    // bo to po niej liczy sie ranking po stronie serwera. Klient dostaje
    // ja w `name` i nie sklada niczego sam.
    transport.body = '''
{"type":"FeatureCollection","features":[
 {"type":"Feature","geometry":{"type":"Point","coordinates":[20.6301,50.8701]},
  "properties":{"name":"Henryka Sienkiewicza 12","street":null,"city":"Kielce",
                "state":"świętokrzyskie","country":"Polska",
                "osm_key":"addr:housenumber","osm_value":"12","type":"address"}}
]}
''';
    final places = await geocoder.search('sienkiewicza 12');
    expect(places.single.label, 'Henryka Sienkiewicza 12');
    expect(places.single.detail, 'Kielce, świętokrzyskie, Polska');
  });

  test('jawny name:null nie psuje etykiety ulicy', () async {
    // Geokoder instancji (scripts/geocode_server.py) wysyla `name: null`
    // wprost, a nie pomija klucz - dla drogi etykieta ma i tak wyjsc
    // z `street`.
    transport.body = '''
{"type":"FeatureCollection","features":[
 {"type":"Feature","geometry":{"type":"Point","coordinates":[20.6338,50.8692]},
  "properties":{"name":null,"street":"Henryka Sienkiewicza","city":"Kielce",
                "state":"świętokrzyskie","country":"Polska","osm_value":"pedestrian"}}
]}
''';
    final places = await geocoder.search('Sienkiewicza');
    expect(places.single.label, 'Henryka Sienkiewicza');
    expect(places.single.detail, 'Kielce, świętokrzyskie, Polska');
  });

  test('obiekt bez geometrii wypada, reszta zostaje', () async {
    final places = await geocoder.search('cokolwiek');
    expect(places.length, 2);
  });

  test('pozycja kierowcy jedzie w zapytaniu — „Nowa Wieś” bez tego nic nie mówi',
      () async {
    await geocoder.search('Nowa Wieś', near: const LatLng(50.0, 20.0));
    expect(transport.lastUrl!.queryParameters['lat'], '50.0');
    expect(transport.lastUrl!.queryParameters['lon'], '20.0');
    expect(transport.lastUrl!.queryParameters['q'], 'Nowa Wieś');
    expect(transport.lastUrl!.queryParameters['lang'], 'pl');
  });

  test('puste zapytanie nie rusza sieci', () async {
    expect(await geocoder.search('   '), isEmpty);
    expect(transport.lastUrl, isNull);
  });

  test('błąd serwera jest komunikatem, nie ciszą', () async {
    transport.status = 503;
    expect(
      () => geocoder.search('Kielce'),
      throwsA(isA<RoutingException>()),
    );
  });
}
