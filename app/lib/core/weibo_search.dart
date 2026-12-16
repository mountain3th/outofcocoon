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
  WeiboUserMatch? onlyCandidate;
  for (final raw in cards) {
    if (raw is! Map) continue;
    final uid = raw['id']?.toString().trim() ?? '';
    if (uid.isEmpty || !RegExp(r'^\d{5,}$').hasMatch(uid)) continue;
    final name = raw['name']?.toString().trim() ?? '';
    final text = raw['text']?.toString() ?? '';
    final href = raw['href']?.toString() ?? '';
    final normalizedName = name.replaceFirst(RegExp(r'^@'), '').toLowerCase();
    final normalizedText = text.toLowerCase();
    if (normalizedName == target || normalizedText.contains(target)) {
      return WeiboUserMatch(uid: uid, name: name.isEmpty ? null : name);
    }
    onlyCandidate ??= WeiboUserMatch(
      uid: uid,
      name: name.isEmpty ? null : name,
    );
    if (href.contains(target)) {
      return onlyCandidate;
    }
  }
  return null;
}

/// Finds a user by screen name in a Weibo mobile search API JSON payload.
WeiboUserMatch? findWeiboUserInPayload(dynamic payload, String query) {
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
      if (containsMatch == null &&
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
