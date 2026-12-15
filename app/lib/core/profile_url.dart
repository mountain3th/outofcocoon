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
