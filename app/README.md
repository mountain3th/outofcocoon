# OutOfCocoon（茧外）Flutter 客户端

一个用 Flutter 写的 OutOfCocoon（茧外）跨平台客户端：手机、平板、桌面和浏览器共用同一套界面。App 采用本地直连抓取与浏览模式，无需服务器；展示已采集条目并支持直接打开原文。

## 功能

- 本地直连：无需服务地址或 API Token。「设置 → 订阅」右上角 `+` 可手动添加知乎 / B站 / 微博 / 小红书 / 小宇宙 / 豆瓣 / RSS 订阅。需要登录的平台先在「设置 → 抓取凭证」完成对应平台登录。
- 订阅管理：在「设置 → 订阅」里添加 / 启停 / 删除订阅，支持粘贴主页 URL 自动识别平台和来源；添加后立刻关闭页面并在后台抓取，首页会显示抓取进度。
- 内容搜索：首页右上角搜索，按标题、摘要、正文和作者查找已采集条目。
- 「抓取凭证」会校验已保存的知乎 / B站 / 微博 / 小红书 Cookie，过期时对应条目显示红色「已过期，请重新登录」。
- 抓取失败提示显示在页面底部，不占顶部空间，可点「不再提醒」静默对应来源。
- 首次打开有简短引导，可直达订阅添加或抓取凭证登录；刷新时会按订阅/来源边抓取边显示，不必等全部完成；后完成批次里的新增条目会优先排在首页前面。打开首页会自动刷新已启用订阅，另有可配置的后台自动更新（「设置 → 自动更新」，默认每 2 小时，可关闭或选择 30 分钟至 24 小时；按平台记录成功刷新时间，应用运行期间定时抓取，回到应用时也会检查是否到时间；手动刷新仍可强制更新）。Android / iOS 会通过 Workmanager 注册系统后台任务，应用关闭后由系统按间隔唤醒抓取（Android 最短约 15 分钟且可能被厂商省电策略延后；iOS 由系统调度、不保证准点）；桌面和 Web 仍只在应用运行时刷新。首页默认只展示当天内容，点底部「回看历史数据」查看历史条目，历史模式可「仅看今天」返回。
- 首页：顶部直接显示筛选入口（右上角「筛选」按钮和已选筛选摘要），底部面板里按主题频道 / 平台（全部平台 / 知乎 / B站 / 微博…）/ 内容形态筛选；主题频道在拉取条目时按标题/摘要/来源自动分类（本地规则模型，可替换为 LLM/Jev 等判定模型），匹配不到归入「未分类」。主列表按发布时间倒序排列，并按日期分组显示；下滑接近底部时自动按每页 20 条分页加载后续条目，底部显示加载动画，避免一次性渲染造成卡顿；刷新时如果选中了某个平台，只抓取该平台的订阅。
- 随机漫游独立页面：顶部骰子按钮进入，随机挑 5 条很久没看或未读的内容，右上角「换一批」重新抽取。
- 条目详情页：点击条目进入详情页，展示平台、作者、时间、标题和尽可能完整的正文；支持清理 HTML 杂质、保留图文顺序，右上角「阅读设置」可调整正文字号与行距（本地保存），底部「回官网查看」按钮用外部浏览器打开原文。
- 已读与随机漫游：点击打开条目会记为已读并淡显；随机漫游页优先抽取未读的较旧内容，已读内容也会回流。
- 主动修剪：条目右上角「更多」可选择「不感兴趣」（隐藏该条）或「屏蔽来源」；设置 →「内容偏好」可取消屏蔽、恢复已隐藏条目或清除已读记录。
- 条目显示平台、来源名称、相对时间和标题，点击进入详情页查看完整正文与图片。
- 设置：内置登录获取抓取 Cookie、内容偏好、自动更新间隔（默认每 2 小时，可配置或关闭；Android / iOS 同步注册系统后台任务）、外观主题（浅色 / 深色 / 跟随系统）。
- RSS：自动尝试下一页（如爱范儿可取约 60 条）；少数派通过分页接口取约 50 条；阮一峰官方 Atom 源只输出最新 3 条。顶部品牌栏、平台下拉框和「筛选」按钮组成悬浮头部：向下滚动列表时一起收起，向上回拉时一起从顶部滑出。
- 微博：支持 UID、用户名或主页链接；中文昵称在 WebView 搜索页解析，候选账号可手动点选；内容抓取通过 WebView 加载主页，避免触发搜索接口风控。
- 跨平台：Android、iOS、Web、Linux、macOS、Windows。

## 环境

- Flutter 3.47 或更新版本（推荐当前 stable 3.50.3，Dart 3.13+）。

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

## 订阅管理

设置 → 订阅：右上角 `+` 可手动添加：

- **知乎**：粘贴主页 URL 或填 ID，例如 `https://www.zhihu.com/people/xiao-peng-61-47`
- **B站**：粘贴主页 URL 或填 UID，例如 `https://space.bilibili.com/293191032`，来源会按链接自动识别，也可手动选「动态 / 视频 / 图文」
- **微博**：粘贴主页 URL 或 UID，例如 `https://weibo.com/u/2803301701`（本地模式需先在「设置 → 抓取凭证」登录微博）
- **小红书**：粘贴主页 URL 或 24 位用户 ID，例如 `https://www.xiaohongshu.com/user/profile/<id>`（需先登录小红书）
- **小宇宙**：粘贴播客链接或 ID，例如 `https://www.xiaoyuzhoufm.com/podcast/<id>`
- **豆瓣**：粘贴主页 URL 或用户名，例如 `https://www.douban.com/people/ahbei/`
- **RSS**：填完整 feed 地址
- **显示名称**：可留空，粘贴主页 URL / ID 后会自动从主页提取名称（B站卡 API、知乎主页接口、微博 / 小红书 / 小宇宙 / 豆瓣主页、RSS feed 标题）；也可以手动修改。

添加成功后页面立即返回，抓取在后台进行，列表里可以随时停用或删除；停用只暂停采集，删除会同时清理该订阅已采集的内容。

## 抓取凭证（内置登录页）与本地抓取

设置 →「抓取凭证」提供 App 内置 WebView 登录页，用于 App 端直连抓取：

- **知乎 Cookie**：在 WebView 中完成登录，点击右上角「完成」后读取 `.zhihu.com` Cookie（需包含 `d_c0`、`__zse_ck`、`z_c0`），缺失 `__zse_ck` 时会自动访问一次知乎首页刷新安全校验 Cookie。
- **B站 Cookie**：在 WebView 中完成登录，点击右上角「完成」后读取 `.bilibili.com` Cookie（需包含 `SESSDATA`），并通过 `/x/web-interface/nav` 校验登录态。
- **微博 Cookie**：在 WebView 中完成登录，点击右上角「完成」后读取微博 Cookie，并通过 `/api/config` 校验登录态；本地抓取微博用户动态需要该登录 Cookie。
- **小红书 Cookie**：在 WebView 中完成登录，点击右上角「完成」后读取 Cookie（需包含 `web_session`）；小红书用户笔记主页抓取需要该登录 Cookie。
- **小宇宙 / 豆瓣**：本地模式可直接匿名抓取，无需登录。
- Cookie 只保存在本机安全存储（Android Keystore / iOS Keychain 等），不会上传或写入日志；可在设置中随时清除或重新登录。
- 内置登录仅支持 Android / iOS / macOS / Windows 原生端；Web 和 Linux 端不提供（WebView/CORS 与安全存储限制）。页面按与抓取器一致的桌面 Chrome UA 加载。
- 登录页中的验证码 / 短信验证需要用户手动完成，App 不会自动填写账号密码。
- 保存凭证后回到首页点刷新 / 「立即抓取」：抓取所选平台订阅，结果保存在本机，可直接浏览、搜索、点击打开原文。未登录时首页会显示缺失凭证的错误提示。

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

测试覆盖平台解析、筛选与刷新范围、条目详情与卡片渲染等。

## 目录

```
lib/
  main.dart            入口与依赖初始化
  app.dart             MaterialApp、主题与响应式导航
  core/                主题、日期、文案格式化、平台解析与搜索匹配
  data/                模型、设置、AppState、本地抓取
  pages/               阅读流与设置页
  widgets/             品牌、卡片、类型徽章等组件
test/                  模型、API、格式化与 Widget 测试
```
