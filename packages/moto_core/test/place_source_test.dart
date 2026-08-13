import 'package:moto_core/moto_core.dart';
import 'package:test/test.dart';

/// Odpowiedź w kształcie, jaki naprawdę zwraca `geocode_server.py`.
const _odpowiedz = '''
{"type":"FeatureCollection","features":[
 {"type":"Feature","geometry":{"type":"Point","coordinates":[20.63,50.87]},
  "properties":{"name":"Kielce","city":null,"osm_value":"city","rank":0,
                "population":194852}},
 {"type":"Feature","geometry":{"type":"Point","coordinates":[20.71,50.85]},
  "properties":{"name":"Domaszowice","city":null,"osm_value":"village",
                "rank":2,"population":null}}
],"attribution":"© OpenStreetMap contributors, ODbL"}
''';

class _Transport implements HttpTransport {
  _Transport(this.status, this.body);
  final int status;
  final String body;
  Uri? asked;

  @override
  Future<HttpReply> get(Uri url, {Map<String, String> headers = const {}}) async {
    asked = url;
    return HttpReply(status, body);
  }

  @override
  Future<HttpReply> post(Uri url, String body,
          {Map<String, String> headers = const {}}) async =>
      throw UnimplementedError();
}

void main() {
  group('HttpPlaceSource', () {
    test('czyta nazwy, wagi i ludność', () {
      final out = HttpPlaceSource.parse(_odpowiedz);
      expect(out, hasLength(2));
      expect(out.first.name, 'Kielce');
      expect(out.first.rank, 0);
      expect(out.first.population, 194852);
      expect(out.last.name, 'Domaszowice');
      expect(out.last.rank, 2);
      expect(out.last.population, isNull);
    });

    test('pyta o /near z promieniem i progiem wagi', () async {
      final t = _Transport(200, _odpowiedz);
      await HttpPlaceSource(
        endpoint: Uri.parse('http://instancja.test/geocode'),
        transport: t,
      ).near(const LatLng(50.87, 20.63), 15000, limit: 5, maxRank: 2);

      expect(t.asked!.path, '/geocode/near');
      expect(t.asked!.queryParameters['radius'], '15000');
      expect(t.asked!.queryParameters['max_rank'], '2');
      expect(t.asked!.queryParameters['limit'], '5');
    });

    /// Instancja na gołym Photonie nie ma tego zapytania. To nie jest awaria
    /// — to znaczy „ten tryb pętli tu nie działa”, a reszta aplikacji ma
    /// chodzić dalej.
    test('404 znaczy brak funkcji, a nie błąd', () async {
      final out = await HttpPlaceSource(
        endpoint: Uri.parse('http://instancja.test/geocode'),
        transport: _Transport(404, 'nie ma'),
      ).near(const LatLng(50, 20), 15000);
      expect(out, isEmpty);
    });

    test('prawdziwy błąd serwera nadal jest błędem', () {
      expect(
        () => HttpPlaceSource(
          endpoint: Uri.parse('http://instancja.test/geocode'),
          transport: _Transport(500, 'bum'),
        ).near(const LatLng(50, 20), 15000),
        throwsA(isA<RoutingException>()),
      );
    });

    test('ucięta odpowiedź nie wywraca planowania', () {
      expect(HttpPlaceSource.parse('{"features":[{"type":'), isEmpty);
    });
  });
}
