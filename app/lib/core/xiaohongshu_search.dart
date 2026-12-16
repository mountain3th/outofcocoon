const _genericXiaohongshuNames = {
  '全部',
  '综合',
  '用户',
  '笔记',
  '关注',
  '粉丝',
  '搜索',
  '小红书',
  '视频',
  '直播',
  '商品',
  '地点',
  '筛选',
  '最新',
  '最热',
};

String sanitizeXiaohongshuNickname(String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return '';
  if (_genericXiaohongshuNames.contains(value)) return '';
  return value;
}

class XiaohongshuUserMatch {
  const XiaohongshuUserMatch({
    required this.userId,
    required this.name,
    this.xsecToken,
  });

  final String userId;
  final String name;
  final String? xsecToken;
}

String? _stringField(Map map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value != null) {
      final text = value.toString().trim();
      if (text.isNotEmpty) return text;
    }
  }
  return null;
}

/// Walks Xiaohongshu search `userLists` and finds the profile matching `query`
/// by 小红书号 (redId) or user ID.
XiaohongshuUserMatch? findXiaohongshuUser(dynamic userLists, String query) {
  final target = query.trim().toLowerCase();
  if (target.isEmpty) return null;
  final seen = <String>{};
  XiaohongshuUserMatch? fallback;
  void visit(dynamic node, int depth) {
    if (node == null || depth > 8) return;
    if (node is List) {
      for (final child in node) {
        visit(child, depth + 1);
      }
      return;
    }
    if (node is! Map) return;
    final userInfo = node['userInfo'] ?? node['user_info'];
    final inner = userInfo is Map ? userInfo : node;
    final userId =
        _stringField(node, ['userId', 'user_id', 'id']) ??
        _stringField(inner, ['userId', 'user_id', 'id']);
    final redId =
        _stringField(node, ['redId', 'red_id', 'redId']) ??
        _stringField(inner, ['redId', 'red_id']);
    if (userId != null && redId != null && seen.add(userId)) {
      final name = sanitizeXiaohongshuNickname(
        _stringField(node, ['nickname', 'nickName', 'name', 'userName']) ??
            _stringField(inner, ['nickname', 'nickName', 'name', 'userName']),
      );
      final token =
          _stringField(node, ['xsecToken', 'xsec_token']) ??
          _stringField(inner, ['xsecToken', 'xsec_token']);
      final match = XiaohongshuUserMatch(
        userId: userId,
        name: name,
        xsecToken: token,
      );
      if (redId.toLowerCase() == target || userId.toLowerCase() == target) {
        fallback = match;
      }
    }
    for (final entry in node.entries) {
      final key = entry.key.toString();
      if (key == 'notes' || key == 'noteCard' || key == 'feeds') continue;
      if (entry.value == inner) continue;
      visit(entry.value, depth + 1);
    }
    if (inner != node) visit(inner, depth + 1);
  }

  visit(userLists, 0);
  return fallback;
}

/// Fallback: matches a user from visible search-result cards (id + card text
/// from links to `/user/profile/<id>`). Useful when the web app updates its
/// internal store without mutating the SSR `__INITIAL_STATE__` object.
XiaohongshuUserMatch? findXiaohongshuUserFromCards(
  List<dynamic> cards,
  String query,
) {
  final target = query.trim().toLowerCase();
  if (target.isEmpty) return null;
  for (final raw in cards) {
    if (raw is! Map) continue;
    final id = raw['id']?.toString().trim() ?? '';
    if (id.isEmpty) continue;
    final text = raw['text']?.toString() ?? '';
    final href = raw['href']?.toString() ?? '';
    final combined = '$text $href'.toLowerCase();
    if (id.toLowerCase() == target || combined.contains(target)) {
      final name = sanitizeXiaohongshuNickname(raw['name']?.toString());
      String? token;
      final tokenMatch = RegExp(r'xsec_token=([^&]+)').firstMatch(href);
      if (tokenMatch != null) {
        try {
          token = Uri.decodeQueryComponent(tokenMatch.group(1)!);
        } catch (_) {
          token = tokenMatch.group(1);
        }
      }
      return XiaohongshuUserMatch(userId: id, name: name, xsecToken: token);
    }
  }
  return null;
}
