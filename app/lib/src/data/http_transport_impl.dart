import 'package:http/http.dart' as http;
import 'package:moto_core/moto_core.dart';

/// Jedyne miejsce w projekcie, które wie o `package:http`.
/// Rdzeń dostaje interfejs, więc testy nie ruszają sieci.
class HttpClientTransport implements HttpTransport {
  HttpClientTransport({http.Client? client, this.timeout = const Duration(seconds: 30)})
      : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  @override
  Future<HttpReply> post(Uri url, String body, {Map<String, String>? headers}) async {
    final r = await _client
        .post(url, body: body, headers: headers)
        .timeout(timeout);
    return HttpReply(r.statusCode, r.body);
  }

  @override
  Future<HttpReply> get(Uri url, {Map<String, String>? headers}) async {
    final r = await _client.get(url, headers: headers).timeout(timeout);
    return HttpReply(r.statusCode, r.body);
  }

  void close() => _client.close();
}
