# ReadHub Flutter 客户端

一个用 Flutter 写的 ReadHub 跨平台客户端：手机、平板、桌面和浏览器共用同一套界面。它读取 ReadHub 的 HTTP API，展示最新日报摘要、待推送数量、作者健康状态和已采集条目，并支持直接打开知乎原文。

## 功能

- 极简阅读流：最新日报摘要 + 平铺条目，不用卡片、渐变、筛选器和统计面板。
- 条目只保留类型、作者、相对时间、标题和两行摘要，点击打开知乎原文。
- 设置：服务地址、API Token、浅色 / 深色 / 跟随系统主题。
- 连接测试：保存前先验证地址与 Token。
- 跨平台：Android、iOS、Web、Linux、macOS、Windows。

## 环境

- Flutter 3.47 或更新版本（推荐当前 stable 3.50.3，Dart 3.13+）。
- 已运行的 ReadHub 服务，`.env` 中配置了 `API_TOKEN`。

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

首次打开会进入引导页，点「设置连接」填写：

| 字段 | 示例 | 说明 |
|---|---|---|
| 服务地址 | `http://127.0.0.1:8787` | 电脑 / 浏览器 |
|  | `http://10.0.2.2:8787` | Android 模拟器访问宿主机 |
| API Token | `.env` 里的 `API_TOKEN` | 只保存在本机 |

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
