import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:out_of_cocoon/core/cookie_utils.dart';
import 'package:out_of_cocoon/core/profile_url.dart';
import 'package:out_of_cocoon/core/weibo_search.dart';
import 'package:out_of_cocoon/core/xiaohongshu_search.dart';
import 'package:out_of_cocoon/core/text_match.dart';
import 'package:out_of_cocoon/data/cookie_validator.dart';
import 'package:out_of_cocoon/data/local_fetch/local_bilibili.dart';
import 'package:out_of_cocoon/data/local_fetch/local_douban.dart';
import 'package:out_of_cocoon/data/local_fetch/local_feed_service.dart';
import 'package:out_of_cocoon/data/local_fetch/local_feed_store.dart';
import 'package:out_of_cocoon/data/local_fetch/local_http.dart';
import 'package:out_of_cocoon/data/local_fetch/local_item_mapper.dart';
import 'package:out_of_cocoon/data/local_fetch/local_models.dart';
import 'package:out_of_cocoon/data/local_fetch/local_weibo.dart';
import 'package:out_of_cocoon/data/local_fetch/local_xiaohongshu.dart';
import 'package:out_of_cocoon/data/local_fetch/local_xiaoyuzhou.dart';
import 'package:out_of_cocoon/data/local_fetch/local_zhihu.dart';
import 'package:out_of_cocoon/data/models.dart';
import 'package:out_of_cocoon/data/recommended_sources.dart';

void main() {
  test(
    'profile URLs resolve for weibo, xiaohongshu, xiaoyuzhou and douban',
    () {
      expect(
        detectProfileUrl('https://weibo.com/u/2803301701')?.platform,
        SubscriptionPlatform.weibo,
      );
      expect(
        resolveLocalIdentifier(
          SubscriptionPlatform.weibo,
          'https://m.weibo.cn/u/2803301701',
        ),
        '2803301701',
      );
      expect(
        resolveLocalIdentifier(
          SubscriptionPlatform.xiaohongshu,
          'https://www.xiaohongshu.com/user/profile/5ff0e6500000000001008400?xsec_token=x',
        ),
        '5ff0e6500000000001008400',
      );
      expect(
        resolveLocalIdentifier(
          SubscriptionPlatform.xiaoyuzhou,
          'https://www.xiaoyuzhoufm.com/podcast/5e4ee557418a84a0466737b7?s=x',
        ),
        '5e4ee557418a84a0466737b7',
      );
      expect(
        resolveLocalIdentifier(
          SubscriptionPlatform.douban,
          'https://www.douban.com/people/ahbei/',
        ),
        'ahbei',
      );
      expect(
        resolveLocalIdentifier(SubscriptionPlatform.xiaohongshu, '123456789'),
        '123456789',
      );
      expect(
        resolveLocalIdentifier(
          SubscriptionPlatform.xiaohongshu,
          'https://www.xiaohongshu.com/user/profile/5ff0e6500000000001008400',
        ),
        '5ff0e6500000000001008400',
      );
      expect(
        () =>
            resolveLocalIdentifier(SubscriptionPlatform.xiaohongshu, 'bad id'),
        throwsArgumentError,
      );
    },
  );

  test('canonical URLs and item types for new platforms', () {
    expect(
      canonicalLocalUrl('https://m.weibo.cn/detail/123456?foo=bar'),
      'https://m.weibo.cn/detail/123456',
    );
    expect(
      detectLocalType('https://m.weibo.cn/detail/123456'),
      ItemType.dynamic,
    );
    expect(
      canonicalLocalUrl(
        'https://www.xiaohongshu.com/explore/abc123?xsec_token=t',
      ),
      'https://www.xiaohongshu.com/explore/abc123',
    );
    expect(
      detectLocalType('https://www.xiaohongshu.com/explore/abc123'),
      ItemType.note,
    );
    expect(
      canonicalLocalUrl('https://www.xiaoyuzhoufm.com/episode/e1?s=x'),
      'https://www.xiaoyuzhoufm.com/episode/e1',
    );
    expect(
      detectLocalType('https://www.xiaoyuzhoufm.com/episode/e1'),
      ItemType.podcast,
    );
    expect(
      canonicalLocalUrl(
        'https://www.douban.com/people/1553180/status/10249962893/?_spm_id=x',
      ),
      'https://www.douban.com/people/1553180/status/10249962893',
    );
    expect(
      detectLocalType(
        'https://www.douban.com/people/1553180/status/10249962893',
      ),
      ItemType.dynamic,
    );
    expect(
      inferPlatformFromUrl('https://www.xiaohongshu.com/explore/abc123'),
      SubscriptionPlatform.xiaohongshu,
    );
    expect(
      inferPlatformFromUrl('https://www.xiaoyuzhoufm.com/episode/e1'),
      SubscriptionPlatform.xiaoyuzhou,
    );
    expect(
      inferPlatformFromUrl('https://www.douban.com/people/x/status/1'),
      SubscriptionPlatform.douban,
    );
    expect(
      inferPlatformFromUrl('https://m.weibo.cn/detail/123'),
      SubscriptionPlatform.weibo,
    );
  });

  test('weibo client parses cards and requires a cookie', () async {
    final noCookie = WeiboClient(http: DirectHttp(), cookie: '');
    expect((await noCookie.fetchUserStatuses('2803301701')).ok, isFalse);

    final client = WeiboClient(
      http: DirectHttp(
        client: MockClient((request) async {
          expect(request.headers['Cookie'], contains('SUB='));
          return http.Response(
            jsonEncode({
              'ok': 1,
              'data': {
                'cards': [
                  {
                    'mblog': {
                      'id': '5001',
                      'text': '今天 A股 行情不错 <a>全文</a>',
                      'created_at': 'Wed Dec 16 12:00:00 +0800 2026',
                      'user': {'id': 2803301701, 'screen_name': '测试微博'},
                    },
                  },
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
      cookie: 'SUB=abc; SUBP=def',
    );
    final result = await client.fetchUserStatuses('2803301701');
    expect(result.ok, isTrue);
    expect(result.items, hasLength(1));
    expect(result.items.first.title, contains('A股'));
    expect(result.items.first.author, '测试微博');
    expect(result.items.first.link, 'https://m.weibo.cn/detail/5001');
    expect(
      result.items.first.publishedAt?.toUtc(),
      DateTime.utc(2026, 12, 16, 4),
    );
  });

  test('xiaohongshu client parses SSR initial state notes', () async {
    final client = XiaohongshuClient(
      http: DirectHttp(
        client: MockClient((request) async {
          expect(request.headers['Cookie'], contains('web_session='));
          return http.Response(
            '<html><script>window.__INITIAL_STATE__={"user":{"userPageData":{"nickname":"测试小红薯"},"notes":[[{"noteCard":{"noteId":"note1","displayTitle":"小红书标题","desc":"笔记内容","user":{"nickname":"作者"},"time":1797000000000,"imageList":[{"urlDefault":"https://sns-img.xhscdn.com/a.jpg"}],"cover":{"urlPre":"//sns-img.xhscdn.com/b.jpg"}}}]]}};</script></html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }),
      ),
      cookie: 'web_session=abc; a1=1',
    );
    final result = await client.fetchUserNotes('5ff0e6500000000001008400');
    expect(result.ok, isTrue);
    expect(result.feedTitle, '测试小红薯');
    expect(result.items, hasLength(1));
    expect(result.items.first.title, '小红书标题');
    expect(result.items.first.content, contains('笔记内容'));
    expect(
      result.items.first.content,
      contains('https://sns-img.xhscdn.com/a.jpg'),
    );
    expect(
      result.items.first.content,
      contains('https://sns-img.xhscdn.com/b.jpg'),
    );
    expect(
      result.items.first.link,
      'https://www.xiaohongshu.com/explore/note1',
    );
    final mapped = mapScrapedItem(
      result.items.first,
      sourceName: '作者',
      now: DateTime.utc(2026, 12, 16),
    );
    expect(mapped!.images, [
      'https://sns-img.xhscdn.com/a.jpg',
      'https://sns-img.xhscdn.com/b.jpg',
    ]);
  });

  test('xiaoyuzhou client parses podcast episodes', () async {
    final client = XiaoyuzhouClient(
      http: DirectHttp(
        client: MockClient((request) async {
          return http.Response(
            '<html><script id="__NEXT_DATA__" type="application/json">${jsonEncode({
              'props': {
                'pageProps': {
                  'podcast': {
                    'title': '测试播客',
                    'author': '主播',
                    'episodes': [
                      {'eid': 'ep1', 'title': '第一期', 'description': '播客简介', 'pubDate': '2026-12-15T09:03:44.985Z'},
                    ],
                  },
                },
              },
            })}</script></html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }),
      ),
    );
    final result = await client.fetchEpisodes('5e4ee557418a84a0466737b7');
    expect(result.ok, isTrue);
    expect(result.feedTitle, '测试播客');
    expect(result.items.single.title, '第一期');
    expect(result.items.single.author, '主播');
    expect(
      result.items.single.link,
      'https://www.xiaoyuzhoufm.com/episode/ep1',
    );
  });

  test('douban client resolves user id and parses timeline', () async {
    final client = DoubanClient(
      http: DirectHttp(
        client: MockClient((request) async {
          if (request.url.path.contains('/people/tester/statuses')) {
            return http.Response(
              '<html><script>var __INITIAL_STATE__ = {\n  user: {"loc":{"id":"1"},"name":"测试豆友","id":"12345"},\n  title: "TA的广播"\n};</script></html>',
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            );
          }
          if (request.url.path.contains(
            '/rexxar/api/v2/status/user_timeline/12345',
          )) {
            return http.Response(
              jsonEncode({
                'count': 1,
                'items': [
                  {
                    'status': {
                      'id': '999',
                      'text': '豆瓣广播内容',
                      'title': '',
                      'create_time': '2026-12-16 14:30:41',
                      'url': 'https://www.douban.com/people/12345/status/999/?_spm_id=x',
                      'author': {'name': '测试豆友'},
                    },
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('not found', 404);
        }),
      ),
    );
    expect(await client.fetchProfileName('tester'), '测试豆友');
    final result = await client.fetchUserStatuses('tester');
    expect(result.ok, isTrue);
    expect(result.feedTitle, '测试豆友');
    expect(result.items.single.title, '豆瓣广播内容');
    expect(result.items.single.author, '测试豆友');
    expect(
      result.items.single.publishedAt?.toUtc(),
      DateTime.utc(2026, 12, 16, 6, 30, 41),
    );
  });

  test('weibo cookie validation and xiaohongshu cookie helper', () async {
    expect(hasXiaohongshuSessionCookie('web_session=abc'), isTrue);
    expect(hasXiaohongshuSessionCookie('a1=abc'), isFalse);
    final ok = await validateWeiboCookie(
      cookie: 'SUB=x',
      client: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'data': {
              'login': true,
              'user': {'screen_name': '微博用户'},
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    expect(ok.valid, isTrue);
    expect(ok.account, '微博用户');
    final bad = await validateWeiboCookie(
      cookie: 'SUB=x',
      client: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'data': {'login': false},
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    expect(bad.valid, isFalse);
    expect(bad.expired, isTrue);
  });

  test('bilibili opus helper extracts separate title and body', () async {
    final details = await fetchBilibiliOpusDetails(
      'https://www.bilibili.com/opus/1277898687816663057',
      http: DirectHttp(
        client: MockClient((request) async {
          return http.Response(
            '<html><body><div class="opus-module-title"><div class="opus-module-title__inner">图文标题</div></div>'
            '<div class="opus-module-top__album"><img src="//i0.hdslb.com/bfs/new_dyn/pic.png"></div>'
            '<div class="opus-module-content opus-paragraph-children"><p>图文正文完整内容</p></div></body></html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }),
      ),
    );
    expect(details, isNotNull);
    expect(details!.title, '图文标题');
    expect(details.content, '图文正文完整内容');
    expect(details.images, ['https://i0.hdslb.com/bfs/new_dyn/pic.png']);
  });

  test('mapScrapedItem extracts image URLs from HTML content', () {
    final mapped = mapScrapedItem(
      FeedItem(
        title: '带图的图文',
        link: 'https://www.bilibili.com/opus/1',
        author: '作者',
        content: '<img src="//i0.hdslb.com/bfs/new_dyn/a.png"><p>正文 收起 查看大图 向左旋转 向右旋转 实况 真实内容</p><img src="https://i0.hdslb.com/bfs/new_dyn/b.png">',
      ),
      sourceName: '作者',
      now: DateTime.utc(2026, 12, 16),
    );
    expect(mapped!.images, [
      'https://i0.hdslb.com/bfs/new_dyn/a.png',
      'https://i0.hdslb.com/bfs/new_dyn/b.png',
    ]);
    expect(mapped.content, '正文 真实内容');
    expect(mapped.content, isNot(contains('收起')));
    expect(mapped.content, isNot(contains('查看大图')));
    expect(mapped.content, isNot(contains('实况')));
  });

  test(
    'bilibili dynamic DRAW fetches opus content instead of link text',
    () async {
      final client = BilibiliClient(
        http: DirectHttp(
          client: MockClient((request) async {
            if (request.url.path.contains('/feed/space')) {
              return http.Response(
                jsonEncode({
                  'code': 0,
                  'data': {
                    'items': [
                      {
                        'id_str': '999',
                        'type': 'DYNAMIC_TYPE_DRAW',
                        'modules': {
                          'module_author': {'name': 'UP主', 'face': ''},
                          'module_dynamic': {
                            'desc': {'text': '动态文字'},
                            'major': {
                              'type': 'MAJOR_TYPE_DRAW',
                              'opus': {
                                'jump_url':
                                    'https://www.bilibili.com/opus/12345',
                              },
                            },
                          },
                        },
                      },
                    ],
                  },
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (request.url.path.contains('/opus/12345')) {
              return http.Response(
                '<html><body><div class="opus-module-title">图文标题</div>'
                '<div class="opus-module-top__album"><img src="//i0.hdslb.com/bfs/new_dyn/pic.png"></div>'
                '<div class="opus-module-content"><p>opus完整正文</p></div></body></html>',
                200,
                headers: {'content-type': 'text/html; charset=utf-8'},
              );
            }
            return http.Response('not found', 404);
          }),
        ),
        configuredCookies: const {},
      );
      final result = await client.fetchDynamic('1');
      expect(result.ok, isTrue);
      final item = result.items.single;
      expect(item.content, contains('opus完整正文'));
      expect(
        item.content,
        contains('https://i0.hdslb.com/bfs/new_dyn/pic.png'),
      );
      expect(item.content, isNot(contains('图文地址')));
      final mapped = mapScrapedItem(
        item,
        sourceName: 'UP主',
        now: DateTime.utc(2026, 12, 16),
      );
      expect(mapped!.content, contains('opus完整正文'));
      expect(mapped.images, ['https://i0.hdslb.com/bfs/new_dyn/pic.png']);
    },
  );

  test(
    'bilibili dynamic video parses video metadata instead of raw link',
    () async {
      final client = BilibiliClient(
        http: DirectHttp(
          client: MockClient((request) async {
            if (request.url.path.contains('/feed/space')) {
              return http.Response(
                jsonEncode({
                  'code': 0,
                  'data': {
                    'items': [
                      {
                        'id_str': '888',
                        'type': 'DYNAMIC_TYPE_AV',
                        'modules': {
                          'module_author': {'name': 'UP主', 'face': ''},
                          'module_dynamic': {
                            'desc': {'text': '动态说明'},
                            'major': {
                              'type': 'MAJOR_TYPE_ARCHIVE',
                              'archive': {
                                'aid': '123',
                                'bvid': 'BV1test',
                                'title': '视频标题',
                                'desc': '动态里的简介',
                                'cover':
                                    'http://i0.hdslb.com/bfs/archive/cover.jpg',
                              },
                            },
                          },
                        },
                      },
                    ],
                  },
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (request.url.path.contains('/x/web-interface/view')) {
              return http.Response(
                jsonEncode({
                  'code': 0,
                  'data': {
                    'title': '视频标题',
                    'desc': '接口返回的视频简介',
                    'pic': 'http://i0.hdslb.com/bfs/archive/cover.jpg',
                  },
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
            return http.Response('not found', 404);
          }),
        ),
        configuredCookies: const {},
      );
      final result = await client.fetchDynamic('1');
      expect(result.ok, isTrue);
      final item = result.items.single;
      expect(item.content, contains('接口返回的视频简介'));
      expect(
        item.content,
        contains('https://i0.hdslb.com/bfs/archive/cover.jpg'),
      );
      expect(item.content, isNot(contains('视频地址')));
      expect(item.content, isNot(contains('<iframe')));
    },
  );

  test(
    'preserves paragraph line breaks and formats legacy single-line body',
    () {
      final mapped = mapScrapedItem(
        FeedItem(
          title: '多段内容',
          link: 'https://www.zhihu.com/p/1',
          author: '作者',
          content: '<p>第一段内容。</p><p>第二段内容。<br>第三行内容。</p>',
        ),
        sourceName: '作者',
        now: DateTime.utc(2026, 12, 16),
      );
      expect(mapped!.content, '第一段内容。\n\n第二段内容。\n第三行内容。');

      final legacy =
          '这是旧缓存里的一整行文字，没有换行。它其实包含很多句子。'
          '第二句话继续说明问题，应该被分成新的段落。'
          '第三句话补充更多细节，让阅读更舒服。'
          '第四句话作为结尾，也应该单独成段。';
      final formatted = formatDetailBody(legacy);
      expect(formatted, contains('\n\n'));
    },
  );

  test('zhihu activities follow paging.next when cookie is present', () async {
    Map<String, dynamic> activity(String id, String title) => {
      'actor': {'name': '测试作者'},
      'action_text': '回答了问题',
      'created_time': 1790000000,
      'target': {
        'type': 'answer',
        'id': id,
        'question': {'id': 'q$id', 'title': title},
        'author': {'name': '测试作者'},
        'content': '<p>正文 $id</p>',
      },
    };
    var requests = 0;
    final client = ZhihuClient(
      http: DirectHttp(
        client: MockClient((request) async {
          requests++;
          final isSecondPage = request.url.queryParameters['offset'] == '1';
          final payload = isSecondPage
              ? {
                  'data': [activity('2', '第二个回答')],
                  'paging': {'is_end': true},
                }
              : {
                  'data': [activity('1', '第一个回答')],
                  'paging': {
                    'is_end': false,
                    'next': 'https://www.zhihu.com/api/v3/moments/tester/activities?limit=5&offset=1',
                  },
                };
          return http.Response(
            jsonEncode(payload),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
      cookiesRaw: 'd_c0=test; __zse_ck=test; z_c0=test',
    );
    final result = await client.fetchActivities('tester');
    expect(result.result.ok, isTrue);
    expect(result.result.items, hasLength(2));
    expect(result.meta['pagesFetched'], 2);
    expect(requests, 2);
  });

  test('finds Xiaohongshu profile from search userLists by red id', () {
    final lists = [
      {
        'userInfo': {
          'userId': '5ff0e6500000000001008400',
          'redId': '123456789',
          'nickname': '测试小红薯',
          'xsecToken': 'token-abc',
        },
      },
      {
        'userId': '5ff0e6500000000001008401',
        'redId': '987654321',
        'nickname': '另一个人',
      },
    ];
    final match = findXiaohongshuUser(lists, '123456789');
    expect(match, isNotNull);
    expect(match!.userId, '5ff0e6500000000001008400');
    expect(match.name, '测试小红薯');
    expect(match.xsecToken, 'token-abc');
    expect(findXiaohongshuUser(lists, 'not-found'), isNull);
  });

  test('finds Xiaohongshu profile from visible search result cards', () {
    final match = findXiaohongshuUserFromCards([
      {
        'id': '5ff0e6500000000001008400',
        'text': '测试小红薯\n小红书号：123456789',
        'name': '测试小红薯',
        'href': '/user/profile/5ff0e6500000000001008400?xsec_token=abc&xsec_source=pc_search',
      },
      {
        'id': '5ff0e6500000000001008401',
        'text': '别人\n小红书号：999',
        'href': '/user/profile/5ff0e6500000000001008401',
      },
    ], '123456789');
    expect(match?.userId, '5ff0e6500000000001008400');
    expect(match?.name, '测试小红薯');
    expect(match?.xsecToken, 'abc');
    expect(findXiaohongshuUserFromCards(const [], '123456789'), isNull);
  });

  test('resolves Weibo usernames and profile URLs', () {
    expect(
      resolveLocalIdentifier(SubscriptionPlatform.weibo, '2803301701'),
      '2803301701',
    );
    expect(resolveLocalIdentifier(SubscriptionPlatform.weibo, '@人民日报'), '人民日报');
    expect(
      resolveLocalIdentifier(
        SubscriptionPlatform.weibo,
        'https://weibo.com/n/%E4%BA%BA%E6%B0%91%E6%97%A5%E6%8A%A5',
      ),
      '人民日报',
    );
    expect(
      resolveLocalIdentifier(
        SubscriptionPlatform.weibo,
        'https://m.weibo.cn/u/2803301701',
      ),
      '2803301701',
    );
    expect(
      () => resolveLocalIdentifier(SubscriptionPlatform.weibo, 'bad name!'),
      throwsArgumentError,
    );
    expect(
      extractWeiboUidFromUrl('https://m.weibo.cn/u/2803301701'),
      '2803301701',
    );
    final match = findWeiboUserFromCards([
      {
        'id': '123456789',
        'text': '其他用户',
        'href': 'https://m.weibo.cn/u/123456789',
      },
      {'id': '2803301701', 'text': '人民日报', 'href': '/u/2803301701'},
    ], '人民日报');
    expect(match?.uid, '2803301701');
  });

  test('finds Weibo user in mobile search API payload', () {
    final payload = {
      'ok': 1,
      'data': {
        'cards': [
          {
            'card_group': [
              {
                'user': {'id': 123456789, 'screen_name': '其他用户'},
              },
              {
                'user': {'id': 2803301701, 'screen_name': '人民日报'},
              },
            ],
          },
        ],
      },
    };
    final match = findWeiboUserInPayload(payload, '人民日报');
    expect(match?.uid, '2803301701');
    expect(match?.name, '人民日报');
    expect(findWeiboUserInPayload(payload, '不存在'), isNull);
  });

  test('Xiaohongshu imageList also accepts plain URL strings', () {
    final mapped = mapScrapedItem(
      FeedItem(
        title: '带图笔记',
        link: 'https://www.xiaohongshu.com/explore/note9',
        author: '作者',
        content: '正文<img src="https://sns-img.xhscdn.com/1.jpg"><img src="//sns-img.xhscdn.com/2.jpg">',
      ),
      sourceName: '作者',
      now: DateTime.utc(2026, 12, 16),
    );
    expect(mapped!.images, [
      'https://sns-img.xhscdn.com/1.jpg',
      'https://sns-img.xhscdn.com/2.jpg',
    ]);
  });

  test('resolves Weibo short domain URL without /n/ or scheme', () {
    expect(
      resolveLocalIdentifier(SubscriptionPlatform.weibo, 'www.weibo.com/人民日报'),
      '人民日报',
    );
    expect(
      resolveLocalIdentifier(
        SubscriptionPlatform.weibo,
        'https://weibo.com/人民日报',
      ),
      '人民日报',
    );
  });

  test('WeiboClient resolves username via profile URL redirect', () async {
    final client = WeiboClient(
      http: DirectHttp(
        client: MockClient((request) async {
          expect(request.headers['Cookie'], contains('SUB='));
          if (request.url.host == 'weibo.com' &&
              request.url.path.startsWith('/n/')) {
            return http.Response(
              '',
              302,
              headers: {'location': 'https://weibo.com/u/2803301701'},
            );
          }
          return http.Response('not found', 404);
        }),
      ),
      cookie: 'SUB=abc; SUBP=def',
    );
    final match = await client.resolveUsername('weibo_user');
    expect(match?.uid, '2803301701');
  });

  test('Weibo username resolution returns null on login redirect', () async {
    final client = WeiboClient(
      http: DirectHttp(
        client: MockClient((request) async {
          return http.Response(
            '',
            302,
            headers: {
              'location': 'https://passport.weibo.com/sso/signin?url=xxx',
            },
          );
        }),
      ),
      cookie: 'SUB=abc; SUBP=def',
    );
    expect(await client.resolveUsername('weibo_user'), isNull);
  });

  test('Weibo client keeps recent image-only posts with pictures', () async {
    final client = WeiboClient(
      http: DirectHttp(
        client: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'ok': 1,
              'data': {
                'cards': [
                  {
                    'mblog': {
                      'id': '5002',
                      'text': '',
                      'created_at': 'Wed Dec 16 12:00:00 +0800 2026',
                      'user': {'id': 2803301701, 'screen_name': '测试微博'},
                      'pics': [
                        {
                          'url': 'http://wx1.sinaimg.cn/orj360/a.jpg',
                          'large': {
                            'url': 'https://wx1.sinaimg.cn/large/a.jpg',
                          },
                        },
                      ],
                    },
                  },
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
      cookie: 'SUB=abc; SUBP=def',
    );
    final result = await client.fetchUserStatuses('2803301701');
    expect(result.ok, isTrue);
    expect(result.items, hasLength(1));
    final mapped = mapScrapedItem(
      result.items.single,
      sourceName: '测试微博',
      now: DateTime.utc(2026, 12, 16),
    );
    expect(mapped!.title, '[图片]');
    expect(mapped.images, ['https://wx1.sinaimg.cn/large/a.jpg']);
  });

  test('filtered local refresh only fetches the selected platform', () async {
    final requested = <String>[];
    final directHttp = DirectHttp(
      client: MockClient((request) async {
        requested.add('${request.url.host}${request.url.path}');
        if (request.url.host == 'www.xiaoyuzhoufm.com') {
          return http.Response(
            '<html><script id="__NEXT_DATA__" type="application/json">${jsonEncode({
              'props': {
                'pageProps': {
                  'podcast': {
                    'title': '测试播客',
                    'author': '主播',
                    'episodes': [
                      {'eid': 'ep1', 'title': '第一期', 'description': '简介', 'pubDate': '2026-12-15T09:03:44.985Z'},
                    ],
                  },
                },
              },
            })}</script></html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }
        return http.Response('not found', 404);
      }),
    );
    final service = LocalFeedService(
      http: directHttp,
      cookieReader: (_) async => null,
    );
    final current = LocalFeedSnapshot(
      subscriptions: const [
        Subscription(
          id: 'xyz',
          platform: SubscriptionPlatform.xiaoyuzhou,
          name: '测试播客',
          identifier: '5e4ee557418a84a0466737b7',
          sources: ['episodes'],
          includeTypes: [],
          enabled: true,
        ),
        Subscription(
          id: 'douban',
          platform: SubscriptionPlatform.douban,
          name: '豆友',
          identifier: 'tester',
          sources: ['statuses'],
          includeTypes: [],
          enabled: true,
        ),
      ],
    );
    final result = await service.refresh(
      current: current,
      platform: SubscriptionPlatform.xiaoyuzhou,
    );
    expect(result.items, hasLength(1));
    expect(result.items.first.title, '第一期');
    expect(requested, [
      'www.xiaoyuzhoufm.com/podcast/5e4ee557418a84a0466737b7',
    ]);
    expect(result.subscriptions, hasLength(2));
    expect(result.platformSyncAt.keys, [SubscriptionPlatform.xiaoyuzhou]);
  });

  test('full refresh records only successful platforms', () async {
    final directHttp = DirectHttp(
      client: MockClient((request) async {
        if (request.url.host == 'www.xiaoyuzhoufm.com') {
          return http.Response(
            '<html><script id="__NEXT_DATA__" type="application/json">${jsonEncode({
              'props': {
                'pageProps': {
                  'podcast': {
                    'title': '测试播客',
                    'author': '主播',
                    'episodes': [
                      {'eid': 'ep1', 'title': '第一期', 'description': '简介', 'pubDate': '2026-12-15T09:03:44.985Z'},
                    ],
                  },
                },
              },
            })}</script></html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }
        return http.Response('not found', 404);
      }),
    );
    final service = LocalFeedService(
      http: directHttp,
      cookieReader: (_) async => null,
    );
    final current = LocalFeedSnapshot(
      subscriptions: const [
        Subscription(
          id: 'xyz',
          platform: SubscriptionPlatform.xiaoyuzhou,
          name: '测试播客',
          identifier: '5e4ee557418a84a0466737b7',
          sources: ['episodes'],
          includeTypes: [],
          enabled: true,
        ),
        Subscription(
          id: 'douban',
          platform: SubscriptionPlatform.douban,
          name: '豆友',
          identifier: 'mumudancing',
          sources: ['statuses'],
          includeTypes: [],
          enabled: true,
        ),
      ],
      platformSyncAt: {SubscriptionPlatform.douban: DateTime.utc(2026, 12, 15)},
    );
    final now = DateTime.utc(2026, 12, 16, 12);
    final result = await service.refresh(current: current, now: now);
    expect(result.platformSyncAt[SubscriptionPlatform.xiaoyuzhou], now);
    expect(
      result.platformSyncAt.containsKey(SubscriptionPlatform.douban),
      isFalse,
    );
    expect(result.errors, isNotEmpty);
  });

  test('rejects generic Xiaohongshu search labels as nickname', () {
    expect(sanitizeXiaohongshuNickname('全部'), '');
    expect(sanitizeXiaohongshuNickname(' 用户 '), '');
    expect(sanitizeXiaohongshuNickname('测试小红薯'), '测试小红薯');
    final match = findXiaohongshuUser([
      {
        'userInfo': {
          'userId': '5ff0e6500000000001008400',
          'redId': '123456789',
          'nickname': '全部',
        },
      },
    ], '123456789');
    expect(match?.userId, '5ff0e6500000000001008400');
    expect(match?.name, '');
  });

  test('Chinese Weibo nicknames skip /n/ redirect resolution', () async {
    var requests = 0;
    final client = WeiboClient(
      http: DirectHttp(
        client: MockClient((request) async {
          requests++;
          return http.Response('', 404);
        }),
      ),
      cookie: 'SUB=abc; SUBP=def',
    );
    expect(await client.resolveUsername('人民日报'), isNull);
    expect(requests, 0);
    expect(canUseWeiboVanityPath('人民日报'), isFalse);
    expect(canUseWeiboVanityPath('weibo_user'), isTrue);
  });

  test('sanitizes generic Weibo search labels from card nickname', () {
    expect(sanitizeWeiboNickname('全部'), '');
    expect(sanitizeWeiboNickname('人民日报'), '人民日报');
    final match = findWeiboUserFromCards([
      {
        'id': '2803301701',
        'name': '全部',
        'text': '人民日报 粉丝 1.2亿',
        'href': 'https://weibo.com/u/2803301701',
      },
    ], '人民日报');
    expect(match?.uid, '2803301701');
  });

  test('recommended collections are login-free valid subscription bundles', () {
    expect(kRecommendedCollections.length, greaterThanOrEqualTo(4));
    expect(kRecommendedCollections.every((c) => c.loginFree), isTrue);
    expect(kRecommendedCollections.every((c) => c.items.isNotEmpty), isTrue);
    for (final collection in kRecommendedCollections) {
      for (final source in collection.items) {
        expect(
          resolveLocalIdentifier(source.platform, source.identifier),
          source.identifier,
        );
        expect(source.name.trim(), isNotEmpty);
      }
    }
  });

  test(
    'validateSession detects expired Zhihu and Xiaohongshu cookies',
    () async {
      final zhihuExpired = await ZhihuClient(
        http: DirectHttp(
          client: MockClient(
            (request) async => http.Response('unauthorized', 401),
          ),
        ),
        cookiesRaw: 'd_c0=a; __zse_ck=b; z_c0=c',
      ).validateSession();
      expect(zhihuExpired, isFalse);
      final zhihuValid = await ZhihuClient(
        http: DirectHttp(
          client: MockClient(
            (request) async => http.Response(
              jsonEncode({'id': 'u1', 'name': '测试用户'}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            ),
          ),
        ),
        cookiesRaw: 'd_c0=a; __zse_ck=b; z_c0=c',
      ).validateSession();
      expect(zhihuValid, isTrue);
      final zhihuMissing = await ZhihuClient(
        http: DirectHttp(),
        cookiesRaw: 'd_c0=a',
      ).validateSession();
      expect(zhihuMissing, isFalse);

      final xhsExpired = await XiaohongshuClient(
        http: DirectHttp(
          client: MockClient(
            (request) async => http.Response(
              '<script>window.__INITIAL_STATE__={"user":{"loggedIn":false}};</script>',
              200,
            ),
          ),
        ),
        cookie: 'web_session=abc',
        allowWebViewFallback: false,
      ).validateSession();
      expect(xhsExpired, isFalse);
      final xhsValid = await XiaohongshuClient(
        http: DirectHttp(
          client: MockClient(
            (request) async => http.Response(
              '<script>window.__INITIAL_STATE__={"user":{"loggedIn":true}};</script>',
              200,
            ),
          ),
        ),
        cookie: 'web_session=abc',
        allowWebViewFallback: false,
      ).validateSession();
      expect(xhsValid, isTrue);
    },
  );
}
