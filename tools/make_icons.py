"""Draws the TableLink icons and writes them where each build needs them.

    App:        a table with a phone standing on it (the phone shows a d20)
    Companion:  a monitor with a d20 on the screen

    companion/.venv/Scripts/python tools/make_icons.py     (needs Pillow)

Everything is drawn in code, so the icons can be tweaked and regenerated.
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "app"
SS = 4                       # supersampling for smooth edges
N = 1024 * SS                # drawing canvas

RED = (139, 46, 46)
RED_DARK = (94, 30, 30)
RED_LIGHT = (176, 70, 64)
CREAM = (243, 233, 210)
WOOD_TOP = (192, 133, 82)
WOOD_EDGE = (140, 90, 50)
WOOD_LEG = (105, 66, 36)
INK = (30, 30, 36)


def s(v: float) -> int:
    return int(round(v * SS))


def font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for name in ("arialbd.ttf", "Arial Bold.ttf", "DejaVuSans-Bold.ttf", "LiberationSans-Bold.ttf"):
        try:
            return ImageFont.truetype(name, s(size))
        except OSError:
            continue
    return ImageFont.load_default()


def gradient_rounded(size: int, top: tuple, bottom: tuple, radius: int) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    grad = Image.new("RGBA", (size, size))
    gd = ImageDraw.Draw(grad)
    for y in range(size):
        t = y / (size - 1)
        gd.line([(0, y), (size, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,))
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    img.paste(grad, (0, 0), mask)
    return img


def d20(draw: ImageDraw.ImageDraw, cx: float, cy: float, r: float, face=RED, line=CREAM, number=True):
    """A d20 seen face-on: hexagon outline with the central triangle face."""
    hexv = [(cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a))) for a in (-90, -30, 30, 90, 150, 210)]
    tri = [(cx + 0.58 * r * math.cos(math.radians(a)), cy + 0.58 * r * math.sin(math.radians(a))) for a in (-90, 30, 150)]
    draw.polygon([(s(x), s(y)) for x, y in hexv], fill=face)
    w = s(max(r * 0.06, 2))
    links = [(0, 0), (0, 1), (0, 5), (1, 1), (1, 2), (1, 3), (2, 3), (2, 4), (2, 5)]
    for ti, hi in links:
        draw.line([(s(tri[ti][0]), s(tri[ti][1])), (s(hexv[hi][0]), s(hexv[hi][1]))], fill=line, width=w)
    draw.line([(s(x), s(y)) for x, y in tri + [tri[0]]], fill=line, width=w, joint="curve")
    draw.line([(s(x), s(y)) for x, y in hexv + [hexv[0]]], fill=line, width=w, joint="curve")
    if number:
        f = font(int(r * 0.42))
        draw.text((s(cx), s(cy + r * 0.06)), "20", font=f, fill=line, anchor="mm")


# ---------------------------------------------------------------- app icon

def draw_table_phone(img: Image.Image, scale: float = 1.0, ox: float = 0, oy: float = 0):
    """Table + phone, in 1024-unit coordinates (scaled/offset for the adaptive foreground)."""
    d = ImageDraw.Draw(img)

    def P(x, y):
        return (s(ox + x * scale), s(oy + y * scale))

    # legs, front edge, top
    for x0 in (178, 786):
        d.rectangle([P(x0, 745), P(x0 + 60, 905)], fill=WOOD_LEG)
    d.polygon([P(118, 712), P(906, 712), P(906, 760), P(118, 760)], fill=WOOD_EDGE)
    d.polygon([P(196, 630), P(828, 630), P(906, 712), P(118, 712)], fill=WOOD_TOP)
    # phone shadow on the table
    d.ellipse([P(380, 668), P(644, 704)], fill=(90, 55, 30))
    # phone standing on the table
    d.rounded_rectangle([P(392, 196), P(632, 686)], radius=s(34 * scale), fill=INK)
    d.rounded_rectangle([P(410, 236), P(614, 646)], radius=s(14 * scale), fill=CREAM)
    d.rounded_rectangle([P(482, 212), P(542, 222)], radius=s(5 * scale), fill=(70, 70, 80))   # speaker
    d20(d, ox + 512 * scale, oy + 440 * scale, 82 * scale, face=RED, line=CREAM)


def app_icon(rounded=True) -> Image.Image:
    if rounded:
        img = gradient_rounded(N, RED_LIGHT, RED_DARK, s(200))
    else:
        img = gradient_rounded(N, RED_LIGHT, RED_DARK, 0)
    draw_table_phone(img)
    return img.resize((1024, 1024), Image.LANCZOS)


def app_foreground() -> Image.Image:
    """Android adaptive icon foreground: art inside the central safe zone (66/108)."""
    img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    k = 0.62
    draw_table_phone(img, scale=k, ox=(1024 - 1024 * k) / 2, oy=(1024 - 1024 * k) / 2 - 10)
    return img.resize((1024, 1024), Image.LANCZOS)


# ---------------------------------------------------------------- companion icon

def companion_icon() -> Image.Image:
    img = gradient_rounded(N, (52, 68, 86), (24, 31, 40), s(200))
    d = ImageDraw.Draw(img)
    # stand
    d.polygon([(s(452), s(700)), (s(572), s(700)), (s(600), s(830)), (s(424), s(830))], fill=(150, 156, 166))
    d.rounded_rectangle([s(300), s(818), s(724), s(868)], radius=s(25), fill=(180, 186, 196))
    # monitor
    d.rounded_rectangle([s(120), s(170), s(904), s(716)], radius=s(42), fill=(15, 17, 21))
    screen = gradient_rounded(s(744), (44, 92, 138), (24, 52, 84), s(14))
    screen = screen.crop((0, 0, s(744), s(486)))
    img.paste(screen, (s(140), s(190)), screen)
    d = ImageDraw.Draw(img)
    d.ellipse([s(504), s(696), s(520), s(712)], fill=(80, 200, 120))   # power light
    d20(d, 512, 435, 170, face=RED, line=CREAM)
    return img.resize((1024, 1024), Image.LANCZOS)


# ---------------------------------------------------------------- writers

def save_png(img: Image.Image, path: Path, size: int):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.resize((size, size), Image.LANCZOS).save(path)


def save_ico(img: Image.Image, path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


def main() -> int:
    out = ROOT / "assets" / "icons"
    out.mkdir(parents=True, exist_ok=True)
    app = app_icon()
    fg = app_foreground()
    comp = companion_icon()
    app.save(out / "app_icon.png")
    fg.save(out / "app_icon_foreground.png")
    comp.save(out / "companion_icon.png")

    # Android: legacy icons (Android 7) + adaptive icons (Android 8+)
    res = APP / "android" / "app" / "src" / "main" / "res"
    for folder, px, fpx in (("mdpi", 48, 108), ("hdpi", 72, 162), ("xhdpi", 96, 216),
                            ("xxhdpi", 144, 324), ("xxxhdpi", 192, 432)):
        save_png(app, res / f"mipmap-{folder}" / "ic_launcher.png", px)
        save_png(fg, res / f"mipmap-{folder}" / "ic_launcher_foreground.png", fpx)
    (res / "mipmap-anydpi-v26").mkdir(parents=True, exist_ok=True)
    (res / "mipmap-anydpi-v26" / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '</adaptive-icon>\n', encoding="utf-8")
    (res / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        '    <color name="ic_launcher_background">#8B2E2E</color>\n</resources>\n', encoding="utf-8")

    # Windows app
    save_ico(app, APP / "windows" / "runner" / "resources" / "app_icon.ico")

    # macOS app (sizes from its Contents.json)
    mac = APP / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    if mac.is_dir():
        for entry in json.loads((mac / "Contents.json").read_text(encoding="utf-8")).get("images", []):
            fn = entry.get("filename")
            if fn:
                px = int(float(entry["size"].split("x")[0]) * int(entry["scale"].rstrip("x")))
                save_png(app, mac / fn, px)

    # Companion executable
    save_ico(comp, ROOT / "companion" / "icon.ico")
    save_png(comp, ROOT / "companion" / "icon.png", 512)
    print(f"Icons written ({out.relative_to(ROOT)}, Android, Windows, macOS, companion).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
