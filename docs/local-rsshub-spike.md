# ReadHub 本地直连抓取 Spike 报告

日期：2026-12-15（环境日期）
范围：可行性验证（spike），未改后端、未改生产服务、未部署。

## 1. 结论先行

**部分可行（qualified yes）。**

- **可直接用原生 Dart 替代 RSSHub 的路由**：B站 `user/dynamic`、`user/video`、`user/article`（需要用户提供 B站登录 Cookie）以及知乎 `people/pins`、任意 RSS。原型与 RSSHub 对同一数据的返回在链接集合、标题、作者、发布时间、正文摘要上基本一致。
- **当前不可用原生 Dart 替代的路由**：知乎 `people/activities`、`people/answers`、`posts/people`。仓库 `.env` 中 `ZHIHU_COOKIES` 为空，知乎接口返回 403/401；RSSHub 的 `activities` 目前依靠 Playwright 浏览器会话才能成功，`answers/posts` 在 RSSHub 里本身也已 503。原生 Dart 无法执行知乎的 `__zse_ck` 浏览器挑战，除非常驻有效登录 Cookie（未获得，故带 Cookie 的成功路径未做端到端验证）。
- **B站动态并不是 WBI 签名路由**：实测 RSSHub 和本原型都只带完整登录 Cookie + `dm_img_*` 指纹参数，没有 `w_rid/wts`，返回 13 条。真正需要 WBI 的是 `user/video`（`/x/space/wbi/arc/search`）。
- **Flutter Web 不能直接抓知乎/B站**：浏览器 CORS、第三方 Cookie 限制和不透明 Origin/Referer 会导致请求失败；直连抓取只适合 Android/iOS 原生端。Web 端需继续走后端或不做该功能。
- **最大稳定性风险**：Cookie 过期/风控（B站 -352/-412/-799、知乎 40362）、知乎浏览器挑战、B站 WBI 密钥轮换与 HTML 结构变化；以及 App 后台调度无法保证每小时执行、单页条数限制导致漏内容。

## 2. 测试环境与网络

- 原型位置：`app/tool/local_fetch_spike.dart` + `app/tool/src/*.dart`，纯 Dart SDK 依赖（`dart:io`/`convert`/`math`），无需 `pub get`；`app/tool` 通过 `dart analyze`（无问题）。
- Dart：3.14.3（`/home/sam/development/flutter/bin/cache/dart-sdk/bin/dart`）。本 worktree 沙箱对 Flutter 安装目录只读，所以 `flutter`/`dart` 包装脚本会尝试写缓存失败；直接调用 SDK 的 `dart` 可正常运行（正常环境用 `dart` 即可）。
- RSSHub：本机 `http://127.0.0.1:1200`，容器 `readhub-rsshub`（`ghcr.io/diygod/rsshub:chromium-bundled`，Redis 缓存，路由缓存 300s）。
- 网络直连验证：
  - 环境无 `HTTP_PROXY/HTTPS_PROXY`；Dart `HttpClient.findProxy` 强制 `DIRECT`，测试未走 1080。
  - 本机直连出口为广东移动住宅/移动网络（`120.238.*.*`）；通过 `127.0.0.1:1080` 出口为海外 VPS（`45.32.*.*`），两者不同，确认本机直连走的是住宅/移动网络而非代理。
- Android 设备：`adb devices` 输出为空（无连接设备），因此**只完成了本机同 IP 的直连验证，未做 Android 真机/模拟器网络验证**。
- Cookie 读取：
  - `/home/sam/Desktop/readhub/.env` 的 `ZHIHU_COOKIES` 为空（长度 0）。
  - `/home/sam/Desktop/readhub/config/rsshub.env` 有 1 个 `BILIBILI_COOKIE_123456`（后缀只是标签，不要求等于 UID；值含 `SESSDATA` 等完整 Cookie，长度 2381）。原型只读不打印，任何输出和本文档都不包含完整 Cookie/密钥。

## 3. 各路由真实请求与实测对照

所有直连测试均为住宅 IP 直连。对比对象是同一订阅/UID 的本机 RSSHub 输出。

| 路由 | 实际请求（方法 + endpoint） | 必需 headers / Cookie / 签名 | 分页 / 单次条数 | 直连 Dart 实测 | RSSHub 实测 | 对比结果 |
|---|---|---|---|---|---|---|
| 知乎 `people/activities` | `GET https://www.zhihu.com/api/v3/moments/{id}/activities?limit=5&desktop=true&ws_qiangzhisafe=0` | Chrome UA、`Referer: https://www.zhihu.com/people/{id}`、`Accept`、`x-api-version: 3.0.91`、`x-zse-96: 2.0_*`、`x-app-za: OS=Web`、`x-zse-93: 101_3_3.0`；Cookie 需 `d_c0` + `__zse_ck`（或无 Cookie 时 RSSHub 起 Playwright） | 无分页；`limit=5` 实际返回 7–9 条 | ❌ HTTP 403 `code=40353`“请您登录后查看更多专业优质内容” | ✅ 200，9 条（派大星皮皮）/ 7 条（我在阳台晒腊肉），Playwright 路径约 3.8–6s | 无法对比；直连 0 条，RSSHub 有完整数据 |
| 知乎 `people/answers` | `GET https://www.zhihu.com/api/v4/members/{id}/answers?limit=7&include=data[*].is_normal,content` | 同上（签名 + Cookie） | 无分页；`limit=7` | ❌ HTTP 403 `code=40362` 风控限制（无 Cookie 时 401 `code=602 AuthenticationInvalidClient`） | ❌ HTTP 503（日志：Playwright API 请求 401） | 两边都失败 |
| 知乎 `posts/people` | `GET https://www.zhihu.com/api/v4/members/{id}`，再 `GET .../articles?include=...&offset=0&limit=20&sort_by=created` | 同上（签名 + Cookie） | 无分页；`limit=20` | ❌ profile 请求 HTTP 403 `code=40353` | ❌ HTTP 503（缺有效知乎 Cookie） | 两边都失败 |
| 知乎 `people/pins` | `GET https://api.zhihu.com/pins/{id}/moments?limit=10&offset=0` | Chrome UA、`Referer: https://www.zhihu.com/people/{id}`、`Accept`；**无需 Cookie、无需签名** | 无分页；`limit=10`，响应有 `paging.next` | ✅ 200，10 条（两个作者） | ✅ 200，10 条/作者 | ✅ 10/10 链接；标题、作者、发布时间完全一致；正文相似度 1.0 |
| B站 `user/dynamic` | `GET https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/space?offset=&host_mid={uid}&platform=web&features=itemOpusStyle,listOnlyfans,opusBigCover,onlyfansVote&dm_img_list=...&dm_img_str=...&dm_cover_img_str=...&dm_img_inter=...` | Chrome UA、`Referer: https://space.bilibili.com/{uid}/`（实测带完整 Cookie 时省略 Referer 也可 200）、**完整登录 Cookie**（`SESSDATA` 等）；无 WBI 签名；`dm_img_*` 指纹参数 | 首屏，响应带 `has_more`/`offset`，本次 13 条 | ✅ 200 `code=0`，13 条 | ✅ 200，13 条 | ✅ 13/13 链接；标题 12/13 完全一致（1 条 RSSHub 按 150 字截断加 `...`）；作者 13/13；发布时间 13/13 完全一致；正文相似度 1.0；顺序不同（API 首个是 2024 年旧置顶项，按链接集合对齐） |
| B站 `user/video` | `GET https://api.bilibili.com/x/space/wbi/arc/search?mid={uid}&ps=30&tid=0&pn=1&keyword=&order=pubdate&platform=web&web_location=1550101&order_avoided=true&dm_img_*...&w_rid={md5}&wts={ts}` | Chrome UA、`Referer: https://space.bilibili.com/{uid}`、`Origin: https://space.bilibili.com`、**完整 Cookie**；**WBI 签名**（mixin key 来自 `GenWebTicket` 的 `nav.img/sub`，或 `nav` 的 `wbi_img`；`w_rid=md5(sortedEncodedQuery+"&wts="+wts+mixin)`） | `ps=30, pn=1` 仅第一页；本次 30 条 | ✅ 200 `code=0`，30 条（WBI 首路径成功，未触发 fallback） | ✅ 200，30 条 | ✅ 30/30 链接；标题、作者、发布时间完全一致；正文相似度 1.0 |
| B站 `user/article` | 列表 `GET https://api.bilibili.com/x/polymer/web-dynamic/v1/opus/feed/space?host_mid={uid}`；再逐条 `GET https://www.bilibili.com/opus/{id}` | 列表：Chrome UA、`Referer: .../article`，**实测无需 Cookie**；详情页：Chrome UA、`Referer`、Cookie（RSSHub 传 Cookie，但实测无 Cookie 也 200） | RSSHub 只取列表当前返回项（本次 3 条），逐条抓详情页 | ✅ 200，3 条 | ✅ 200，3 条 | ✅ 3/3 链接；正文相似度 1.0；发布时间 3/3 完全一致（`__INITIAL_STATE__` 中 `pub_ts`）；标题 2/3（1 条 RSSHub 截断到 150 字）；作者直连有用户名、RSSHub 为空（直连更完整） |
| 任意 RSS | `GET <feed-url>` | 普通 UA + `Accept: application/rss+xml, application/xml, text/xml, */*`；无 Cookie/签名 | 由 feed 决定；测试 `https://hnrss.org/frontpage` 20 条 | ✅ 200，20 条，标题/链接/作者/pubDate（含 `+0000` 时区）解析正常 | 无需对比（ReadHub 的 extraFeeds 本来就是后端直连） | ✅ 可用 |

### 3.1 知乎额外实测与失败证据

- **无 Cookie 直接请求**：
  - `activities`：HTTP 403 `{"error":{"message":"请求参数异常，请升级客户端后重试。","code":10003}}`。
  - `answers`/`articles`：HTTP 401 `{"error":{"message":"第三方应用独立请求时，无此操作权限","code":602,"name":"AuthenticationInvalidClient"}}`。
- **用 `/explore` 获取访客 `d_c0` 后按 RSSHub 算法签名**：
  - 原型实现了 RSSHub 的 `x-zse-96` 算法（含 `x-api-version`/`x-app-za`/`x-zse-93`），并用固定随机首字节与容器内打包 JS 做已知答案对比，结果一致（见 `selfTestZhihuSignature`）。
  - 但只有访客 `d_c0`、没有 `__zse_ck` 时：`activities` 返回 403 `code=40353`，`answers` 返回 403 `code=40362`；仍不可用。
- **知乎浏览器挑战**：访问 `https://www.zhihu.com/people/{id}` 返回 403 HTML，含 `<meta id="zh-zse-ck" content="...">` 和脚本 `https://static.zhihu.com/zse-ck/v4/...js`；脚本把 `__zse_ck` 设为 `__g.ck + '-' + meta.content`。仅用脚本里的固定默认前缀拼接 meta 内容仍被 403 拒绝，说明需要真实浏览器执行挑战（RSSHub 就是用 Playwright 完成这一步）。
- **xhu 第三方路由**（RSSHub 中还有 `/zhihu/xhu/...`，走 `api.zhihuvvv.workers.dev`）本次未采用，因为它不是直连知乎、依赖第三方代理，不解决手机直连目标。

### 3.2 B站额外实测与风控表现

- `dynamic`：
  - 完整配置 Cookie + `dm_img_*`：HTTP 200 `code=0`，13 条。
  - 无 Cookie（带或不带 `dm_img_*`）：HTTP **412** `{"code":-412,"message":"request was banned"}`。
  - 仅访客 Cookie（`/x/frontend/finger/spi` 的 `buvid3/buvid4/b_nut/_uuid/b_lsid/buvid_fp` + `GenWebTicket` 的 `bili_ticket`）：HTTP 200 但 `code=-352`（风控校验），无数据。本环境下访客 Cookie 不足以抓动态，**必须登录 Cookie**。
  - 完整 Cookie 但不带 `Referer` 实测同样 200 `code=0`；原型仍按 RSSHub 带上 Referer。
- `video`：
  - WBI 签名 + 完整 Cookie：HTTP 200 `code=0`，30 条。
  - 不签名（同 URL 去掉 `w_rid/wts`，带 Cookie）：HTTP 200 `code=-403`“访问权限不足”。
  - 签名但无 Cookie：HTTP **412** `code=-412` `request was banned`。
  - 旧接口 `/x/space/arc/search`（带 Cookie）：HTTP 200 `code=-799`“请求过于频繁，请稍后再试”。
  - `GenWebTicket`：`POST https://api.bilibili.com/bapis/bilibili.api.ticket.v1.Ticket/GenWebTicket?key_id=ec02&hexsign={hmac}&context[ts]={ts}&csrf=`，`hexsign = HMAC-SHA256(key="XgwSnGZ1p", msg="ts{ts}")`；无需 Cookie，返回临时票据和 WBI `nav.img/sub`。RSSHub 在 WBI 失败时依次回退到 `/x/series/recArchivesByKeywords?mid={uid}&keywords=&ps=30&pn=1&orderby=senddate` 和 Playwright；原型实现了第一个回退，未触发。
- `article`：
  - 列表 endpoint、`/x/web-interface/card?mid={uid}`、opus 详情页无 Cookie 均实测 HTTP 200。
  - 详情页用 `window.__INITIAL_STATE__` 里的 `"pub_ts":"<秒>"` 取精确发布时间；若缺失可回退解析 `.opus-module-author__pub__text`（`YYYY年MM月DD日 HH:mm`，按 UTC+8 换算）。
- Cookie 后缀说明：`config/rsshub.env` 中 `BILIBILI_COOKIE_123456` 的 `123456` 只是标签，不是 UID；RSSHub 的 `BilibiliClient` 实际会随机/优先取任一已配置 Cookie。原型实现为优先匹配 `BILIBILI_COOKIE_<uid>`，否则取第一个，和本机单 Cookie 行为一致。

## 4. 对比数据摘要（同一订阅/UID）

| 对比项 | 知乎 pins（2 位作者） | B站 dynamic | B站 video | B站 article | 知乎 activities（直连 vs RSSHub） |
|---|---|---|---|---|---|
| 直连条数 / RSSHub 条数 | 10/10、10/10 | 13/13 | 30/30 | 3/3 | 0/9、0/7 |
| 匹配链接数 | 10、10 | 13 | 30 | 3 | 0 |
| 标题完全一致 | 10/10、10/10 | 12/13（1 条被 RSSHub 截断 150 字） | 30/30 | 2/3（1 条截断） | — |
| 作者完全一致 | 10/10、10/10 | 13/13 | 30/30 | 0/3（RSSHub 为空，直连有用户名） | — |
| 发布时间一致（秒级） | 10/10、10/10 | 13/13 | 30/30 | 3/3 | — |
| 正文 bigram 相似度均值 | 1.0 | 1.0 | 1.0 | 1.0 | — |

说明：RSSHub 默认 `TITLE_LENGTH_LIMIT=150`，会把超长标题截断并加 `...`；直连保留完整标题，ReadHub 入库时会自己 `cleanTitle`/截断到 300 字，属于可接受甚至更好的差异。RSSHub 响应有 300s Redis 缓存，本次对比数据链接/时间全部对齐，缓存未影响结论。

## 5. 可行性与风险评估

### 5.1 哪些路由最难 / 最易失效（从难到易）

1. **知乎 `activities/answers/posts`（最难）**：需要 `x-zse-96` + `d_c0` + `__zse_ck`，无 Cookie 时有浏览器 JS 挑战；且本机 `ZHIHU_COOKIES` 为空，RSSHub 自身 `answers/posts` 已失败。原生 Dart 没有浏览器执行环境，无法自行解决挑战。
2. **B站 `dynamic`**：必须登录 Cookie（访客 Cookie 也 -352，无 Cookie 412）；账号风控、Cookie 过期或异地登录都可能随时失效；`dm_img_*` 指纹参数和接口版本可能变化。好在不需要 WBI，当前实现简单。
3. **B站 `video`**：需要 WBI 签名 + 登录 Cookie，`w_rid` 依赖时间戳和会轮换的 mixin key；失败后还有无 WBI 的备用接口和 Playwright 兜底，但移动端没有 Playwright 兜底，只能报错。
4. **B站 `article`**：列表接口公开、最稳，但正文依赖逐条抓 HTML 页面并解析 `.opus-module-content` / `__INITIAL_STATE__`，页面改版会导致正文或时间缺失；每条一请求，条数多时耗时和风控暴露增加。
5. **知乎 `pins`**：公开 `api.zhihu.com` 接口，无 Cookie/签名，本次最稳最容易；风险是接口未来可能要求鉴权或下线。
6. **任意 RSS**：平台风控无关，只需处理 CORS（Web）和异常 XML/时区格式。

### 5.2 Flutter Web 的 CORS 限制

- Flutter Web 使用浏览器 `fetch`，受同源/CORS 限制：`api.zhihu.com`、`www.zhihu.com`、`api.bilibili.com` 不会为任意 Flutter Web 来源返回 `Access-Control-Allow-Origin`，预检（自定义 `x-zse-96`/`x-api-*`/`Cookie`）会失败。
- 浏览器也不允许前端手动设置 `Cookie` 头，且第三方 Cookie/SameSite 限制会影响登录态；因此 Web 端不能可靠复现上述直连请求。
- 建议：直连抓取层只在 Android/iOS 原生端启用；Web 端隐藏该功能或继续走后端。另注意 Web 的 JS 数字安全整数为 2^53，B站动态/opus ID 超过该范围，跨平台数据模型应使用 `id_str`/字符串保存。

### 5.3 App 端抓取相比 RSSHub 的稳定性风险

- **Cookie 生命周期**：B站登录 Cookie 过期后动态/视频立刻 412/-352；知乎 Cookie 缺失/过期就 403。需要过期检测、重新登录引导和清晰错误提示。
- **账号风险**：Cookie 放在手机上虽避免上云，但仍是对用户账号的自动化抓取；高频轮询、多账号同 IP 可能触发 -799/40362/验证码。应保留随机间隔、退避、失败降级。
- **调度不可靠**：后端 cron 每小时必跑；Android WorkManager/iOS BGTaskScheduler 有省电和频率限制，App 被杀、关机、无网都会漏抓。单次只取第一页（activities 5、answers 7、posts 20、pins 10、dynamic 首屏、video 30、article 当前列表），长时间离线后只拉第一页会漏内容，必须用 offset 游标/分页补抓。
- **重复/顺序**：动态接口会把旧置顶项排在前面（实测首条是 2024 年内容），不能依赖顺序，必须按规范化 URL 去重 + 发布时间判断新内容。
- **解析漂移**：B站文章页、WBI 参数、知乎签名算法都是反爬实现，平台改版会破坏；需要 fixture 测试和可观测告警。
- **Cookie 安全**：不要写进 `SharedPreferences` 明文或日志；使用系统 Keystore/Keychain（如 `flutter_secure_storage`），并让用户可随时清除。

## 6. 如果可行，接入 App 的最小改造清单

1. **归档抓取模块**：把 `app/tool/src/spike_*.dart` 的逻辑移到 `app/lib/data/local_fetch/`（`ZhihuClient`/`BilibiliClient`/RSS parser/模型）。当前实现是纯 Dart、零第三方依赖，可直接复用；App 已有 `http`，也可改用 `package:http`，推荐加 `crypto`（MD5/HMAC）并保留/替换轻量 XML 解析。保持 `FeedItem` 字段与后端 `FeedItemInput` 对齐（title/link/guid/isoDate/pubDate/content/author），入库前复用后端的 canonical URL、去重、标题清洗规则。
2. **凭证管理**：新增设置页/安全存储，分别保存：
   - B站：完整 Cookie（至少 `SESSDATA` 及动态所需的完整字段），按 UID/账号管理；先用 `/x/web-interface/nav` 校验登录态；`GenWebTicket` 获取 WBI 密钥并缓存。
   - 知乎：可选 `ZHIHU_COOKIES`（`d_c0` + `__zse_ck`）；无有效 Cookie 时 App 内明确提示 `activities/answers/posts` 不可用，或降级只抓 `pins`。
   - 不把任何 Cookie/密钥打进代码或提交到仓库。
3. **网络与重试策略**：强制直连（不继承系统代理除非用户显式设置）；每路由独立失败隔离；对 403/-352/-412/-799 做退避和“需要更新 Cookie”的错误归类；保留 Chrome UA、Referer/Origin、`dm_img_*`，WBI 密钥按响应缓存；B站文章逐条抓取加小延迟。
4. **后台调度与增量游标**：Android 用 WorkManager、iOS 用 BGTaskScheduler 注册每小时/合理间隔任务；本地数据库保存去重键、每路由 last offset/pn/时间水位；每次抓取尽量补拉第一页并处理分页；处理离线/失败补抓。注意 iOS 后台限制，必要时提示用户打开 App 时刷新。
5. **业务接入**：抓取服务实现与后端相同的 feed 入库结构；如果邮件日报仍在后端，App 需要把新条目同步到后端（或客户端自己生成摘要/邮件）；标签、过滤（includeTypes）和 LLM 摘要逻辑应共享/保持一致。
6. **平台开关与测试**：Web 端禁用直连抓取路径；给 `ZhihuClient`（x-zse-96 已知向量）、`BilibiliClient`（WBI 签名/解析）、RSS parser 写单元测试和页面 fixture 测试；保留本 spike CLI 作为回归对比工具（`--json-out`，不输出 Cookie）。

## 7. 遗留问题与下一步建议

- **知乎登录 Cookie 端到端未验证**：本机 `ZHIHU_COOKIES` 为空。下一步需要用户在测试环境提供一组有效 `d_c0`+`__zse_ck`（或完整知乎 Cookie），重新跑 `zhihu` 命令验证 `activities/answers/posts` 直连是否 200，以及有效期/刷新方式。
- **Android 真机未验证**：没有设备连接，只做了本机住宅 IP 验证。下一步连上手机后，在同一 Wi-Fi/移动网络下跑一次原型请求，确认运营商 NAT/UA/证书环境没有额外拦截。
- **知乎 `activities` 是当前订阅的主来源**：如果无法给 App 提供长期有效知乎 Cookie，建议保留该路由在 RSSHub/Playwright（住宅电脑）或改用其他数据源；不要假设原生 Dart 能无 Cookie 抓取。
- **B站 Cookie 最小字段与多账号策略未细测**：本次只验证了完整 Cookie 成功、访客 Cookie 失败；未逐项删减确认 `dynamic` 是否仅需 `SESSDATA`+`bili_jct` 等。上线前应确认最小字段、Cookie 刷新流程和错误提示。
- **长时间稳定性和分页**：需观察连续多小时轮询下 -799/40362 的频率，并实现分页补抓避免漏条。
- **RSSHub 缓存**：本机对比可能命中 300s Redis 缓存；本次链接集合与时间一致，后续若需严格同秒对比可在非生产环境关缓存或做两次采样。

## 8. 复现方式

```bash
# 仅跑自测（RSSHub 签名已知向量、MD5/SHA256/HMAC）
/home/sam/development/flutter/bin/cache/dart-sdk/bin/dart app/tool/local_fetch_spike.dart self-test

# 跑当前订阅 + 任意 RSS 直连并与本机 RSSHub 对比（不打印 Cookie）
/home/sam/development/flutter/bin/cache/dart-sdk/bin/dart app/tool/local_fetch_spike.dart all \
  --env-file /home/sam/Desktop/readhub/.env \
  --rsshub-env /home/sam/Desktop/readhub/config/rsshub.env \
  --zhihu xiao-peng-61-47 --zhihu di-da-chui \
  --bilibili 293191032 \
  --rss https://hnrss.org/frontpage \
  --json-out /tmp/readhub-spike-report.json

# 单独看某条路由并对比 RSSHub
/home/sam/development/flutter/bin/cache/dart-sdk/bin/dart app/tool/local_fetch_spike.dart zhihu xiao-peng-61-47
```

注：直接运行 `zhihu <id>` 会跑该 id 的 activities/answers/posts/pins 四条；`--no-rsshub` 可只测直连；`--json-out` 生成的结构化报告不含 Cookie/密钥。

相关文件：
- 原型入口：`app/tool/local_fetch_spike.dart`
- 实现：`app/tool/src/spike_{zhihu,bilibili,rss,compare,crypto,http,env,models}.dart`
- 本报告：`docs/local-rsshub-spike.md`
