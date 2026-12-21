# 茧外 OutOfCocoon

本地优先的跨平台信息源聚合阅读器，包含两部分：

- **Flutter App（`app/`）**：本地直连抓取并浏览知乎、B站、微博、小红书、小宇宙、豆瓣和 RSS，无需服务器；可手动添加自己的订阅。
- **旧版后端（`src/`）**：历史 RSSHub 采集 + HTTP API 代码，App 已移除后端连接模式，不再使用。

## 下载

- 官网下载页：<https://mountain3th.github.io/outofcocoon/>
- GitHub Releases：<https://github.com/mountain3th/outofcocoon/releases>
- 下载页源码在 `site/`，由 GitHub Pages 自动部署；APK 由标签 `v*` 触发的 Android Release 工作流构建并上传。

## 开源许可

本项目以 [MIT License](LICENSE) 开源。使用前请阅读下载页中的隐私与使用说明；第三方平台内容版权归原作者及平台所有。

## App 使用

1. 首次打开进入本地模式：「设置 → 订阅」右上角 `+` 手动添加自己的订阅。
2. 需要登录的平台在「设置 → 抓取凭证」用内置 WebView 完成登录，Cookie 保存在本机安全存储。
3. 回首页点刷新 / 下拉刷新：App 用手机网络直接抓取选中平台（或全部平台），条目保存在本机（SharedPreferences，最多 800 条），可浏览、搜索、点击打开原文。
4. 首页支持按主题频道 / 平台 / 内容形态筛选，主列表按发布时间倒序并按日期分组；随机漫游和条目详情页独立展示。
5. 内置登录仅支持 Android / iOS / macOS / Windows 原生端；Flutter Web 受 CORS 限制不能直连抓取。

运行与 Android 构建说明见 [app/README.md](app/README.md)。

## 旧版后端（已不再被 App 连接）

```bash
cp .env.example .env
# 填 API_TOKEN，可选 ZHIHU_COOKIES
docker compose up -d --build
curl -s http://127.0.0.1:8787/healthz
```

- `.env`：`API_TOKEN`（App 访问后端的 Bearer Token）、`ZHIHU_COOKIES`（知乎 `d_c0` + `__zse_ck`）、`PORT`、`TZ`。不再有 SMTP / LLM 配置。
- `config/rsshub.env`：可选的 `BILIBILI_COOKIE_<标签>=...`，供 RSSHub 抓 B站。
- `config/feeds.yaml`：`timezone`、`ingestCron`（默认每小时）、首次启动种子作者 `authors`、`extraFeeds`。修改后重启 `digest` 容器生效（容器名沿用 `readhub-digest`，现在只负责采集和 API）。
- App 已移除后端模式；条目的主题频道在采集/抓取时自动分类（不挂在订阅上），首页按主题频道 / 平台 / 内容形态筛选。App 本地模式支持直接抓取知乎 / B站 / 微博 / 小红书 / 小宇宙 / 豆瓣 / RSS。

### 后端 API

除 `/healthz` 外都需要 `Authorization: Bearer <API_TOKEN>`：

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/healthz` | 进程与采集状态（`lastIngestAt`、`feeds`） |
| GET | `/api/v1/overview?limit=80` | `status` + `items` |
| GET | `/api/v1/items?limit=50&since=<ISO>&q=<关键词>` | 条目列表 / 搜索 |
| GET | `/api/v1/subscriptions` | 订阅列表 |
| POST | `/api/v1/subscriptions?refresh=1` | 添加订阅，`refresh=1` 立即抓取 |
| POST | `/api/v1/subscriptions/:id/refresh` | 立即抓取单个订阅 |
| PATCH | `/api/v1/subscriptions/:id` | 启停订阅 `{"enabled":false}` |
| DELETE | `/api/v1/subscriptions/:id` | 删除订阅及其条目 |

已移除：`/api/v1/digests/latest`、`/api/v1/digests/run`、邮件发送、`test-email`、`digest` CLI 命令、LLM 综述。旧数据库里的 `digest_runs` 表 / `sent_at` 字段会被忽略。

### CLI

```bash
npm run cli -- ingest     # 手动抓取所有订阅
npm run cli -- check      # 检查 RSSHub、feed、知乎 Cookie、数据库
```

## 开发与测试

```bash
# 后端
npm test
npm run typecheck

# App
cd app
flutter pub get
flutter analyze
flutter test
```

## 目录

```
app/     Flutter App（本地抓取/浏览 + 内置 WebView 登录）
src/     旧版 Node/TypeScript 后端（RSSHub 采集 + HTTP API，App 已不连接）
config/  feeds.yaml、rsshub.env.example
data/    后端 SQLite 数据库（gitignored）
docs/    说明文档
site/    官网下载页（GitHub Pages）
LICENSE  MIT 许可证
```
