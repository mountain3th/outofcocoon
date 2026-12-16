const _genericWeiboLabels = {
  '全部',
  '综合',
  '用户',
  '实时',
  '热门',
  '关注',
  '粉丝',
  '搜索',
  '微博',
  '视频',
  '图片',
  '话题',
};

bool canUseWeiboVanityPath(String query) {
  return RegExp(r'^[A-Za-z0-9_.-]{2,30}$').hasMatch(query.trim());
}

String sanitizeWeiboNickname(String? raw) {
  final value = raw?.trim().replaceFirst(RegExp(r'^@'), '') ?? '';
  if (value.isEmpty || _genericWeiboLabels.contains(value)) return '';
  return value;
}

class WeiboUserMatch {
  const WeiboUserMatch({required this.uid, this.name, this.avatar});

  final String uid;
  final String? name;
  final String? avatar;
}

String? extractWeiboUidFromUrl(String url) {
  final patterns = [
    RegExp(r'/u/(\d{5,})'),
    RegExp(r'/profile/(\d{5,})'),
    RegExp(r'[?&](?:value|uid)=(\d{5,})'),
  ];
  for (final pattern in patterns) {
    final match = pattern.firstMatch(url);
    if (match != null) return match.group(1);
  }
  return null;
}

/// Matches a UID from visible Weibo search/profile result cards.
WeiboUserMatch? findWeiboUserFromCards(List<dynamic> cards, String query) {
  final target = query.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
  if (target.isEmpty) return null;
  for (final raw in cards) {
    if (raw is! Map) continue;
    final uid = raw['id']?.toString().trim() ?? '';
    if (uid.isEmpty || !RegExp(r'^\d{5,}$').hasMatch(uid)) continue;
    final name = sanitizeWeiboNickname(raw['name']?.toString());
    final normalizedName = name.toLowerCase();
    final text = (raw['text']?.toString() ?? '').toLowerCase();
    final href = (raw['href']?.toString() ?? '').toLowerCase();
    if (normalizedName.isNotEmpty) {
      if (normalizedName == target) {
        return WeiboUserMatch(uid: uid, name: name);
      }
      continue;
    }
    if (text.contains(target) || href.contains(target)) {
      return WeiboUserMatch(uid: uid);
    }
  }
  return null;
}

List<WeiboUserMatch> weiboUserCandidatesFromCards(List<dynamic> cards) {
  final out = <WeiboUserMatch>[];
  final seen = <String>{};
  for (final raw in cards) {
    if (raw is! Map) continue;
    final uid = raw['id']?.toString().trim() ?? '';
    if (uid.isEmpty || !RegExp(r'^\d{5,}$').hasMatch(uid)) continue;
    if (!seen.add(uid)) continue;
    final name = sanitizeWeiboNickname(raw['name']?.toString());
    out.add(WeiboUserMatch(uid: uid, name: name.isEmpty ? null : name));
  }
  return out;
}

/// Finds a user by screen name in a Weibo mobile search API JSON payload.
WeiboUserMatch? findWeiboUserInPayload(
  dynamic payload,
  String query, {
  bool exactOnly = false,
}) {
  final target = query.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
  if (target.isEmpty) return null;
  WeiboUserMatch? containsMatch;
  var visited = 0;
  bool visit(dynamic node, int depth) {
    if (node == null || depth > 10 || visited > 4000) return false;
    visited++;
    if (node is List) {
      for (final child in node) {
        if (visit(child, depth + 1)) return true;
      }
      return false;
    }
    if (node is! Map) return false;
    final name =
        node['screen_name']?.toString().trim() ??
        node['nickname']?.toString().trim() ??
        '';
    final id =
        node['id']?.toString().trim() ??
        node['idstr']?.toString().trim() ??
        node['uid']?.toString().trim() ??
        '';
    if (name.isNotEmpty && RegExp(r'^\d{5,}$').hasMatch(id)) {
      final normalized = name.replaceFirst(RegExp(r'^@'), '').toLowerCase();
      final match = WeiboUserMatch(uid: id, name: name);
      if (normalized == target) {
        containsMatch = match;
        return true;
      }
      if (!exactOnly &&
          containsMatch == null &&
          (normalized.contains(target) || target.contains(normalized))) {
        containsMatch = match;
      }
    }
    for (final value in node.values) {
      if (visit(value, depth + 1)) return true;
    }
    return false;
  }

  visit(payload, 0);
  return containsMatch;
}
