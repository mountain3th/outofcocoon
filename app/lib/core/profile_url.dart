import '../data/models.dart';

class ProfileMatch {
  const ProfileMatch(this.platform, [this.source]);

  final SubscriptionPlatform platform;
  final String? source;
}

final _digits = RegExp(r'^\d+$');
final _doubanId = RegExp(r'^[A-Za-z0-9_-]+$');
final _hex24 = RegExp(r'^[0-9a-fA-F]{24}$');
final _xiaohongshuRedId = RegExp(r'^[A-Za-z0-9_.-]{1,30}$');
final _weiboUsername = RegExp(r'^[A-Za-z0-9_\-\u4e00-\u9fff]{2,30}$');

String _withScheme(String value) {
  if (value.contains('://')) return value;
  if (RegExp(
    r'^(www\.|m\.)?(weibo\.com|weibo\.cn|xiaohongshu\.com|xiaoyuzhoufm\.com|douban\.com)/',
    caseSensitive: false,
  ).hasMatch(value)) {
    return 'https://$value';
  }
  return value;
}

bool isXiaohongshuUserId(String value) => _hex24.hasMatch(value.trim());
bool isWeiboUid(String value) => _digits.hasMatch(value.trim());

String? _weiboUidFromUrl(Uri uri, List<String> segments) {
  final host = uri.host.toLowerCase();
  if (host != 'weibo.com' &&
      !host.endsWith('.weibo.com') &&
      host != 'weibo.cn' &&
      !host.endsWith('.weibo.cn')) {
    return null;
  }
  if (segments.length >= 2 &&
      segments[0] == 'u' &&
      _digits.hasMatch(segments[1])) {
    return segments[1];
  }
  if (segments.length >= 2 &&
      (segments[0] == 'n' || segments[0] == 'profile') &&
      _weiboUsername.hasMatch(segments[1])) {
    return segments[1];
  }
  if (segments.isNotEmpty && _digits.hasMatch(segments[0])) return segments[0];
  if (segments.length == 1 &&
      !const {
        'login',
        'signup',
        'home',
        'search',
        'setting',
        'messages',
      }.contains(segments[0].toLowerCase()) &&
      _weiboUsername.hasMatch(segments[0])) {
    return segments[0];
  }
  return null;
}

String? _xiaohongshuIdFromUrl(Uri uri, List<String> segments) {
  final host = uri.host.toLowerCase();
  if (host != 'xiaohongshu.com' && !host.endsWith('.xiaohongshu.com')) {
    return null;
  }
  final profileIndex = segments.indexOf('profile');
  if (profileIndex >= 0 && profileIndex + 1 < segments.length) {
    final id = segments[profileIndex + 1];
    if (_hex24.hasMatch(id) || _xiaohongshuRedId.hasMatch(id)) return id;
  }
  return null;
}

String? _xiaoyuzhouIdFromUrl(Uri uri, List<String> segments) {
  final host = uri.host.toLowerCase();
  if (host != 'xiaoyuzhoufm.com' && !host.endsWith('.xiaoyuzhoufm.com')) {
    return null;
  }
  final index = segments.indexOf('podcast');
  if (index >= 0 && index + 1 < segments.length) {
    final id = segments[index + 1];
    if (_hex24.hasMatch(id)) return id;
  }
  return null;
}

String? _doubanIdFromUrl(Uri uri, List<String> segments) {
  final host = uri.host.toLowerCase();
  if (host != 'douban.com' && !host.endsWith('.douban.com')) return null;
  final index = segments.indexOf('people');
  if (index >= 0 && index + 1 < segments.length) {
    final id = segments[index + 1];
    if (_doubanId.hasMatch(id)) return id;
  }
  return null;
}

/// Detects a Zhihu/Bilibili profile URL and extracts the platform, UID/id and
/// optional section (e.g. /answers, /video) the user pasted.
ProfileMatch? detectProfileUrl(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(_withScheme(trimmed));
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  final host = uri.host.toLowerCase();
  final segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();

  if (host == 'zhihu.com' || host.endsWith('.zhihu.com')) {
    final peopleIndex = segments.indexOf('people');
    if (peopleIndex < 0 || peopleIndex + 1 >= segments.length) return null;
    final id = segments[peopleIndex + 1];
    if (id.isEmpty) return null;
    final section = peopleIndex + 2 < segments.length
        ? segments[peopleIndex + 2]
        : null;
    final source = switch (section) {
      'answers' => 'answers',
      'posts' => 'posts',
      'pins' => 'pins',
      _ => null,
    };
    return ProfileMatch(SubscriptionPlatform.zhihu, source);
  }

  if (host == 'bilibili.com' || host.endsWith('.bilibili.com')) {
    String? uid;
    String? section;
    if (host == 'space.bilibili.com') {
      if (segments.isNotEmpty && _digits.hasMatch(segments.first)) {
        uid = segments.first;
        section = segments.length > 1 ? segments[1] : null;
      }
    } else if (segments.length >= 2 &&
        segments.first == 'space' &&
        _digits.hasMatch(segments[1])) {
      uid = segments[1];
      section = segments.length > 2 ? segments[2] : null;
    }
    if (uid == null) return null;
    final source = section != null && section.contains('video')
        ? 'video'
        : section != null &&
              (section.contains('article') || section.contains('read'))
        ? 'article'
        : null;
    return ProfileMatch(SubscriptionPlatform.bilibili, source);
  }

  if (_weiboUidFromUrl(uri, segments) != null) {
    return const ProfileMatch(SubscriptionPlatform.weibo);
  }
  if (_xiaohongshuIdFromUrl(uri, segments) != null) {
    return const ProfileMatch(SubscriptionPlatform.xiaohongshu);
  }
  if (_xiaoyuzhouIdFromUrl(uri, segments) != null) {
    return const ProfileMatch(SubscriptionPlatform.xiaoyuzhou);
  }
  if (_doubanIdFromUrl(uri, segments) != null) {
    return const ProfileMatch(SubscriptionPlatform.douban);
  }
  return null;
}

/// Resolves a pasted profile URL or raw identifier for local subscriptions.
String resolveLocalIdentifier(SubscriptionPlatform platform, String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) throw ArgumentError('ID 不能为空。');
  if (platform == SubscriptionPlatform.rss) {
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw ArgumentError('RSS 地址必须是完整的 http(s) URL。');
    }
    return trimmed;
  }
  final uri = Uri.tryParse(_withScheme(trimmed));
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    final host = uri.host.toLowerCase();
    final segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (platform == SubscriptionPlatform.zhihu) {
      if (host != 'zhihu.com' && !host.endsWith('.zhihu.com')) {
        throw ArgumentError('知乎主页链接应形如 https://www.zhihu.com/people/<id>');
      }
      final index = segments.indexOf('people');
      if (index < 0 || index + 1 >= segments.length) {
        throw ArgumentError('知乎主页链接应形如 https://www.zhihu.com/people/<id>');
      }
      String id;
      try {
        id = Uri.decodeComponent(segments[index + 1]);
      } catch (_) {
        throw ArgumentError('知乎主页链接中的 ID 无法识别。');
      }
      if (id.isEmpty || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
        throw ArgumentError('知乎 ID 只能包含字母、数字、下划线和短横线。');
      }
      return id;
    }
    if (platform == SubscriptionPlatform.bilibili) {
      String? uid;
      if (host == 'space.bilibili.com' && segments.isNotEmpty) {
        uid = segments.first;
      } else if (segments.length >= 2 && segments.first == 'space') {
        uid = segments[1];
      }
      if (uid == null || !_digits.hasMatch(uid)) {
        throw ArgumentError('B站主页链接应形如 https://space.bilibili.com/<uid>');
      }
      return uid;
    }
    if (platform == SubscriptionPlatform.weibo) {
      final uid = _weiboUidFromUrl(uri, segments);
      if (uid == null) {
        throw ArgumentError(
          '微博主页链接应形如 https://weibo.com/u/<uid> 或 https://weibo.com/n/<用户名>',
        );
      }
      return uid;
    }
    if (platform == SubscriptionPlatform.xiaohongshu) {
      final id = _xiaohongshuIdFromUrl(uri, segments);
      if (id == null) {
        throw ArgumentError(
          '小红书主页链接应形如 https://www.xiaohongshu.com/user/profile/<id>',
        );
      }
      return id;
    }
    if (platform == SubscriptionPlatform.xiaoyuzhou) {
      final id = _xiaoyuzhouIdFromUrl(uri, segments);
      if (id == null) {
        throw ArgumentError(
          '小宇宙链接应形如 https://www.xiaoyuzhoufm.com/podcast/<id>',
        );
      }
      return id;
    }
    if (platform == SubscriptionPlatform.douban) {
      final id = _doubanIdFromUrl(uri, segments);
      if (id == null) {
        throw ArgumentError('豆瓣主页链接应形如 https://www.douban.com/people/<id>/');
      }
      return id;
    }
  }
  if (platform == SubscriptionPlatform.zhihu) {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(trimmed)) {
      throw ArgumentError('知乎 ID 只能包含字母、数字、下划线和短横线。');
    }
    return trimmed;
  }
  if (platform == SubscriptionPlatform.bilibili) {
    if (!_digits.hasMatch(trimmed)) {
      throw ArgumentError('B站 UID 必须是数字。');
    }
    return trimmed;
  }
  if (platform == SubscriptionPlatform.weibo) {
    final value = trimmed.startsWith('@') ? trimmed.substring(1) : trimmed;
    if (!_digits.hasMatch(value) && !_weiboUsername.hasMatch(value)) {
      throw ArgumentError('请填写微博 UID、用户名或主页链接。');
    }
    return value;
  }
  if (platform == SubscriptionPlatform.xiaohongshu) {
    if (!_hex24.hasMatch(trimmed) && !_xiaohongshuRedId.hasMatch(trimmed)) {
      throw ArgumentError('请填写小红书号，或 24 位小红书主页 ID / 主页链接。');
    }
    return trimmed;
  }
  if (platform == SubscriptionPlatform.xiaoyuzhou) {
    if (!_hex24.hasMatch(trimmed)) {
      throw ArgumentError('小宇宙播客 ID 必须是 24 位十六进制字符。');
    }
    return trimmed;
  }
  if (platform == SubscriptionPlatform.douban) {
    if (!_doubanId.hasMatch(trimmed)) {
      throw ArgumentError('豆瓣用户名只能包含字母、数字、下划线和短横线。');
    }
    return trimmed;
  }
  return trimmed;
}
