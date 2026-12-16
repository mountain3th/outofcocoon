# OutOfCocoon · 茧外 — 图标资产

当前图标来自用户提供的 AI Studio 版本（`outofcocoon-icon.svg`）：
浅色温润底上，半透明亚克力质感的彩色方块拼出一只蝴蝶，左下与右下有若隐若现的
灰银弧线暗示“茧壳裂口”，整体表达「多来源信息碰撞融合、破茧而出」。

## 文件

- `outofcocoon-icon.svg` — 源 SVG（圆角浅色卡片，透明圆角外）
- `outofcocoon-icon.png` — 1024×1024 圆角透明版（预览 / Web）
- `outofcocoon-icon-square.png` — 1024×1024 全出血不透明版（iOS / maskable / 商店）
- `outofcocoon-icon-preview.png` — 总览图（深浅底、小尺寸、色板、设计意象）
- `sizes/` — 512 / 256 / 192 / 128 / 64 / 48 / 32 预览用及 1024 方形版
- `render_icons.py` — 重新渲染并同步到 Android / iOS / Web / macOS / Windows 的脚本

## 重新生成

依赖 Python 3 + Pillow 与 Chrome（无头栅格化 SVG）：

```bash
python3 docs/branding/render_icons.py
```

脚本会同时更新：

- `app/android/app/src/main/res/mipmap-*/ic_launcher.png`
- `app/ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png`（不透明 RGB，无 alpha）
- `app/web/icons/Icon-*.png`、`app/web/favicon.png`
- `app/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_*.png`
- `app/windows/runner/resources/app_icon.ico`

## 应用身份

- 应用名：**OutOfCocoon（茧外）**
- Android `applicationId` / `namespace`：`com.outofcocoon.app`
- iOS bundle id：`com.outofcocoon.app`
- Flutter 包名：`out_of_cocoon`
- 显示名：图标下为「茧外」，应用标题为 `OutOfCocoon · 茧外`
- 本地存储 key 仍保留 `readhub.*` 前缀，避免升级后丢失已有设置与本地数据。
