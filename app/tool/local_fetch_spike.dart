// ReadHub local scraping feasibility spike.
//
// Pure Dart (SDK libraries only) so it runs without `pub get`. It performs
// direct requests from the current machine/device to Zhihu, Bilibili and RSS,
// then compares the parsed items with the local RSSHub instance.
//
// Usage:
//   dart app/tool/local_fetch_spike.dart self-test
//   dart app/tool/local_fetch_spike.dart all \
//     --env-file /home/sam/Desktop/readhub/.env \
//     --rsshub-env /home/sam/Desktop/readhub/config/rsshub.env \
//     --zhihu xiao-peng-61-47 --zhihu di-da-chui --bilibili 293191032 \
//     --rss https://hnrss.org/frontpage
//
// Cookie values are read from the env files and never printed. Connections
// are always DIRECT (no 1080 proxy).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'src/spike_bilibili.dart';
import 'src/spike_compare.dart';
import 'src/spike_crypto.dart';
import 'src/spike_env.dart';
import 'src/spike_http.dart';
import 'src/spike_models.dart';
import 'src/spike_rss.dart';
import 'src/spike_zhihu.dart';

const List<String> _defaultZhihuIds = ['xiao-peng-61-47', 'di-da-chui'];
const List<String> _defaultBilibiliUids = ['293191032'];
// extraFeeds is empty in config/feeds.yaml; use a public feed to exercise the
// generic RSS path. Pass --rss <url> to test any other feed.
const List<String> _defaultRssUrls = ['https://hnrss.org/frontpage'];

class _Args {
  String command = 'all';
  String dotenvPath = '.env';
  String rsshubEnvPath = 'config/rsshub.env';
  String rsshubBase = 'http://127.0.0.1:1200';
  final List<String> zhihuIds = [];
  final List<String> bilibiliUids = [];
  final List<String> rssUrls = [];
  final List<String> positionals = [];
  String? jsonOut;
  bool compareWithRsshub = true;
  bool includeDefaults = true;
}

_Args _parseArgs(List<String> argv) {
  final args = _Args();
  var sawCommand = false;
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    String next(String flag) {
      if (i + 1 >= argv.length) {
        stderr.writeln('missing value for $flag');
        exit(64);
      }
      return argv[++i];
    }

    switch (a) {
      case '--env-file':
        args.dotenvPath = next(a);
        break;
      case '--rsshub-env':
        args.rsshubEnvPath = next(a);
        break;
      case '--rsshub-base':
        args.rsshubBase = next(a);
        break;
      case '--zhihu':
      case '--zhihu-id':
        args.zhihuIds.add(next(a));
        args.includeDefaults = false;
        break;
      case '--bilibili':
      case '--bilibili-uid':
        args.bilibiliUids.add(next(a));
        args.includeDefaults = false;
        break;
      case '--rss':
        args.rssUrls.add(next(a));
        args.includeDefaults = false;
        break;
      case '--json-out':
        args.jsonOut = next(a);
        break;
      case '--no-rsshub':
        args.compareWithRsshub = false;
        break;
      case '--include-defaults':
        args.includeDefaults = true;
        break;
      case '-h':
      case '--help':
        _printHelp();
        exit(0);
      default:
        if (a.startsWith('--')) {
          stderr.writeln('unknown option: $a');
          _printHelp();
          exit(64);
        }
        if (!sawCommand) {
          args.command = a;
          sawCommand = true;
        } else {
          args.positionals.add(a);
        }
    }
  }
  return args;
}

void _printHelp() {
  stdout.writeln('''
ReadHub local scraping spike (pure Dart, no pub dependencies)

Commands:
  all              Fetch all selected routes and compare with RSSHub (default)
  zhihu <id>       Fetch zhihu activities, answers, posts, pins for one id
  bilibili <uid>   Fetch bilibili dynamic, video, article for one uid
  rss <url>        Fetch and parse an arbitrary RSS/Atom URL
  self-test        Check crypto vectors only

Options:
  --env-file PATH       .env file containing ZHIHU_COOKIES (default: .env)
  --rsshub-env PATH     rsshub.env containing BILIBILI_COOKIE_* (default: config/rsshub.env)
  --rsshub-base URL     Local RSSHub base (default: http://127.0.0.1:1200)
  --zhihu ID            Zhihu author id; repeatable
  --bilibili UID        Bilibili uid; repeatable
  --rss URL             RSS/Atom URL; repeatable
  --json-out PATH       Write machine-readable JSON report (no cookie values)
  --no-rsshub           Skip RSSHub comparison requests
  -h, --help            Show this help

If no --zhihu/--bilibili/--rss is passed, the current subscriptions observed
in data/readhub.db and config/feeds.yaml are used:
  zhihu: xiao-peng-61-47, di-da-chui (activities)
  bilibili: 293191032 (dynamic)
  rss: https://hnrss.org/frontpage (generic smoke test)
''');
}

void _printFetchResult(String label, FetchResult result) {
  stdout.writeln(
    '  $label: ok=${result.ok} http=${result.httpStatus ?? '-'} '
    'items=${result.items.length}'
    '${result.error != null ? ' error=${result.error}' : ''}',
  );
  if (result.feedTitle.isNotEmpty) {
    stdout.writeln('    feedTitle: ${snippet(result.feedTitle, 80)}');
  }
  final meta = result.meta;
  for (final key in [
    'request',
    'endpoint',
    'wbiSigned',
    'cookieMode',
    'signed',
    'headers',
    'requestParams',
  ]) {
    if (meta.containsKey(key)) {
      stdout.writeln('    $key: ${jsonEncode(meta[key])}');
    }
  }
  if (result.items.isNotEmpty) {
    final first = result.items.first;
    stdout.writeln(
      '    firstItem: title="${snippet(first.title, 70)}" '
      'link=${first.link} author="${snippet(first.author, 30)}" '
      'pub=${first.publishedAt?.toUtc().toIso8601String()} '
      'contentChars=${stripHtml(first.content).length}',
    );
  }
}

void _printComparison(Map<String, dynamic> cmp) {
  stdout.writeln(
    '  compare: direct=${cmp['directCount']} rsshub=${cmp['rsshubCount']} '
    'matchedLinks=${cmp['matchedLinks']} directOnly=${cmp['directOnlyLinks']} '
    'rsshubOnly=${cmp['rsshubOnlyLinks']}',
  );
  if ((cmp['matchedLinks'] as int) > 0) {
    stdout.writeln(
      '    matched titleExact=${cmp['matchedTitleExact']} '
      'authorExact=${cmp['matchedAuthorExact']} '
      'pubDateExact=${cmp['matchedPubDateExact']} '
      'pubDateWithin60s=${cmp['matchedPubDateWithin60s']} '
      'maxPubDateDeltaSeconds=${cmp['maxPubDateDeltaSeconds']} '
      'avgContentBigramJaccard=${cmp['avgContentBigramJaccard']}',
    );
    final samples = cmp['samples'] as List<dynamic>? ?? const [];
    for (final s in samples.take(2)) {
      final m = s as Map<String, dynamic>;
      stdout.writeln(
        '    sample: titleEqual=${m['titleEqual']} '
        'delta=${m['pubDateDeltaSeconds']} contentSim=${m['contentBigramJaccard']} '
        'link=${m['link']}',
      );
      stdout.writeln('      directTitle="${m['directTitle']}"');
      stdout.writeln('      rsshubTitle="${m['rsshubTitle']}"');
    }
  }
}

Future<void> main(List<String> argv) async {
  final args = _parseArgs(argv);

  selfTestCrypto();
  selfTestZhihuSignature();

  if (args.command == 'self-test') {
    stdout.writeln('self-test: crypto vectors OK (md5/sha256/hmac-sha256)');
    return;
  }

  // Positional convenience: `zhihu <id>`, `bilibili <uid>`, `rss <url>`.
  if (args.command == 'zhihu' &&
      args.zhihuIds.isEmpty &&
      args.positionals.isNotEmpty) {
    args.zhihuIds.addAll(args.positionals);
    args.includeDefaults = false;
  } else if (args.command == 'bilibili' &&
      args.bilibiliUids.isEmpty &&
      args.positionals.isNotEmpty) {
    args.bilibiliUids.addAll(args.positionals);
    args.includeDefaults = false;
  } else if (args.command == 'rss' &&
      args.rssUrls.isEmpty &&
      args.positionals.isNotEmpty) {
    args.rssUrls.addAll(args.positionals);
    args.includeDefaults = false;
  } else if (args.positionals.isNotEmpty) {
    stderr.writeln(
      'unexpected positional arguments: ${args.positionals.join(' ')}',
    );
    _printHelp();
    exit(64);
  }

  if (args.includeDefaults) {
    if (args.zhihuIds.isEmpty) args.zhihuIds.addAll(_defaultZhihuIds);
    if (args.bilibiliUids.isEmpty) {
      args.bilibiliUids.addAll(_defaultBilibiliUids);
    }
    if (args.rssUrls.isEmpty) args.rssUrls.addAll(_defaultRssUrls);
  }
  if (args.command == 'zhihu') {
    args.bilibiliUids.clear();
    args.rssUrls.clear();
  } else if (args.command == 'bilibili') {
    args.zhihuIds.clear();
    args.rssUrls.clear();
  } else if (args.command == 'rss') {
    args.zhihuIds.clear();
    args.bilibiliUids.clear();
  }

  final env = await SpikeEnv.load(
    dotenvPath: args.dotenvPath,
    rsshubEnvPath: args.rsshubEnvPath,
  );
  final http = DirectHttp();
  final zhihu = ZhihuClient(http: http, cookiesRaw: env.zhihuCookies);
  final bilibili = BilibiliClient(
    http: http,
    configuredCookies: env.bilibiliCookies,
  );

  final report = <String, dynamic>{
    'generatedAt': DateTime.now().toUtc().toIso8601String(),
    'command': args.command,
    'env': {
      'dotenvPath': env.dotenvPath,
      'rsshubEnvPath': env.rsshubEnvPath,
      'warnings': env.warnings,
      'zhihuCookieMode': zhihu.cookieMode,
      'zhihuHasUsableCookiePair': zhihu.hasUsableCookiePair,
      'bilibiliConfiguredCookieCount': env.bilibiliCookies.length,
    },
    'routes': <Map<String, dynamic>>[],
    'rss': <Map<String, dynamic>>[],
  };

  stdout.writeln('== ReadHub local scraping spike ==');
  stdout.writeln('command: ${args.command}');
  stdout.writeln(
    'env: ZHIHU_COOKIES=${zhihu.cookieMode}; '
    'BILIBILI_COOKIE_*=${env.bilibiliCookies.length} configured (values redacted)',
  );
  if (env.warnings.isNotEmpty) {
    for (final w in env.warnings) {
      stdout.writeln('env warning: $w');
    }
  }
  stdout.writeln(
    'network: DIRECT (proxy explicitly bypassed: ${_describeProxyBypass(http)})',
  );
  stdout.writeln('');

  Future<void> recordRoute({
    required String route,
    required Future<FetchResult> directFuture,
    String? rsshubPath,
  }) async {
    stdout.writeln('=== $route ===');
    final direct = await directFuture;
    _printFetchResult('direct', direct);
    FetchResult? rsshubResult;
    if (args.compareWithRsshub && rsshubPath != null) {
      final base = args.rsshubBase.replaceFirst(RegExp(r'/+$'), '');
      rsshubResult = await fetchRssFeed(
        http: http,
        route: route,
        url: '$base$rsshubPath',
        source: 'rsshub',
        userAgent: 'ReadHub/0.1',
      );
      _printFetchResult('rsshub', rsshubResult);
    }
    Map<String, dynamic>? cmp;
    if (rsshubResult != null) {
      cmp = compareFeeds(direct, rsshubResult);
      _printComparison(cmp);
    }
    stdout.writeln('');
    (report['routes'] as List<Map<String, dynamic>>).add({
      'route': route,
      'rsshubPath': rsshubPath,
      'direct': direct.toJson(),
      'rsshub': rsshubResult?.toJson(),
      'compare': cmp,
    });
  }

  for (final id in args.zhihuIds) {
    await recordRoute(
      route: 'zhihu/activities/$id',
      directFuture: zhihu.fetchActivities(id).then((o) => o.result),
      rsshubPath: '/zhihu/people/activities/$id',
    );
    await recordRoute(
      route: 'zhihu/answers/$id',
      directFuture: zhihu.fetchAnswers(id).then((o) => o.result),
      rsshubPath: '/zhihu/people/answers/$id',
    );
    await recordRoute(
      route: 'zhihu/posts/$id',
      directFuture: zhihu.fetchPosts(id).then((o) => o.result),
      rsshubPath: '/zhihu/posts/people/$id',
    );
    await recordRoute(
      route: 'zhihu/pins/$id',
      directFuture: zhihu.fetchPins(id).then((o) => o.result),
      rsshubPath: '/zhihu/people/pins/$id',
    );
  }

  for (final uid in args.bilibiliUids) {
    await recordRoute(
      route: 'bilibili/dynamic/$uid',
      directFuture: bilibili.fetchDynamic(uid),
      rsshubPath: '/bilibili/user/dynamic/$uid',
    );
    await recordRoute(
      route: 'bilibili/video/$uid',
      directFuture: bilibili.fetchVideo(uid),
      rsshubPath: '/bilibili/user/video/$uid',
    );
    await recordRoute(
      route: 'bilibili/article/$uid',
      directFuture: bilibili.fetchArticle(uid),
      rsshubPath: '/bilibili/user/article/$uid',
    );
  }

  for (final url in args.rssUrls) {
    final result = await fetchRssFeed(http: http, route: 'rss/$url', url: url);
    stdout.writeln('=== rss/$url ===');
    _printFetchResult('direct', result);
    if (result.items.isNotEmpty) {
      stdout.writeln(
        '    sample titles: ${result.items.take(3).map((e) => snippet(e.title, 60)).join(' | ')}',
      );
    }
    stdout.writeln('');
    (report['rss'] as List<Map<String, dynamic>>).add(result.toJson());
  }

  if (args.jsonOut != null) {
    final outFile = File(args.jsonOut!);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(report),
    );
    stdout.writeln('json report written: ${args.jsonOut}');
  }

  http.close();
}

String _describeProxyBypass(DirectHttp http) => 'findProxy=DIRECT';
