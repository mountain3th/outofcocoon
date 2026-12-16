import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ReadHubApi {
  ReadHubApi({
    required String baseUrl,
    required String token,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _baseUrl = _normalizeBaseUrl(baseUrl),
       _token = token.trim(),
       _client = client ?? http.Client();

  final String _baseUrl;
  final String _token;
  final http.Client _client;
  final Duration timeout;

  static String _normalizeBaseUrl(String value) {
    final trimmed = value.trim().replaceAll(RegExp(r'/+$'), '');
    return trimmed.isEmpty ? 'http://127.0.0.1:8787' : trimmed;
  }

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    if (_token.isNotEmpty) 'Authorization': 'Bearer $_token',
  };

  Uri _endpoint(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$_baseUrl$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: {...uri.queryParameters, ...query});
  }

  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    Duration? timeoutOverride,
  }) async {
    try {
      return await request().timeout(timeoutOverride ?? timeout);
    } on TimeoutException {
      throw const ApiException('连接超时，请检查服务地址和网络');
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException('无法连接 ReadHub：${_shortError(error)}');
    }
  }

  Map<String, dynamic> _decodeObject(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('expected a JSON object');
      }
      return decoded;
    } on FormatException {
      throw const ApiException('服务返回了无法识别的数据');
    }
  }

  Map<String, String> get _jsonHeaders => {
    ..._headers,
    'Content-Type': 'application/json; charset=utf-8',
  };

  Future<Overview> fetchOverview({int limit = 80}) async {
    final uri = _endpoint('/api/v1/overview', {'limit': '$limit'});
    final response = await _send(() => _client.get(uri, headers: _headers));
    if (response.statusCode == 200) {
      return Overview.fromJson(_decodeObject(response));
    }
    throw ApiException(_messageFor(response), statusCode: response.statusCode);
  }

  Future<List<ReadHubItem>> searchItems(String query, {int limit = 100}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final response = await _send(
      () => _client.get(
        _endpoint('/api/v1/items', {'q': q, 'limit': '$limit'}),
        headers: _headers,
      ),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        _messageFor(response),
        statusCode: response.statusCode,
      );
    }
    final body = _decodeObject(response);
    final raw = body['items'];
    if (raw is! List) return const [];
    return raw
        .map((item) => ReadHubItem.fromJson(_map(item)))
        .where((item) => item.id.isNotEmpty || item.title.isNotEmpty)
        .toList(growable: false);
  }

  Future<List<Subscription>> fetchSubscriptions() async {
    final response = await _send(
      () => _client.get(_endpoint('/api/v1/subscriptions'), headers: _headers),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        _messageFor(response),
        statusCode: response.statusCode,
      );
    }
    final body = _decodeObject(response);
    final raw = body['subscriptions'];
    if (raw is! List) return const [];
    return raw
        .map((item) => Subscription.fromJson(_map(item)))
        .where((item) => item.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<Subscription> createSubscription({
    required SubscriptionPlatform platform,
    required String name,
    required String identifier,
    required List<String> sources,
    String channel = '未分类',
  }) async {
    final response = await _send(
      () => _client.post(
        _endpoint('/api/v1/subscriptions', {'refresh': '1'}),
        headers: _jsonHeaders,
        body: jsonEncode({
          'platform': platform.value,
          'name': name,
          'identifier': identifier,
          'channel': channel,
          'sources': sources,
        }),
      ),
      timeoutOverride: const Duration(seconds: 60),
    );
    if (response.statusCode != 201) {
      throw ApiException(
        _messageFor(response),
        statusCode: response.statusCode,
      );
    }
    final body = _decodeObject(response);
    final raw = body['subscription'];
    if (raw is! Map) throw const ApiException('服务返回了无法识别的数据');
    return Subscription.fromJson(_map(raw));
  }

  Future<void> refreshSubscription(String id) async {
    final response = await _send(
      () => _client.post(
        _endpoint('/api/v1/subscriptions/${Uri.encodeComponent(id)}/refresh'),
        headers: _headers,
      ),
      timeoutOverride: const Duration(seconds: 60),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        _messageFor(response),
        statusCode: response.statusCode,
      );
    }
  }

  Future<Subscription> setSubscriptionEnabled(String id, bool enabled) async {
    final response = await _send(
      () => _client.patch(
        _endpoint('/api/v1/subscriptions/${Uri.encodeComponent(id)}'),
        headers: _jsonHeaders,
        body: jsonEncode({'enabled': enabled}),
      ),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        _messageFor(response),
        statusCode: response.statusCode,
      );
    }
    final body = _decodeObject(response);
    final raw = body['subscription'];
    if (raw is! Map) throw const ApiException('服务返回了无法识别的数据');
    return Subscription.fromJson(_map(raw));
  }

  Future<Subscription> updateSubscriptionChannel(
    String id,
    String channel,
  ) async {
    final response = await _send(
      () => _client.patch(
        _endpoint('/api/v1/subscriptions/${Uri.encodeComponent(id)}'),
        headers: _jsonHeaders,
        body: jsonEncode({'channel': channel}),
      ),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        _messageFor(response),
        statusCode: response.statusCode,
      );
    }
    final body = _decodeObject(response);
    final raw = body['subscription'];
    if (raw is! Map) throw const ApiException('服务返回了无法识别的数据');
    return Subscription.fromJson(_map(raw));
  }

  Future<void> deleteSubscription(String id) async {
    final response = await _send(
      () => _client.delete(
        _endpoint('/api/v1/subscriptions/${Uri.encodeComponent(id)}'),
        headers: _headers,
      ),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        _messageFor(response),
        statusCode: response.statusCode,
      );
    }
  }

  String _messageFor(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map && decoded['error'] is String) {
        final message = (decoded['error'] as String).trim();
        if (message.isNotEmpty) return _humanize(message, response.statusCode);
      }
    } on FormatException {
      // Fall through to a status-based message.
    }
    switch (response.statusCode) {
      case 401:
        return 'Token 无效或已过期，请到设置里检查';
      case 503:
        return '服务端还没有配置 API_TOKEN';
      case 404:
        return '还没有可用的数据';
      default:
        return '请求失败（HTTP ${response.statusCode}）';
    }
  }

  String _humanize(String message, int statusCode) {
    if (statusCode == 401) return 'Token 无效或已过期，请到设置里检查';
    if (statusCode == 503) return '服务端还没有配置 API_TOKEN';
    return message;
  }

  String _shortError(Object error) {
    final text = error.toString().replaceAll('Exception: ', '');
    return text.length > 120 ? '${text.substring(0, 120)}…' : text;
  }
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  return const {};
}
