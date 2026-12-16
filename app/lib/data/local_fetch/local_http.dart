import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class SpikeHttpResponse {
  SpikeHttpResponse({
    required this.status,
    required this.body,
    required this.headers,
    required this.setCookies,
    required this.finalUri,
  });

  final int status;
  final String body;
  final Map<String, String> headers;
  final List<String> setCookies;
  final Uri finalUri;
}

/// Small HTTP wrapper used by the local scrapers. It uses `package:http` so
/// the data layer stays web-safe; local scraping itself is only enabled on
/// native platforms (Flutter Web is blocked by CORS).
class DirectHttp {
  DirectHttp({this.timeout = const Duration(seconds: 30), http.Client? client})
    : _client = client ?? http.Client();

  final Duration timeout;
  final http.Client _client;

  Future<SpikeHttpResponse> request(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    late http.Response response;
    switch (method) {
      case 'GET':
        response = await _client.get(uri, headers: headers).timeout(timeout);
        break;
      case 'POST':
        response = await _client
            .post(uri, headers: headers, body: body)
            .timeout(timeout);
        break;
      default:
        response = await _client
            .send(http.Request(method, uri)..headers.addAll(headers))
            .then(http.Response.fromStream)
            .timeout(timeout);
    }
    final headerMap = <String, String>{};
    response.headers.forEach((key, value) {
      headerMap[key.toLowerCase()] = value;
    });
    final setCookie = response.headers['set-cookie'];
    return SpikeHttpResponse(
      status: response.statusCode,
      body: utf8.decode(response.bodyBytes, allowMalformed: true),
      headers: headerMap,
      setCookies: setCookie == null ? const [] : [setCookie],
      finalUri: uri,
    );
  }

  Future<http.StreamedResponse> sendRaw(http.BaseRequest request) {
    return _client.send(request);
  }

  Future<SpikeHttpResponse> get(
    String url, {
    Map<String, String> headers = const {},
  }) => request('GET', Uri.parse(url), headers: headers);

  Future<SpikeHttpResponse> post(
    String url, {
    Map<String, String> headers = const {},
    String? body,
  }) => request('POST', Uri.parse(url), headers: headers, body: body);

  void close() => _client.close();
}

Map<String, String> parseCookiePairs(String raw) {
  final out = <String, String>{};
  for (final part in raw.split(';')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final idx = trimmed.indexOf('=');
    if (idx <= 0) continue;
    final name = trimmed.substring(0, idx).trim();
    final value = trimmed.substring(idx + 1).trim();
    if (name.isNotEmpty) out[name] = value;
  }
  return out;
}

String? cookieValueFromSetCookie(List<String> setCookies, String name) {
  final re = RegExp('(?:^|;\\s*)${RegExp.escape(name)}=([^;]+)');
  for (final raw in setCookies) {
    final m = re.firstMatch(raw);
    if (m != null) return m.group(1);
  }
  return null;
}
