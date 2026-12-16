# ReadHub

私人信息流工具，包含两部分：

- **Flutter App（`app/`）**：在手机上直接抓取并浏览知乎、B站和 RSS；不填写后端地址 / Token 时自动进入**本地模式**，无需服务器。
- **可选后端（`src/`）**：用 Docker 里的 RSSHub 抓取并入库，暴露只读 HTTP API；不再发送邮件日报，也没有 LLM 摘要。

## App 本地模式（推荐）

App 不强制连接后端；未填写服务地址和 API Token 时，首页显示本地模式：

1. 「设置 → 订阅」添加知乎 / B站 / RSS 订阅（可粘贴主页 URL，自动识别平台和来源）。
2. 「设置 → 抓取凭证」用内置 WebView 完成知乎 / B站登录，Cookie 保存在本机安全存储。
3. 回到首页点「立即抓取」/ 下拉刷新：App 用手机网络直接请求平台接口，条目保存在本机（SharedPreferences，最多 800 条），可浏览、搜索、点击打开原文。
4. 本地默认没有预置订阅，需要自行添加。知乎需要 `d_c0` + `__zse_ck` + `z_c0`；B站需要完整登录 Cookie（含 `SESSDATA`）。未登录时知乎想法和 RSS 仍可抓取。
5. 内置登录仅支持 Android / iOS / macOS / Windows 原生端；Flutter Web 受 CORS 限制不能直连抓取。

运行与 Android 构建说明见 [app/README.md](app/README.md)。

## 可选后端（RSSHub 抓取 + HTTP API）

后端只用 RSSHub 定时抓取 feed 并入库，供 App 连接后浏览/搜索/管理订阅：

```bash
cp .env.example .env
# 填 API_TOKEN，可选 ZHIHU_COOKIES
docker compose up -d --build
curl -s http://127.0.0.1:8787/healthz
```

- `.env`：`API_TOKEN`（App 访问后端的 Bearer Token）、`ZHIHU_COOKIES`（知乎 `d_c0` + `__zse_ck`）、`PORT`、`TZ`。不再有 SMTP / LLM 配置。
- `config/rsshub.env`：可选的 `BILIBILI_COOKIE_<标签>=...`，供 RSSHub 抓 B站。
- `config/feeds.yaml`：`timezone`、`ingestCron`（默认每小时）、首次启动种子作者 `authors`、`extraFeeds`。修改后重启 `digest` 容器生效（容器名沿用 `readhub-digest`，现在只负责采集和 API）。
- 浏览器访问 App 时也可在「设置 → 连接」填后端地址和 Token 使用后端模式；不填则走本地模式。条目的主题频道在采集/抓取时自动分类（不挂在订阅上），首页按主题频道 / 平台 / 内容形态筛选。App 本地模式支持直接抓取知乎 / B站 / 微博 / 小红书 / 小宇宙 / 豆瓣 / RSS。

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
app/     Flutter App（本地抓取/浏览 + 可选后端模式 + 内置 WebView 登录）
src/     Node/TypeScript 后端（RSSHub 采集 + HTTP API）
config/  feeds.yaml、rsshub.env.example
data/    后端 SQLite 数据库（gitignored）
docs/    说明文档
```
