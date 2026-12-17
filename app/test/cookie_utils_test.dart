import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:out_of_cocoon/core/cookie_utils.dart';
import 'package:out_of_cocoon/data/cookie_validator.dart';

void main() {
  test('parseCookieHeader keeps equals signs inside values', () {
    final cookies = parseCookieHeader(
      'd_c0=abc==; __zse_ck=token-xyz; z_c0=session',
    );
    expect(cookies['d_c0'], 'abc==');
    expect(cookies['__zse_ck'], 'token-xyz');
    expect(cookies['z_c0'], 'session');
  });

  test('mergeBrowserCookies prefers the most specific path', () {
    final header = mergeBrowserCookies(const [
      BrowserCookie(name: 'a', value: 'root', path: '/'),
      BrowserCookie(name: 'a', value: 'deep', path: '/foo'),
      BrowserCookie(name: 'b', value: '1', path: '/'),
      BrowserCookie(name: 'empty', value: ''),
    ]);
    expect(header, 'a=deep; b=1');
  });

  test('checkZhihuCookie requires d_c0, __zse_ck and z_c0', () {
    final guest = checkZhihuCookie('d_c0=x; __zse_ck=y');
    expect(guest.isComplete, isFalse);
    expect(guest.hasSession, isFalse);
    expect(guest.missing, ['z_c0']);

    final loggedIn = checkZhihuCookie('d_c0=x; __zse_ck=y; z_c0=z');
    expect(loggedIn.isComplete, isTrue);
    expect(loggedIn.hasSession, isTrue);
    expect(loggedIn.missing, isEmpty);
  });

  test('hasBilibiliSessionCookie checks SESSDATA', () {
    expect(hasBilibiliSessionCookie('SESSDATA=abc; DedeUserID=1'), isTrue);
    expect(hasBilibiliSessionCookie('buvid3=abc'), isFalse);
  });

  test('validateBilibiliCookie accepts logged-in nav response', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/x/web-interface/nav');
      expect(request.headers['Cookie'], contains('SESSDATA=abc'));
      expect(request.headers['User-Agent'], cookieScraperUserAgent);
      return http.Response(
        jsonEncode({
          'code': 0,
          'message': 'OK',
          'data': {'isLogin': true, 'uname': 'tester', 'mid': 123},
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final result = await validateBilibiliCookie(
      cookie: 'SESSDATA=abc',
      client: client,
    );
    expect(result.valid, isTrue);
    expect(result.uname, 'tester');
    expect(result.mid, '123');
  });

  test('validateBilibiliCookie reports not logged in', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'code': -101,
          'message': '账号未登录',
          'data': {'isLogin': false},
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final result = await validateBilibiliCookie(
      cookie: 'SESSDATA=expired',
      client: client,
    );
    expect(result.valid, isFalse);
    expect(result.message, contains('-101'));
    expect(result.expired, isTrue);
  });

  test('validateBilibiliCookie reports HTTP failures', () async {
    final client = MockClient((_) async => http.Response('error', 503));
    final result = await validateBilibiliCookie(
      cookie: 'SESSDATA=abc',
      client: client,
    );
    expect(result.valid, isFalse);
    expect(result.message, contains('503'));
    expect(result.expired, isFalse);
  });
}
