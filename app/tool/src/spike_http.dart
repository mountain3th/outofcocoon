// Direct HTTP client for the spike. Always uses DIRECT connections so local
// tests never accidentally go through a local 1080 proxy.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

class DirectHttp {
  DirectHttp({this.timeout = const Duration(seconds: 30)}) {
    _client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 5)
      ..autoUncompress = true
      ..findProxy = ((Uri uri) => 'DIRECT');
  }

  final Duration timeout;
  late final HttpClient _client;

  Future<SpikeHttpResponse> request(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final req = await _client.openUrl(method, uri).timeout(timeout);
    req.followRedirects = true;
    req.maxRedirects = 5;
    headers.forEach((key, value) {
      req.headers.set(key, value);
    });
    if (body != null) {
      final bytes = utf8.encode(body);
      req.headers.set(HttpHeaders.contentLengthHeader, bytes.length);
      req.add(bytes);
    } else if (method != 'GET' && method != 'HEAD') {
      req.headers.set(HttpHeaders.contentLengthHeader, 0);
    }

    final resp = await req.close().timeout(timeout);
    final chunks = <int>[];
    await for (final chunk in resp.timeout(timeout)) {
      chunks.addAll(chunk);
    }
    final text = utf8.decode(chunks, allowMalformed: true);
    final headerMap = <String, String>{};
    resp.headers.forEach((name, values) {
      headerMap[name.toLowerCase()] = values.join(', ');
    });
    final setCookies =
        resp.headers[HttpHeaders.setCookieHeader] ?? const <String>[];
    return SpikeHttpResponse(
      status: resp.statusCode,
      body: text,
      headers: headerMap,
      setCookies: List<String>.from(setCookies),
      finalUri: resp.redirects.isNotEmpty ? resp.redirects.last.location : uri,
    );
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

  void close() => _client.close(force: true);
}

/// Extract a cookie value from a raw `Cookie` header or `.env` value.
/// Never log the returned value.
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
