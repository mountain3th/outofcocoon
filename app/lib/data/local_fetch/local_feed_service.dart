import '../../core/cookie_utils.dart';
import '../local_cookie_store.dart';
import '../models.dart';
import 'local_bilibili.dart';
import 'local_douban.dart';
import 'local_feed_store.dart';
import 'local_http.dart';
import 'local_item_mapper.dart';
import 'local_models.dart';
import 'local_rss.dart';
import 'local_weibo.dart';
import 'local_xiaohongshu.dart';
import 'local_xiaoyuzhou.dart';
import 'local_zhihu.dart';

typedef LocalCookieReader = Future<String?> Function(CookiePlatform platform);

class LocalFeedService {
  LocalFeedService({
    LocalCredentialStore? credentials,
    DirectHttp? http,
    this.cookieReader,
    this.preferWebView = true,
  }) : _credentials = credentials ?? LocalCredentialStore(),
       _injectedHttp = http;

  final LocalCredentialStore _credentials;
  final DirectHttp? _injectedHttp;
  final LocalCookieReader? cookieReader;

  /// WebView fallbacks need a UI isolate; background tasks disable them.
  final bool preferWebView;

  Future<String?> _readCookie(CookiePlatform platform) async {
    final reader = cookieReader;
    if (reader != null) {
      try {
        return await reader(platform);
      } catch (_) {
        return null;
      }
    }
    try {
      return (await _credentials.load(platform))?.cookie;
    } catch (_) {
      return null;
    }
  }

  Future<LocalFeedSnapshot> refresh({
    required LocalFeedSnapshot current,
    DateTime? now,
    SubscriptionPlatform? platform,
    Set<SubscriptionPlatform>? platforms,
    void Function(LocalFeedSnapshot snapshot)? onProgress,
  }) async {
    final syncTime = now ?? DateTime.now();
    final selectedPlatforms =
        platforms ?? (platform == null ? null : {platform});
    final http = _injectedHttp ?? DirectHttp();
    final ownsHttp = _injectedHttp == null;
    try {
      final zhihuCookie = await _readCookie(CookiePlatform.zhihu) ?? '';
      final bilibiliCookie = await _readCookie(CookiePlatform.bilibili) ?? '';
      final weiboCookie = await _readCookie(CookiePlatform.weibo) ?? '';
      final xiaohongshuCookie =
          await _readCookie(CookiePlatform.xiaohongshu) ?? '';
      final zhihu = ZhihuClient(http: http, cookiesRaw: zhihuCookie);
      final bilibili = BilibiliClient(
        http: http,
        configuredCookies: {
          if (bilibiliCookie.isNotEmpty) 'current': bilibiliCookie,
        },
      );
      final weibo = WeiboClient(
        http: http,
        cookie: weiboCookie,
        preferWebView: preferWebView,
      );
      final xiaohongshu = XiaohongshuClient(
        http: http,
        cookie: xiaohongshuCookie,
        allowWebViewFallback: preferWebView,
      );
      final xiaoyuzhou = XiaoyuzhouClient(http: http);
      final douban = DoubanClient(http: http);

      final existingById = {for (final item in current.items) item.id: item};
      final initialIds = existingById.keys.toSet();
      final fetched = <ReadHubItem>[];
      final frontOrder = <String>[];
      final statusMap = <String, LocalFeedStatus>{};
      if (selectedPlatforms != null) {
        for (final feed in current.feeds) {
          final keep = selectedPlatforms.every(
            (p) => !feed.key.startsWith('${p.value}:'),
          );
          if (keep) statusMap[feed.key] = feed;
        }
      }
      final attemptedPlatforms = <SubscriptionPlatform>{};
      final failedPlatforms = <SubscriptionPlatform>{};

      LocalFeedSnapshot buildSnapshot({
        required Map<SubscriptionPlatform, DateTime> platformSyncAt,
        required List<String> frontItemIds,
      }) {
        final merged = <String, ReadHubItem>{...existingById};
        for (final item in fetched) {
          final existing = merged[item.id];
          merged[item.id] = existing == null
              ? item
              : item.copyWith(firstSeenAt: existing.firstSeenAt);
        }
        final sorted = merged.values.toList()
          ..sort((a, b) {
            final ap = a.publishedAt;
            final bp = b.publishedAt;
            if (ap == null && bp == null) return 0;
            if (ap == null) return 1;
            if (bp == null) return -1;
            return bp.compareTo(ap);
          });
        final capped = sorted.length > 800 ? sorted.sublist(0, 800) : sorted;
        return LocalFeedSnapshot(
          subscriptions: current.subscriptions,
          items: capped,
          feeds: statusMap.values.toList(growable: false),
          lastSyncAt: syncTime,
          platformSyncAt: Map.unmodifiable(platformSyncAt),
          frontItemIds: List.unmodifiable(frontItemIds),
        );
      }

      for (final subscription in current.subscriptions) {
        if (!subscription.enabled) continue;
        if (selectedPlatforms != null &&
            !selectedPlatforms.contains(subscription.platform)) {
          continue;
        }
        attemptedPlatforms.add(subscription.platform);
        for (final source in subscription.sources) {
          final key =
              '${subscription.platform.value}:${subscription.identifier}:$source';
          final name =
              '${subscription.name} · ${subscriptionSourceLabel(source)}';
          var batchIds = <String>[];
          try {
            final result = await _fetchSource(
              subscription: subscription,
              source: source,
              zhihu: zhihu,
              bilibili: bilibili,
              weibo: weibo,
              xiaohongshu: xiaohongshu,
              xiaoyuzhou: xiaoyuzhou,
              douban: douban,
              http: http,
            );
            if (!result.ok) {
              throw StateError(result.error ?? '抓取失败');
            }
            final mapped = <ReadHubItem>[];
            for (final item in result.items) {
              final readHubItem = mapScrapedItem(
                item,
                sourceName: subscription.name,
                now: syncTime,
              );
              if (readHubItem == null) continue;
              if (subscription.includeTypes.isNotEmpty &&
                  !subscription.includeTypes.contains(readHubItem.type)) {
                continue;
              }
              mapped.add(readHubItem);
            }
            fetched.addAll(mapped);
            batchIds = [
              for (final item in mapped)
                if (!initialIds.contains(item.id)) item.id,
            ];
            statusMap[key] = LocalFeedStatus(
              key: key,
              name: name,
              lastSuccessAt: syncTime,
              lastError: null,
              itemCount: mapped.length,
            );
          } catch (error) {
            failedPlatforms.add(subscription.platform);
            statusMap[key] = LocalFeedStatus(
              key: key,
              name: name,
              lastSuccessAt: null,
              lastError: _friendlyError(error),
              itemCount: 0,
            );
          }
          if (onProgress != null) {
            if (batchIds.isNotEmpty) {
              final batchSet = batchIds.toSet();
              frontOrder
                ..removeWhere(batchSet.contains)
                ..insertAll(0, batchIds);
            }
            onProgress(
              buildSnapshot(
                platformSyncAt: current.platformSyncAt,
                frontItemIds: frontOrder,
              ),
            );
          }
        }
      }

      final nextPlatformSyncAt = <SubscriptionPlatform, DateTime>{
        ...current.platformSyncAt,
      };
      for (final attempted in attemptedPlatforms) {
        if (failedPlatforms.contains(attempted)) {
          nextPlatformSyncAt.remove(attempted);
        } else {
          nextPlatformSyncAt[attempted] = syncTime;
        }
      }
      if (selectedPlatforms == null) {
        final enabledPlatforms = {
          for (final subscription in current.subscriptions)
            if (subscription.enabled) subscription.platform,
        };
        nextPlatformSyncAt.removeWhere(
          (platform, _) => !enabledPlatforms.contains(platform),
        );
      }
      return buildSnapshot(
        platformSyncAt: nextPlatformSyncAt,
        frontItemIds: frontOrder,
      );
    } finally {
      if (ownsHttp) http.close();
    }
  }

  Future<FetchResult> _fetchSource({
    required Subscription subscription,
    required String source,
    required ZhihuClient zhihu,
    required BilibiliClient bilibili,
    required WeiboClient weibo,
    required XiaohongshuClient xiaohongshu,
    required XiaoyuzhouClient xiaoyuzhou,
    required DoubanClient douban,
    required DirectHttp http,
  }) async {
    switch (subscription.platform) {
      case SubscriptionPlatform.zhihu:
        final outcome = switch (source) {
          'activities' => await zhihu.fetchActivities(subscription.identifier),
          'answers' => await zhihu.fetchAnswers(subscription.identifier),
          'posts' => await zhihu.fetchPosts(subscription.identifier),
          'pins' => await zhihu.fetchPins(subscription.identifier),
          _ => null,
        };
        if (outcome == null) {
          return FetchResult(
            route: 'zhihu/$source',
            source: 'local',
            ok: false,
            items: const [],
            error: '不支持的知乎来源：$source',
          );
        }
        return outcome.result;
      case SubscriptionPlatform.bilibili:
        return switch (source) {
          'dynamic' => await bilibili.fetchDynamic(subscription.identifier),
          'video' => await bilibili.fetchVideo(subscription.identifier),
          'article' => await bilibili.fetchArticle(subscription.identifier),
          _ => FetchResult(
            route: 'bilibili/$source',
            source: 'local',
            ok: false,
            items: const [],
            error: '不支持的 B站来源：$source',
          ),
        };
      case SubscriptionPlatform.weibo:
        return source == 'statuses'
            ? await weibo.fetchUserStatuses(subscription.identifier)
            : FetchResult(
                route: 'weibo/$source',
                source: 'local',
                ok: false,
                items: const [],
                error: '不支持的微博来源：$source',
              );
      case SubscriptionPlatform.xiaohongshu:
        return source == 'notes'
            ? await xiaohongshu.fetchUserNotes(subscription.identifier)
            : FetchResult(
                route: 'xiaohongshu/$source',
                source: 'local',
                ok: false,
                items: const [],
                error: '不支持的小红书来源：$source',
              );
      case SubscriptionPlatform.xiaoyuzhou:
        return source == 'episodes'
            ? await xiaoyuzhou.fetchEpisodes(subscription.identifier)
            : FetchResult(
                route: 'xiaoyuzhou/$source',
                source: 'local',
                ok: false,
                items: const [],
                error: '不支持的小宇宙来源：$source',
              );
      case SubscriptionPlatform.douban:
        return source == 'statuses'
            ? await douban.fetchUserStatuses(subscription.identifier)
            : FetchResult(
                route: 'douban/$source',
                source: 'local',
                ok: false,
                items: const [],
                error: '不支持的豆瓣来源：$source',
              );
      case SubscriptionPlatform.rss:
        return fetchRssFeed(
          http: http,
          route: 'rss/${subscription.identifier}',
          url: subscription.identifier,
          source: 'local',
        );
    }
  }

  String _friendlyError(Object error) {
    var text = error.toString();
    for (final prefix in const ['Bad state: ', 'Exception: ', 'StateError: ']) {
      if (text.startsWith(prefix)) text = text.substring(prefix.length);
    }
    return text;
  }
}
