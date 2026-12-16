#!/usr/bin/env python3
"""Render the OutOfCocoon / 茧外 app icon from outofcocoon-icon.svg and
propagate it to Android, iOS, Web, macOS and Windows icon assets.

Requires: Python 3 + Pillow, and Google Chrome (headless) for SVG rasterization.
Run from repo root:
    python3 docs/branding/render_icons.py
"""
from __future__ import annotations

import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

BRAND_DIR = Path(__file__).resolve().parent
REPO_ROOT = BRAND_DIR.parent.parent
APP_DIR = REPO_ROOT / "app"
SOURCE_SVG = BRAND_DIR / "outofcocoon-icon.svg"
SIZE = 1024


def _chrome_bin() -> str:
    for name in ("google-chrome", "google-chrome-stable", "chromium", "chromium-browser"):
        path = shutil.which(name)
        if path:
            return path
    raise RuntimeError("Google Chrome / Chromium not found for SVG rasterization")


def render_svg(svg_text: str, out_png: Path, transparent: bool) -> None:
    """Rasterize inline SVG at 1024x1024 with headless Chrome."""
    html = (
        "<!doctype html><html><head><style>"
        "html,body{margin:0;padding:0;background:transparent;overflow:hidden}"
        f"svg{{display:block;width:{SIZE}px;height:{SIZE}px}}"
        "</style></head><body>\n"
        f"{svg_text}\n</body></html>"
    )
    with tempfile.TemporaryDirectory(prefix="outofcocoon-icon-") as tmp:
        tmp_path = Path(tmp)
        html_path = tmp_path / "icon.html"
        html_path.write_text(html, encoding="utf-8")
        profile = tmp_path / "chrome-profile"
        profile.mkdir()
        cmd = [
            _chrome_bin(),
            "--headless=new",
            "--no-sandbox",
            "--disable-gpu",
            "--hide-scrollbars",
            f"--user-data-dir={profile}",
            f"--window-size={SIZE},{SIZE}",
            "--force-device-scale-factor=1",
            f"--screenshot={out_png}",
        ]
        if transparent:
            cmd.append("--default-background-color=00000000")
        cmd.append(html_path.as_uri())
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def square_svg(svg_text: str) -> str:
    """Full-bleed opaque variant for iOS / maskable / store icons."""
    text = svg_text.replace(
        '<rect width="512" height="512" rx="115" fill="url(#bgB_Light)"/>',
        '<rect width="512" height="512" fill="url(#bgB_Light)"/>',
    )
    # Drop the rounded-card hairline border.
    text = text.replace(
        '  <rect x="1" y="1" width="510" height="510" rx="114" stroke="#E2E8F0" stroke-width="2"/>\n',
        "",
    )
    return text


def save_resized(src: Image.Image, path: Path, size: int, opaque: bool = False) -> None:
    img = src.resize((size, size), Image.Resampling.LANCZOS)
    if opaque:
        if img.mode == "RGBA":
            background = Image.new("RGB", img.size, (255, 255, 255))
            background.paste(img, mask=img.getchannel("A"))
            img = background
        else:
            img = img.convert("RGB")
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, "PNG")


def make_preview(rounded: Image.Image, square: Image.Image) -> Image.Image:
    W, H = 1600, 1040
    sheet = Image.new("RGB", (W, H), "#F4F1EB")
    d = ImageDraw.Draw(sheet)

    def font(path: str, size: int, index: int = 0):
        try:
            return ImageFont.truetype(path, size, index=index)
        except Exception:
            return ImageFont.load_default()

    bold = font("/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc", 44, 2)
    mid = font("/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc", 27, 2)
    sub = font("/usr/share/fonts/opentype/noto/NotoSansCJK-Medium.ttc", 24, 2)
    small = font("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc", 19, 2)
    tiny = font("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc", 16, 2)

    d.text((70, 46), "OutOfCocoon · 茧外", font=bold, fill="#0F172A")
    d.text((72, 108), "App icon — translucent mosaic butterfly breaking out of the cocoon", font=sub, fill="#64748B")

    def masked(img: Image.Image, size: int, radius_ratio: float = 0.225) -> Image.Image:
        im = img.resize((size, size), Image.Resampling.LANCZOS).convert("RGBA")
        mask = Image.new("L", (size * 4, size * 4), 0)
        md = ImageDraw.Draw(mask)
        md.rounded_rectangle(
            [0, 0, size * 4 - 1, size * 4 - 1],
            radius=int(size * 4 * radius_ratio),
            fill=255,
        )
        mask = mask.resize((size, size), Image.Resampling.LANCZOS)
        im.putalpha(mask)
        return im

    def paste_card(img: Image.Image, x: int, y: int, size: int, bg: str, radius: int) -> None:
        d.rounded_rectangle([x - 26, y - 26, x + size + 26, y + size + 26], radius=radius, fill=bg)
        ic = masked(img, size)
        sheet.paste(ic, (x, y), ic)

    # large preview on dark and light cards
    paste_card(rounded, 140, 200, 400, "#0B1020", 100)
    d.text((140, 660), "深色底 / 主图标  Dark", font=small, fill="#64748B")
    paste_card(rounded, 610, 200, 400, "#EAEFF5", 100)
    d.text((610, 660), "浅色底 / 备选  Light", font=small, fill="#64748B")

    # small sizes strip
    d.text((110, 760), "Small sizes · 小尺寸", font=mid, fill="#0F172A")
    x = 110
    y = 820
    for size in (128, 96, 64, 48, 32, 24):
        card = max(size + 28, 76)
        d.rounded_rectangle([x, y + (150 - card) // 2, x + card, y + (150 - card) // 2 + card], radius=22, fill="#FFFFFF")
        ic = masked(square if size <= 48 else rounded, size)
        sheet.paste(ic, (x + (card - size) // 2, y + (150 - card) // 2 + (card - size) // 2), ic)
        d.text((x, y + 158), f"{size}px", font=tiny, fill="#64748B")
        x += card + 26

    # palette
    d.text((1080, 190), "Palette", font=mid, fill="#0F172A")
    swatches = [
        ("#FF4D8D", "玫红"), ("#FACC15", "明黄"), ("#8B5CF6", "紫罗兰"),
        ("#22D3EE", "青"), ("#34D399", "薄荷"), ("#38BDF8", "天蓝"),
        ("#FB923C", "橙"), ("#0F172A", "墨"), ("#F8FAFC", "温润白"),
    ]
    for i, (hexv, name) in enumerate(swatches):
        col, row = i % 3, i // 3
        sx = 1080 + col * 165
        sy = 250 + row * 120
        d.ellipse([sx, sy, sx + 54, sy + 54], fill=hexv, outline="#CBD5E1")
        d.text((sx, sy + 62), hexv, font=tiny, fill="#64748B")
        d.text((sx, sy + 84), name, font=tiny, fill="#64748B")

    d.text((1080, 700), "设计意象", font=mid, fill="#0F172A")
    notes = [
        "半透明叠色方块 = 不同平台/频道的信息碎片",
        "交叠处混出新色 = 跨来源碰撞、融合成新视角",
        "灰银弧线 + 裂口 = 破开的茧壳，向右上飞出去",
    ]
    for i, line in enumerate(notes):
        d.text((1080, 748 + i * 38), line, font=small, fill="#64748B")

    d.text(
        (110, 1010),
        "Tiles = sources & channels  ·  Overlap = new perspectives  ·  Broken arcs = out of the cocoon",
        font=tiny,
        fill="#94A3B8",
    )
    return sheet


def propagate(rounded: Image.Image, square: Image.Image) -> None:
    # ---- Android mipmaps (legacy launcher icon, transparent rounded corners) ----
    mipmaps = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    res_dir = APP_DIR / "android/app/src/main/res"
    for folder, size in mipmaps.items():
        save_resized(rounded, res_dir / folder / "ic_launcher.png", size)

    # ---- iOS AppIcon (opaque RGB, iOS rejects alpha) ----
    ios_icons = {
        "Icon-App-20x20@1x.png": 20,
        "Icon-App-20x20@2x.png": 40,
        "Icon-App-20x20@3x.png": 60,
        "Icon-App-29x29@1x.png": 29,
        "Icon-App-29x29@2x.png": 58,
        "Icon-App-29x29@3x.png": 87,
        "Icon-App-40x40@1x.png": 40,
        "Icon-App-40x40@2x.png": 80,
        "Icon-App-40x40@3x.png": 120,
        "Icon-App-60x60@2x.png": 120,
        "Icon-App-60x60@3x.png": 180,
        "Icon-App-76x76@1x.png": 76,
        "Icon-App-76x76@2x.png": 152,
        "Icon-App-83.5x83.5@2x.png": 167,
        "Icon-App-1024x1024@1x.png": 1024,
    }
    ios_dir = APP_DIR / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    for filename, size in ios_icons.items():
        save_resized(square, ios_dir / filename, size, opaque=True)

    # ---- Web ----
    web_icons = APP_DIR / "web/icons"
    save_resized(rounded, web_icons / "Icon-192.png", 192)
    save_resized(rounded, web_icons / "Icon-512.png", 512)
    save_resized(square, web_icons / "Icon-maskable-192.png", 192, opaque=True)
    save_resized(square, web_icons / "Icon-maskable-512.png", 512, opaque=True)
    save_resized(rounded, APP_DIR / "web/favicon.png", 64)

    # ---- macOS ----
    mac_dir = APP_DIR / "macos/Runner/Assets.xcassets/AppIcon.appiconset"
    for filename, size in {
        "app_icon_16.png": 16,
        "app_icon_32.png": 32,
        "app_icon_64.png": 64,
        "app_icon_128.png": 128,
        "app_icon_256.png": 256,
        "app_icon_512.png": 512,
        "app_icon_1024.png": 1024,
    }.items():
        save_resized(rounded, mac_dir / filename, size)

    # ---- Windows .ico ----
    ico_path = APP_DIR / "windows/runner/resources/app_icon.ico"
    ico_base = rounded.resize((256, 256), Image.Resampling.LANCZOS)
    ico_path.parent.mkdir(parents=True, exist_ok=True)
    ico_base.save(ico_path, format="ICO", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


def main() -> None:
    svg_text = SOURCE_SVG.read_text(encoding="utf-8")
    rounded_path = BRAND_DIR / "outofcocoon-icon.png"
    square_path = BRAND_DIR / "outofcocoon-icon-square.png"
    render_svg(svg_text, rounded_path, transparent=True)
    render_svg(square_svg(svg_text), square_path, transparent=False)

    rounded = Image.open(rounded_path).convert("RGBA")
    square = Image.open(square_path).convert("RGB")

    # docs sizes for quick preview / README
    sizes_dir = BRAND_DIR / "sizes"
    sizes_dir.mkdir(exist_ok=True)
    for size in (512, 256, 192, 128, 64, 48, 32):
        save_resized(rounded, sizes_dir / f"outofcocoon-icon-{size}.png", size)
    save_resized(square, sizes_dir / "outofcocoon-icon-square-1024.png", 1024, opaque=True)

    propagate(rounded, square)

    preview = make_preview(rounded, square)
    preview_path = BRAND_DIR / "outofcocoon-icon-preview.png"
    preview.save(preview_path, "PNG")
    print("rendered icon assets:", rounded_path, square_path, preview_path)


if __name__ == "__main__":
    main()
