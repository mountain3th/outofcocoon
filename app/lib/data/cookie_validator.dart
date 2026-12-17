import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/cookie_utils.dart';

class BilibiliLoginResult {
  const BilibiliLoginResult({
    required this.valid,
    required this.message,
    this.uname,
    this.mid,
    this.expired = false,
  });

  final bool valid;
  final String message;
  final String? uname;
  final String? mid;
  final bool expired;
}

/// Verifies a Bilibili cookie against the nav endpoint. This is the same
/// login check the scraper relies on; it does not expose the cookie anywhere.
Future<BilibiliLoginResult> validateBilibiliCookie({
  required String cookie,
  http.Client? client,
  Duration timeout = const Duration(seconds: 15),
}) async {
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient
        .get(
          Uri.parse('https://api.bilibili.com/x/web-interface/nav'),
          headers: {
            'User-Agent': cookieScraperUserAgent,
            'Referer': 'https://www.bilibili.com/',
            'Accept': 'application/json, text/plain, */*',
            'Cookie': cookie,
          },
        )
        .timeout(timeout);
    if (response.statusCode != 200) {
      return BilibiliLoginResult(
        valid: false,
        message: 'B站登录校验失败（HTTP ${response.statusCode}）',
        expired: response.statusCode == 401 || response.statusCode == 403,
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) {
      return const BilibiliLoginResult(
        valid: false,
        message: 'B站登录校验返回了无法识别的数据',
      );
    }
    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : const <String, dynamic>{};
    final code = decoded['code'];
    final isLogin = data['isLogin'] == true;
    if (code == 0 && isLogin) {
      final uname = data['uname']?.toString();
      final mid = data['mid']?.toString();
      return BilibiliLoginResult(
        valid: true,
        message: '已登录${uname == null || uname.isEmpty ? '' : '：$uname'}',
        uname: uname == null || uname.isEmpty ? null : uname,
        mid: mid,
      );
    }
    final message = decoded['message']?.toString() ?? '';
    if (code == -101) {
      return const BilibiliLoginResult(
        valid: false,
        message: '未检测到 B站登录态（code=-101），请先在页面完成登录',
        expired: true,
      );
    }
    return BilibiliLoginResult(
      valid: false,
      message: 'B站登录校验失败（code=$code${message.isEmpty ? '' : '：$message'}）',
    );
  } on TimeoutException {
    return const BilibiliLoginResult(
      valid: false,
      message: 'B站登录校验超时，请检查网络后重试',
    );
  } catch (_) {
    return const BilibiliLoginResult(
      valid: false,
      message: 'B站登录校验失败，请检查网络后重试',
    );
  } finally {
    if (client == null) httpClient.close();
  }
}

class WeiboLoginResult {
  const WeiboLoginResult({
    required this.valid,
    required this.message,
    this.account,
    this.expired = false,
  });

  final bool valid;
  final String message;
  final String? account;
  final bool expired;
}

/// Verifies a Weibo web cookie via the mobile config endpoint.
Future<WeiboLoginResult> validateWeiboCookie({
  required String cookie,
  http.Client? client,
  Duration timeout = const Duration(seconds: 15),
}) async {
  final httpClient = client ?? http.Client();
  try {
    final response = await httpClient
        .get(
          Uri.parse('https://m.weibo.cn/api/config'),
          headers: {
            'User-Agent': weiboMobileUserAgent,
            'Referer': 'https://m.weibo.cn/',
            'Accept': 'application/json, text/plain, */*',
            'Cookie': cookie,
          },
        )
        .timeout(timeout);
    if (response.statusCode != 200) {
      return WeiboLoginResult(
        valid: false,
        message: '微博登录校验失败（HTTP ${response.statusCode}）',
        expired: response.statusCode == 401 || response.statusCode == 403,
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) {
      return const WeiboLoginResult(valid: false, message: '微博登录校验返回了无法识别的数据');
    }
    final data = decoded['data'] is Map
        ? Map<String, dynamic>.from(decoded['data'] as Map)
        : const <String, dynamic>{};
    final isLogin = data['login'] == true;
    if (isLogin) {
      final user = data['user'] is Map
          ? Map<String, dynamic>.from(data['user'] as Map)
          : const <String, dynamic>{};
      final name = user['screen_name']?.toString();
      return WeiboLoginResult(
        valid: true,
        message: '已登录${name == null || name.isEmpty ? '' : '：$name'}',
        account: name == null || name.isEmpty ? null : name,
      );
    }
    return const WeiboLoginResult(
      valid: false,
      message: '未检测到微博登录态，请先在页面完成登录',
      expired: true,
    );
  } on TimeoutException {
    return const WeiboLoginResult(valid: false, message: '微博登录校验超时，请检查网络后重试');
  } catch (_) {
    return const WeiboLoginResult(valid: false, message: '微博登录校验失败，请检查网络后重试');
  } finally {
    if (client == null) httpClient.close();
  }
}
