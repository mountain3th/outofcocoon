import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:readhub/data/api_client.dart';

void main() {
  test(
    'fetchOverview sends the bearer token and parses the response',
    () async {
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'http://127.0.0.1:8787/api/v1/overview?limit=12',
        );
        expect(request.headers['Authorization'], 'Bearer secret');
        return http.Response(
          jsonEncode({
            'generated_at': '2026-12-13T12:00:00.000Z',
            'status': {'pending': 1, 'feeds': []},
            'digest': null,
            'items': [
              {'id': '1', 'title': '测试条目', 'type': 'article'},
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final api = ReadHubApi(
        baseUrl: 'http://127.0.0.1:8787/',
        token: ' secret ',
        client: client,
      );
      final overview = await api.fetchOverview(limit: 12);

      expect(overview.status.pending, 1);
      expect(overview.items.single.title, '测试条目');
    },
  );

  test('maps 401 to a helpful token message', () async {
    final client = MockClient((request) async {
      return http.Response(jsonEncode({'error': 'unauthorized'}), 401);
    });
    final api = ReadHubApi(
      baseUrl: 'http://localhost:8787',
      token: 'bad',
      client: client,
    );

    await expectLater(
      api.fetchOverview(),
      throwsA(
        isA<ApiException>()
            .having((error) => error.statusCode, 'status', 401)
            .having((error) => error.message, 'message', contains('Token')),
      ),
    );
  });

  test('reports an unconfigured server clearly', () async {
    final client = MockClient((request) async {
      return http.Response(
        jsonEncode({'error': 'API_TOKEN is not configured'}),
        503,
      );
    });
    final api = ReadHubApi(
      baseUrl: 'http://localhost:8787',
      token: 'x',
      client: client,
    );

    await expectLater(
      api.fetchOverview(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          contains('API_TOKEN'),
        ),
      ),
    );
  });
}
