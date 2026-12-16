import '../data/models.dart';

class ProfileMatch {
  const ProfileMatch(this.platform, [this.source]);

  final SubscriptionPlatform platform;
  final String? source;
}

final _digits = RegExp(r'^\d+$');

/// Detects a Zhihu/Bilibili profile URL and extracts the platform, UID/id and
/// optional section (e.g. /answers, /video) the user pasted.
ProfileMatch? detectProfileUrl(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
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
  final uri = Uri.tryParse(trimmed);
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
  return trimmed;
}
