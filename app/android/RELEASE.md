# Android 发布

OutOfCocoon 的 Android 包名是 `com.outofcocoon.app`，发布产物为 AAB（Google Play）和可选 APK（侧载测试）。

当前构建链：Flutter 3.50.3、Gradle 9.5.0、AGP 9.3.1、Kotlin 2.4.20、compileSdk 36。

## 1. 准备环境

需要 JDK 17+ 和 Android SDK（`compileSdk 36`、`build-tools`、`platform-tools`）：

```bash
flutter doctor -v
flutter doctor --android-licenses
```

`flutter doctor` 的 Android toolchain 必须是 ✓，否则只能构建 Web。

## 2. 生成上传密钥（只需一次）

```bash
cd app/android
keytool -genkey -v \
  -keystore upload-keystore.jks \
  -storetype JKS \
  -keyalg RSA \
  -keysize 2048 \
  -validity 10000 \
  -alias upload
```

把生成的文件和密码备份到密码管理器 / 离线介质。**丢失上传密钥后无法更新已发布的应用**（除非在 Play Console 走密钥重置流程）。

## 3. 配置签名

```bash
cd app/android
cp key.properties.example key.properties
```

编辑 `key.properties`：

```properties
storePassword=你的keystore密码
keyPassword=你的key密码
keyAlias=upload
storeFile=upload-keystore.jks
```

`key.properties` 和 `*.jks` 都已在 `.gitignore` 中，不要提交。Gradle 会在 `app/android/` 下查找密钥文件。

## 4. 构建

```bash
cd app
flutter pub get
flutter build appbundle --release
```

产物：

```text
build/app/outputs/bundle/release/app-release.aab
```

侧载 APK：

```bash
flutter build apk --release
# 或按 ABI 拆分，体积更小
flutter build apk --release --split-per-abi
```

产物在 `build/app/outputs/flutter-apk/`。

没有 `key.properties` 时，Gradle 会回退到 debug 签名，方便本地验证；这种包不能上传 Google Play。

## 5. 上传 Google Play

1. Play Console 创建应用，包名填 `com.outofcocoon.app`。
2. 开启 **Play App Signing**，上传密钥只用于上传 AAB。
3. 上传 `app-release.aab`，先走 Internal testing。
4. 补齐商店资料、内容分级、数据安全表单、隐私政策。
5. 每次发版递增 `app/pubspec.yaml` 的 `version`，例如 `0.1.0+1` → `0.1.0+2`。

## 6. GitHub Release 与官网下载页

仓库提供 GitHub Actions 自动发布：

- 推送 `v*` tag（例如 `v0.1.3`）或手动触发 `.github/workflows/android-release.yml`，会运行分析测试并构建签名 APK / AAB。
- tag 构建成功后自动创建 GitHub Release，上传固定文件名 `OutOfCocoon.apk` / `OutOfCocoon.aab`。
- 推送到 `master` 时，`.github/workflows/pages.yml` 会把 `site/` 部署到 GitHub Pages，下载页的 APK 按钮指向最新 Release 的 `OutOfCocoon.apk`。
- 发布新版本时同步修改 `app/pubspec.yaml` 的 `version` 并打新 tag。

## 7. CI（可选）

仓库提供 `.github/workflows/android-release.yml`，在打 `v*` tag 或手动触发时构建 AAB。需要在仓库 Secrets 配置：

| Secret | 内容 |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 upload-keystore.jks` 的输出 |
| `ANDROID_STORE_PASSWORD` | keystore 密码 |
| `ANDROID_KEY_PASSWORD` | key 密码 |
| `ANDROID_KEY_ALIAS` | 默认 `upload` |

手动触发：GitHub → Actions → Android Release → Run workflow。构建产物会作为 artifact 上传。

## 发布前检查

- `flutter analyze` 无问题，`flutter test` 全通过。
- `flutter build appbundle --release` 成功，且 `jarsigner -verify` / Play Console 显示证书不是 debug。
- 版本号已递增。
- 上传密钥和密码已备份。
- 隐私政策与实际采集内容一致（OutOfCocoon 只读取自己的服务端 API）。
