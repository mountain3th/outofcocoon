# OutOfCocoon（茧外）Flutter 客户端

一个用 Flutter 写的 OutOfCocoon（茧外）跨平台客户端：手机、平板、桌面和浏览器共用同一套界面。它支持不连后端的本地抓取/浏览模式，也可以连接可选的 ReadHub HTTP API；展示已采集条目并支持直接打开原文。

## 功能

- 本地模式：不填写服务地址 / API Token 也能使用。默认没有预置订阅：先在「设置 → 订阅」添加知乎 / B站 / 微博 / 小红书 / 小宇宙 / 豆瓣 / RSS，在「设置 → 抓取凭证」完成对应平台登录，然后回首页点「立即抓取」，即可用手机网络直接抓取并浏览条目、搜索本地内容。本地数据保存在本机（最多保留 800 条），不依赖后端。
- 订阅管理：在「设置 → 订阅」里添加 / 启停 / 删除知乎、B站、微博、小红书、小宇宙、豆瓣和 RSS，支持粘贴主页 URL 自动识别平台和来源，添加后立即拉取新内容。
- 内容搜索：首页右上角搜索，按标题、摘要、正文和作者查找已采集条目。
- 破茧首页：一级筛选是主题频道（全部频道 / 科技 / 财经…），二级筛选是平台（混合 / 知乎 / B站 / RSS），再下面是内容形态筛选；频道在拉取条目时按标题/摘要/来源自动分类（本地规则模型，可替换为 LLM/Jev 等判定模型），匹配不到归入「未分类」。主列表按发布时间倒序排列为「每日新鲜事」；筛选收进右上角「筛选」按钮的底部面板里，不再占三行。
- 随机漫游独立页面：顶部骰子按钮进入，随机挑 5 条很久没看或未读的内容，右上角「换一批」重新抽取。
- 条目详情页：点击条目进入详情页，展示平台、作者、时间、标题和尽可能完整的正文，底部「回官网查看」按钮用外部浏览器打开原文；详情页会保留已读状态。
- 已读与随机漫游：点击打开条目会记为已读并淡显；随机漫游页优先抽取未读的较旧内容，已读内容也会回流。
- 主动修剪：条目右上角「更多」可选择「不感兴趣」（隐藏该条）或「屏蔽来源」；设置 →「内容偏好」可取消屏蔽、恢复已隐藏条目或清除已读记录。
- 条目显示类型、频道、作者、相对时间、标题和两行摘要，点击打开原文。
- 设置：服务地址、API Token、内置登录获取抓取 Cookie、浅色 / 深色 / 跟随系统主题。
- 连接测试：连接后端前可先验证地址与 Token（可选）。
- B站动态：填空间页 UID，默认抓 `dynamic`，也可选视频/图文。
- 跨平台：Android、iOS、Web、Linux、macOS、Windows。

## 环境

- Flutter 3.47 或更新版本（推荐当前 stable 3.50.3，Dart 3.13+）。
- 可选后端：已运行的 ReadHub 服务，`.env` 中配置了 `API_TOKEN`；不连后端也能用本地模式。

## 运行

```bash
cd app
flutter pub get

# 浏览器（本地开发最方便）
flutter run -d chrome --web-port 5173

# Android 模拟器
flutter run -d emulator-5554

# Linux 桌面
flutter run -d linux
```

### Android 首次构建说明（国内网络）

- 首次构建会下载 Flutter debug engine 和 Gradle 依赖。若一直停在 `Running Gradle task 'assembleDebug'...`，先确认镜像环境变量，避免从 `storage.googleapis.com` 慢速下载：
  ```bash
  export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
  export PUB_HOSTED_URL=https://pub.flutter-io.cn
  flutter run -d <device-id>
  ```
- Maven 仓库已优先配置阿里云镜像；如果仍有依赖回退到 Maven Central / Google Maven，可让 Gradle JVM 仅对依赖下载走本机代理（示例端口 1080）：
  ```bash
  export JAVA_TOOL_OPTIONS='-Dhttp.proxyHost=127.0.0.1 -Dhttp.proxyPort=1080 -Dhttps.proxyHost=127.0.0.1 -Dhttps.proxyPort=1080 -Dhttp.nonProxyHosts=localhost|127.0.0.1|*.aliyun.com|*.flutter-io.cn'
  ```
- 小米等机型 `adb install` 报 `INSTALL_FAILED_USER_RESTRICTED` 时：先解锁手机，在开发者选项开启「USB 安装 / USB 调试（安全设置）」，然后重新安装并在手机弹窗点允许。
- 当前 `flutter_inappwebview` 固定在 `6.2.0-beta.3`，因为稳定版 6.1.5 的 Android 插件在 AGP 9 下使用了已移除的 `proguard-android.txt` 配置；等稳定版修复后可切回 stable。

首次打开默认进入本地模式（未配置后端）。如需连接 ReadHub 后端，在「设置 → 连接」填写：

| 字段 | 示例 | 说明 |
|---|---|---|
| 服务地址 | `http://127.0.0.1:8787` | 电脑 / 浏览器 |
|  | `http://10.0.2.2:8787` | Android 模拟器访问宿主机 |
| API Token | `.env` 里的 `API_TOKEN` | 只保存在本机；留空则使用本地模式 |

## 订阅管理

设置 → 订阅 → 右上角 `+`：

- **知乎**：粘贴主页 URL 或填 ID，例如 `https://www.zhihu.com/people/xiao-peng-61-47`
- **B站**：粘贴主页 URL 或填 UID，例如 `https://space.bilibili.com/293191032`，来源会按链接自动识别，也可手动选「动态 / 视频 / 图文」
- **微博**：粘贴主页 URL 或 UID，例如 `https://weibo.com/u/2803301701`（本地模式需先在「设置 → 抓取凭证」登录微博）
- **小红书**：粘贴主页 URL 或 24 位用户 ID，例如 `https://www.xiaohongshu.com/user/profile/<id>`（需先登录小红书）
- **小宇宙**：粘贴播客链接或 ID，例如 `https://www.xiaoyuzhoufm.com/podcast/<id>`
- **豆瓣**：粘贴主页 URL 或用户名，例如 `https://www.douban.com/people/ahbei/`
- **RSS**：填完整 feed 地址
- **显示名称**：可留空，粘贴主页 URL / ID 后会自动从主页提取名称（B站卡 API、知乎主页接口、微博 / 小红书 / 小宇宙 / 豆瓣主页、RSS feed 标题）；也可以手动修改。

添加成功后会自动立刻抓取一次，正在拉取时按钮会显示转圈。列表里可以随时停用或删除；停用只暂停采集，删除会同时清理该订阅已采集的内容。本地模式需要先在「设置 → 抓取凭证」登录；连接后端时 B站动态如返回 503，请检查 RSSHub 的 B站 Cookie 配置。

## 抓取凭证（内置登录页）与本地抓取

不连接后端时，App 自动使用本地模式。设置 →「抓取凭证」提供 App 内置 WebView 登录页，用于 App 端直连抓取：

- **知乎 Cookie**：在 WebView 中完成登录，点击右上角「完成」后读取 `.zhihu.com` Cookie（需包含 `d_c0`、`__zse_ck`、`z_c0`），缺失 `__zse_ck` 时会自动访问一次知乎首页刷新安全校验 Cookie。
- **B站 Cookie**：在 WebView 中完成登录，点击右上角「完成」后读取 `.bilibili.com` Cookie（需包含 `SESSDATA`），并通过 `/x/web-interface/nav` 校验登录态。
- **微博 Cookie**：在 WebView 中完成登录，点击右上角「完成」后读取微博 Cookie，并通过 `/api/config` 校验登录态；本地抓取微博用户动态需要该登录 Cookie。
- **小红书 Cookie**：在 WebView 中完成登录，点击右上角「完成」后读取 Cookie（需包含 `web_session`）；小红书用户笔记主页抓取需要该登录 Cookie。
- **小宇宙 / 豆瓣**：本地模式可直接匿名抓取，无需登录。
- Cookie 只保存在本机安全存储（Android Keystore / iOS Keychain 等），不会上传到后端或写入日志；可在设置中随时清除或重新登录。
- 内置登录仅支持 Android / iOS / macOS / Windows 原生端；Web 和 Linux 端不提供（WebView/CORS 与安全存储限制）。页面按与抓取器一致的桌面 Chrome UA 加载。
- 登录页中的验证码 / 短信验证需要用户手动完成，App 不会自动填写账号密码。
- 保存凭证后回到首页点刷新 / 「立即抓取」：抓取知乎动态/回答/文章/想法、B站动态/视频/图文和 RSS，结果保存在本机，可直接浏览、搜索、点击打开原文。未登录时知乎想法和 RSS 仍可抓取，B站/知乎登录相关路由会在首页显示缺失凭证的错误提示。

## 手机 / 平板访问

`docker-compose.yml` 默认把 API 绑定在宿主机 `127.0.0.1`，手机无法直接访问。二选一：

1. **同一局域网**：把端口映射改成 `"8787:8787"`，用 `ip addr` 找到电脑的局域网 IP，然后在 App 里填 `http://192.168.x.x:8787`。建议在防火墙或反向代理层限制来源。
2. **Tailscale / WireGuard**：手机与电脑加入同一 tailnet，填电脑的 Tailscale IP。

不要把带 Token 的接口直接暴露到公网。服务端已经为 Flutter Web 开启 CORS，但读取仍然需要 `Authorization: Bearer <API_TOKEN>`。

移动端为方便局域网 / Tailscale 调试，默认允许明文 HTTP（Android `usesCleartextTraffic`、iOS ATS `NSAllowsArbitraryLoads`、macOS 网络客户端权限）。如果部署到公网，请改成 HTTPS，并收紧这些平台配置。

## 构建

```bash
flutter build web --release     # app/build/web
flutter build apk --release     # Android（需要 JDK + Android SDK）
flutter build linux --release   # Linux 桌面
```

Android 正式发布（签名 AAB / Play Console / CI）见 [android/RELEASE.md](android/RELEASE.md)。

macOS / Windows 平台目录未随仓库生成时，在对应系统上执行：

```bash
flutter create --platforms=macos .
flutter create --platforms=windows .
```

## 测试

```bash
flutter analyze
flutter test
```

测试覆盖 API 解析、Token / 503 错误映射、相对时间格式化和条目卡片渲染。

## 目录

```
lib/
  main.dart            入口与依赖初始化
  app.dart             MaterialApp、主题与响应式导航
  core/                主题、日期与文案格式化
  data/                API 客户端、模型、设置、AppState
  pages/               阅读流与设置页
  widgets/             品牌、卡片、类型徽章等组件
test/                  模型、API、格式化与 Widget 测试
```
