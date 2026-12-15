# ReadHub

私人信息域：用自托管 [RSSHub](https://github.com/DIYgod/RSSHub) 订阅知乎作者、B站 UP 与任意 RSS，每天 19:00 生成一段 LLM 中文综述 + 原文列表，通过网易邮箱（163 / 126）推送到你的收件箱。预留 HTTP API，后续可接 Home Assistant。

```
RSSHub（知乎路由） → 每小时采集 → SQLite 去重
                                   ↓
                        每天 19:00：LLM 综述 → HTML 邮件 → SMTP
                                   ↓
                        HTTP API :8787 → Home Assistant / Flutter 客户端
```

## 已实现

- 知乎作者动态订阅：`zhihu/people/activities`，支持 `answers` / `posts` / `pins` 兜底来源。
- B站动态订阅：`bilibili/user/dynamic`，并支持视频 / 图文来源。
- 采集与推送解耦：每小时采集，19:00 推送，避免单次 feed 条数有限导致漏内容。
- 按 canonical URL 去重：同一篇回答/文章从多个来源出现只保留一条。
- 首次运行基线：只推送最近 24h，旧内容标记 `baseline`，不会一次灌满邮箱。
- LLM 每日综述（OpenAI 兼容 API）；无 Key 或调用失败时自动降级为「原文列表 + 说明」，不丢邮件。
- 网易邮箱（163 / 126）SMTP 发信，HTML + 纯文本双版本，移动端可读。
- 失败恢复：SMTP 失败不标记已发送，21:00 自动重试；服务重启后 12h 内补发错过的 19:00。
- HTTP API + `/healthz`，Docker healthcheck，Home Assistant 可直接读取。
- 本地预览：`digest --dry-run` 输出 HTML 到 `data/outbox/`，不发信。
- 订阅管理：在客户端添加 / 启停 / 删除知乎、B站动态和任意 RSS，支持粘贴主页 URL 自动解析。
- 内容搜索：搜索已采集条目的标题、摘要、正文和作者。
- 跨平台客户端：Flutter 极简阅读流，支持 Android / iOS / Web / Linux / macOS / Windows。
- Android 发布：上传密钥签名、AAB/APK 构建脚本、GitHub Actions 发布工作流。

## 快速开始

### 1. 准备

- Docker 24+ 与 Docker Compose v2。
- 一个网易邮箱（163 或 126），并在网页版 **设置 → POP3/SMTP/IMAP** 中开启 SMTP，取得**授权码**（不是登录密码）。
- 可选但推荐：知乎登录 Cookie（见下文）。实测当前版本不配 Cookie 也能取到该作者的动态与正文，但 RSSHub 官方标注未登录时部分路由可能无法获取全文、也更容易触发反爬。

### 2. 填写 `.env`

```bash
test -f .env || cp .env.example .env
chmod 600 .env
```

如果授权码/API Key 里含 `#`，用双引号包住值，例如 `SMTP_PASS="abc#def"`。

必填项：

```dotenv
# 网易邮箱发件：163 用 smtp.163.com，126 用 smtp.126.com
SMTP_HOST=smtp.163.com
SMTP_PORT=465
SMTP_SECURE=true
SMTP_USER=yourname@163.com   # 必须是完整邮箱地址
SMTP_PASS=你的SMTP授权码
MAIL_FROM=yourname@163.com   # 必须与 SMTP_USER 一致
MAIL_TO=            # 不填则发给 MAIL_FROM

# LLM（OpenAI 兼容）
LLM_BASE_URL=https://opencode.ai/inference/openai/v1
LLM_MODEL=deepseek-v4.1-flash
LLM_API_KEY=你的Key

# API / HA
API_TOKEN=随机长串   # openssl rand -hex 24
```

可选：

```dotenv
ZHIHU_COOKIES=d_c0=...; __zse_ck=...
RSSHUB_BASE_URL=http://127.0.0.1:1200   # 只在宿主机跑 CLI 时需要；容器内会被覆盖为 http://rsshub:1200
```

> `.env` 已被 `.gitignore` 忽略。不要把 Cookie、授权码、API Key 提交到仓库或贴到聊天里。

### 3. 启动

```bash
docker compose up -d --build
docker compose ps
```

首次构建会拉取 RSSHub（chromium-bundled）、Redis 和 Node 基础镜像，耗时取决于网络。

### 4. 自检

```bash
docker compose exec digest node dist/cli.js check
```

预期输出（Cookie/LLM 未配置时为 warn，不影响 feed；SMTP 未配置会 fail）：

```
[ok]   rsshub        healthz 200
[warn] zhihu-cookie  ...
[ok]   feed          派大星皮皮: 9 items
[ok]   smtp          verified smtp.163.com:465   # 126 则显示 smtp.126.com
[warn] llm           ...
[ok]   database      pending=3, lastDigest=never
```

### 5. 预览与试发

```bash
# 只生成 HTML，不发信、不改发送状态
docker compose exec digest node dist/cli.js digest --dry-run --no-llm

# 发一封固定样例的测试邮件
docker compose exec digest node dist/cli.js test-email

# 正式生成并发送当前待发条目
docker compose exec digest node dist/cli.js digest
```

预览文件在 `data/outbox/`，直接用浏览器打开 `.html` 即可。

### 6. 定时

`config/feeds.yaml` 默认：

- 每小时采集：`ingestCron: "0 * * * *"`
- 每天 19:00 推送：`digestCron: "0 19 * * *"`
- 21:00 失败重试：`digestRetryCron: "0 21 * * *"`

时区为 `Asia/Shanghai`。采集/推送时间、回溯窗口、单封条数等全局参数仍由 `config/feeds.yaml` 控制，修改后执行 `docker compose restart digest` 生效；修改 `.env` 后需要重新创建容器才能读到新环境变量：

```bash
docker compose up -d --force-recreate digest
```

## 配置作者与订阅

首次启动时，`config/feeds.yaml` 会作为初始种子写入 SQLite；之后订阅以 **App 的「设置 → 订阅」** 或 API 为准。

- 想改订阅：打开 App → 设置 → 订阅，添加/停用/删除；添加后会立即抓取一次新订阅
- 知乎：粘贴主页 URL 或填 ID，例如 `https://www.zhihu.com/people/xiao-peng-61-47`
- B站：粘贴主页 URL 或填 UID，例如 `https://space.bilibili.com/293191032`
- RSS：填完整 feed 地址

`config/feeds.yaml` 仍然可以用于全新部署的初始值：

```yaml
authors:
  - name: 派大星皮皮
    zhihuId: xiao-peng-61-47        # 主页 URL 的最后一段
    sources: [activities]           # activities | answers | posts | pins
    includeTypes: [answer, article, pin]
    enabled: true

  - name: 另一个作者
    zhihuId: another-id
    sources: [answers, posts]       # 可组合；同一内容会按 canonical URL 去重
    includeTypes: [answer, article]
```

- `activities` 覆盖回答、文章、想法、提问等，推荐作为主来源。
- `includeTypes` 用来过滤「关注了问题」「收藏了」等非创作动态。想全收就加上 `question` / `other`。
- B站动态不在 YAML 里配置，直接在 App 订阅页添加 UID；默认来源是 `dynamic`，也可以选视频/图文。
- 也可以接任意 RSS：

```yaml
extraFeeds:
  - name: 某博客
    url: https://example.com/feed.xml
```

以上 `authors` / `extraFeeds` 只在首次部署时导入；已有部署请用 App 的订阅管理，不要再改 YAML 期待生效。

## 知乎 Cookie（可选，推荐）

1. 浏览器登录知乎。
2. DevTools → **Application/存储 → Cookies → `https://www.zhihu.com`**。
3. 找到 `d_c0` 和 `__zse_ck`，拼成一行：

```dotenv
ZHIHU_COOKIES=d_c0=xxxx; __zse_ck=yyyy
```

4. 让 RSSHub 容器重新读取环境变量（`restart` 不会更新环境变量）：

```bash
docker compose up -d --force-recreate rsshub
curl -s http://127.0.0.1:1200/api/zhihu/check-cookie
# {"code":0} 表示有效；{"code":-1} 表示缺失或失效
```

Cookie 会过期。`check` 与 `/healthz` 会提示状态；过期后重新导出并重复第 4 步。

## B站 Cookie（可选）

B站动态路由在无 Cookie 时可能被源站风控，表现为 503 或空内容。RSSHub 只识别带后缀的 `BILIBILI_COOKIE_<标识>`，不会读取单独的 `BILIBILI_COOKIE`；后缀建议用目标 UID 命名：

```bash
cd /home/sam/Desktop/readhub
cp config/rsshub.env.example config/rsshub.env
```

编辑 `config/rsshub.env`。后缀只是配置项标识，**不需要等于你自己的 B 站 UID**，也不需要必须等于目标 UID；按目标 UID 命名只是方便管理。值才是你登录 B 站后的 Cookie：

```dotenv
# 123456 是标签，可以换成 MY 或任意名字
BILIBILI_COOKIE_123456=SESSDATA=...; bili_jct=...; buvid3=...
```

然后重建 RSSHub 读取新变量：

```bash
docker compose up -d --force-recreate rsshub
```

`config/rsshub.env` 已被 gitignore，不会进仓库。

## 常用命令

```bash
# 立即采集一次
docker compose exec digest node dist/cli.js ingest

# 查看待发数量 / 最近状态
curl -s http://127.0.0.1:8787/healthz | python3 -m json.tool

# 日志
docker compose logs -f digest
docker compose logs -f rsshub

# 备份数据（去重记录与发送状态）
cp data/readhub.db data/readhub.db.bak

# 重新开始（会清空去重与发送状态，谨慎）
docker compose down
rm -f data/readhub.db*
```

## 数据与行为

- `data/readhub.db`：SQLite，WAL 模式，记录条目、首次发现时间、发送状态、每次 run 的结果、feed 健康状态。
- `data/outbox/`：dry-run 预览文件。
- 只发送 `sent_at IS NULL` 的条目；发送成功后在同一事务中标记，失败则保持待发。
- 首次运行只把 24h 内的内容作为待发，更早的标记为 `baseline`；新增作者后的首次采集也按同样规则处理，只补最近内容。可通过 `initialLookbackHours` 调整。
- 没有新内容时默认不发信（`sendWhenEmpty: false`），避免打扰。改成 `true` 会每天发一封「今日无更新」。
- 单封邮件最多 `maxItemsPerDigest` 条；超出部分留在下次推送。

## HTTP API

除 `/healthz` 外都需要 `Authorization: Bearer $API_TOKEN`。

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/healthz` | 容器健康、最近采集/推送、待发数、feed 错误 |
| GET | `/api/v1/overview?limit=50` | 客户端聚合接口：状态、订阅、最新日报与条目 |
| GET | `/api/v1/subscriptions` | 当前订阅列表 |
| POST | `/api/v1/subscriptions` | 添加订阅（知乎 / B站 / RSS） |
| PATCH | `/api/v1/subscriptions/:id` | 启用 / 停用订阅 |
| POST | `/api/v1/subscriptions/:id/refresh` | 立即抓取单个订阅 |
| DELETE | `/api/v1/subscriptions/:id` | 删除订阅 |
| GET | `/api/v1/digests/latest` | 最新成功推送的 JSON（含综述、条目） |
| POST | `/api/v1/digests/run` | 异步触发一次推送；运行中 409，SMTP 未配置 503 |
| GET | `/api/v1/items?since=ISO&limit=50&q=关键词` | 已采集条目；带 `q` 时按标题/摘要/正文/作者搜索 |

示例：

```bash
TOKEN=$(grep '^API_TOKEN=' .env | cut -d= -f2-)
curl -s -H "Authorization: Bearer $TOKEN" http://127.0.0.1:8787/api/v1/digests/latest
```

### Flutter 客户端

仓库里的 [app/](app/) 是一个 Flutter 跨平台客户端，读取 `/api/v1/overview`：

```bash
cd app
flutter pub get
flutter run -d chrome --web-port 5173
```

打开后在「设置」里填服务地址和 `.env` 中的 `API_TOKEN`。手机访问需要把 `8787` 暴露到局域网或通过 Tailscale 连接；详细说明、构建方式和平台支持见 [app/README.md](app/README.md)。

API 已为 Web 客户端开启 CORS，但所有 `/api/` 读取与写入仍要求 Bearer Token。

添加 B站动态示例：

```bash
curl -X POST http://127.0.0.1:8787/api/v1/subscriptions \
  -H "Authorization: Bearer $API_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"platform":"bilibili","name":"某UP","identifier":"123456","sources":["dynamic"]}'
```

`POST /api/v1/subscriptions` 默认只创建；加 `?refresh=1` 会在返回前立即抓取一次（App 添加订阅时使用）。单独重试某个订阅用 `POST /api/v1/subscriptions/:id/refresh`。

首次启动会把 `feeds.yaml` 里的作者和 RSS 导入 SQLite；导入完成后修改 YAML 不会覆盖已有订阅。

Home Assistant 接入示例见 [docs/home-assistant.md](docs/home-assistant.md)。

## 故障排查

| 现象 | 处理 |
|---|---|
| `readhub-rsshub` unhealthy | `docker compose logs rsshub`；确认 Redis healthy；`curl 127.0.0.1:1200/healthz` |
| B站动态 503 / 空内容 | 在 `config/rsshub.env` 配置 `BILIBILI_COOKIE_<UID>`（动态需要整段 Cookie），重启 `rsshub`；RSSHub 偶发 503 会自动重试 |
| feed 返回 403 / Cloudflare 页面 | 配置或更新 `ZHIHU_COOKIES`，`docker compose up -d --force-recreate rsshub`；仍失败可尝试完整 Cookie 串，或改用 `/answers` + `/posts` + `/pins` 组合 |
| `NotFoundError: route does not exist` | RSSHub 版本与路由不匹配；更新镜像 `docker compose pull rsshub` 后重建 |
| Cookie 检查 `{"code":-1}` | 未配置/已过期；重新导出 `d_c0`、`__zse_ck` |
| 163/126 报 `535 Authentication failed` 或 `550 User is locked` | `SMTP_PASS` 必须是授权码；`SMTP_HOST` 与邮箱域名匹配（163→smtp.163.com，126→smtp.126.com）；`SMTP_USER` 必须是完整邮箱；`MAIL_FROM` 必须等于 `SMTP_USER`；必要时在网页版解锁账号 |
| 收不到邮件 | 看 `docker compose logs digest`；检查垃圾箱；先跑 `test-email`；确认 `sendWhenEmpty` 与待发数 |
| LLM 401 | Key 无效或 `LLM_BASE_URL` 不对；opencode 的兼容前缀是 `/inference/openai/v1`；无 Key 时会自动降级，不影响收信 |
| LLM 402 / `Insufficient balance` | 账户余额不足；充值后无需改代码，下一次 digest 会自动带综述。也可把 `LLM_BASE_URL` / `LLM_MODEL` / `LLM_API_KEY` 换成其他有额度的 OpenAI 兼容服务 |
| 19:00 没发 | 看 healthz 的 `lastDigestAt`/`pending`；机器休眠或容器重启会在 12h 内补发；`digestRetryCron` 会在 21:00 重试 |
| 重复收到同一条 | 检查 canonical URL 是否被不同链接形式绕过；`data/readhub.db` 的 `items.canonical_url` 是唯一键 |

## 安全

- `.env`、`data/` 不进 git；`.env` 权限设为 600。
- RSSHub（1200）和 API（8787）只绑定 `127.0.0.1`，不暴露公网。
- `API_TOKEN` 只放在 `.env` 与 HA `secrets.yaml`，不要写进 URL。
- 知乎 Cookie、SMTP 授权码、LLM Key 都可以单独轮换；轮换后重建对应容器。
- 邮件内容全部做 HTML 转义，链接只允许 http/https，不加载外部图片/脚本。

## 本地开发

```bash
npm install
npm test
npm run build
npm run cli -- ingest          # 需要 RSSHUB_BASE_URL=http://127.0.0.1:1200
npm run cli -- digest --dry-run --no-llm
```

测试覆盖：URL 规范化、类型识别、标题清洗、RSS 解析/重试、去重/基线、待发与标记、LLM JSON/降级、HTML 转义、API 鉴权、SMTP 失败保持待发等。

## 已知限制

- 知乎反爬与 Cookie 有效期是外部风险；失败时会记录并在邮件页脚提示，不会伪造成功。
- Digest 支持知乎、B站和任意 RSS；没有传统 Web 管理后台，订阅管理在 Flutter 客户端里。
- SQLite 单实例，适合个人规模；多实例部署需要换成 Postgres/外部队列。
- LLM 综述是导读，可能有概括偏差；原文链接始终保留。

## 目录

```
src/            config / db / rsshub / normalize / llm / render / mailer / service / scheduler / server
app/            Flutter 跨平台客户端（阅读流 / 设置 / 日报摘要 / Android 发布）
config/         feeds.yaml（初始订阅种子、时间、条数）
test/           单元与集成测试 + RSS fixture
data/           SQLite 与 outbox（运行时生成，gitignore）
docs/           Home Assistant 接入示例
.github/        Android Release CI
```
