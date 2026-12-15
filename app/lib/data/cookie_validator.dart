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
  });

  final bool valid;
  final String message;
  final String? uname;
  final String? mid;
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
