"""生成 App 图标：拱门（隧道）+ 播放三角。

记号就两个形：一个拱（回家的隧道口），开口里一个播放三角（看片）。
几何画在 108×108 的网格上（Android 自适应图标的标准画布），按目标尺寸超采样后缩小。

两种配色：
  A 陶土橙底 + 米白记号（桌面上的亮块，最醒目）
  B 暖黑底 + 陶土橙记号（和 App 内一致）

用法：python tool/make_app_icon.py
"""
import io
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GRID = 108

ACCENT = (217, 119, 82)
ACCENT_TOP = (225, 128, 90)
ACCENT_DARK = (196, 96, 62)
CREAM = (251, 246, 239)
INK = (23, 20, 17)
INK_RAISED = (34, 28, 23)

# 拱的几何（108 网格）
ARCH_LEFT = 27.0
ARCH_RIGHT = 81.0
ARCH_TOP = 23.0
ARCH_BOTTOM = 85.0
ARCH_THICKNESS = 10.5
# 播放三角：浮在拱的开口里，实心记号
PLAY = [(43.5, 46.0), (43.5, 75.0), (66.0, 60.5)]


def _supersample(size):
    """目标越小，超采样倍数越高，边缘才干净。"""
    return max(4, min(12, 2048 // max(1, size)))


def mark_mask(size):
    """记号的 alpha 掩膜：拱（开口挖空）+ 开口里的播放三角。"""
    factor = _supersample(size)
    px = size * factor
    s = px / GRID
    mask = Image.new('L', (px, px), 0)
    d = ImageDraw.Draw(mask)

    x0, x1 = ARCH_LEFT * s, ARCH_RIGHT * s
    y0, y1 = ARCH_TOP * s, ARCH_BOTTOM * s
    half = (x1 - x0) / 2
    t = ARCH_THICKNESS * s

    # 拱：上半圆 + 下半矩形
    d.ellipse([x0, y0, x1, y0 + 2 * half], fill=255)
    d.rectangle([x0, y0 + half, x1, y1], fill=255)

    # 开口：同样形状缩一圈，底边开到外面（拱门是通的）
    ix0, ix1 = x0 + t, x1 - t
    iy0 = y0 + t
    ihalf = (ix1 - ix0) / 2
    d.ellipse([ix0, iy0, ix1, iy0 + 2 * ihalf], fill=0)
    d.rectangle([ix0, iy0 + ihalf, ix1, y1 + 4 * s], fill=0)

    # 播放三角：开口里的实心记号
    d.polygon([(x * s, y * s) for x, y in PLAY], fill=255)
    return mask


def draw_mark(size, color):
    """透明底上的记号（铺满画布，供圆角方块图标用）。"""
    factor = _supersample(size)
    px = size * factor
    img = Image.new('RGBA', (px, px), color + (0,))
    img.putalpha(mark_mask(size))
    return img.resize((size, size), Image.LANCZOS)


# 自适应图标的安全区是直径 66dp 的圆；记号缩到 0.78 才不会被圆形遮罩切到
GLYPH_SCALE = 0.78


def draw_glyph(size, color):
    """自适应图标前景：整块 108dp 画布，记号缩进安全区居中。"""
    inner = max(1, round(size * GLYPH_SCALE))
    glyph = draw_mark(inner, color)
    canvas = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    offset = (size - inner) // 2
    canvas.alpha_composite(glyph, (offset, offset))
    return canvas


def tile(size, top_color, bottom_color, radius_ratio=0.225, circle=False):
    """圆角方块（或圆形）底，带一点自上而下的明暗。"""
    factor = _supersample(size)
    px = size * factor
    grad = Image.new('RGBA', (px, px))
    gd = ImageDraw.Draw(grad)
    for y in range(px):
        f = y / max(1, px - 1)
        gd.line(
            [(0, y), (px, y)],
            fill=tuple(
                round(top_color[i] + (bottom_color[i] - top_color[i]) * f)
                for i in range(3)
            )
            + (255,),
        )
    mask = Image.new('L', (px, px), 0)
    md = ImageDraw.Draw(mask)
    if circle:
        md.ellipse([0, 0, px, px], fill=255)
    else:
        md.rounded_rectangle([0, 0, px, px], radius_ratio * px, fill=255)
    grad.putalpha(mask)
    return grad.resize((size, size), Image.LANCZOS)


def compose(size, bg, mark):
    out = bg.copy()
    out.alpha_composite(mark)
    return out


def icon(size, bg_colors, mark_color, circle=False):
    return compose(
        size,
        tile(size, bg_colors[0], bg_colors[1], circle=circle),
        draw_mark(size, mark_color),
    )


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)


def preview_sheet(variants):
    """每种配色一行，四档尺寸各占一格；浅底、深底各排一遍；最后一行是圆形遮罩。"""
    sizes = (192, 96, 48, 32)
    cell_w = max(sizes) + 32
    pad = 24
    width = pad * 2 + cell_w * len(sizes)
    row_h = max(sizes) + 32
    height = pad * 2 + row_h * (len(variants) * 2 + 2)
    sheet = Image.new('RGBA', (width, height), (245, 241, 235, 255))
    d = ImageDraw.Draw(sheet)
    background = (245, 241, 235, 255)
    dark = (23, 20, 17, 255)
    row = 0
    for bg in (background, dark):
        for name, make in variants:
            top = pad + row * row_h
            d.rectangle([0, top - 8, width, top + row_h - 8], fill=bg)
            for col, size in enumerate(sizes):
                img = make(size)
                x = pad + col * cell_w + (cell_w - size) // 2
                y = top + (row_h - 16 - size) // 2
                sheet.alpha_composite(img, (x, y))
            row += 1
    # 圆形遮罩下的样子（自适应图标在圆角/圆形桌面上的实际显示）
    for bg in (background, dark):
        top = pad + row * row_h
        d.rectangle([0, top - 8, width, top + row_h - 8], fill=bg)
        for col, size in enumerate(sizes):
            circle = Image.new('RGBA', (size, size), (0, 0, 0, 0))
            ImageDraw.Draw(circle).ellipse([0, 0, size - 1, size - 1], fill=ACCENT_TOP + (255,))
            circle.alpha_composite(draw_glyph(size, CREAM))
            x = pad + col * cell_w + (cell_w - size) // 2
            y = top + (row_h - 16 - size) // 2
            sheet.alpha_composite(circle, (x, y))
        row += 1
    return sheet


def main():
    variant_a = lambda size: icon(size, (ACCENT_TOP, ACCENT_DARK), CREAM)  # noqa: E731
    variant_b = lambda size: icon(size, (INK_RAISED, INK), ACCENT)  # noqa: E731
    variant_round = lambda size: icon(  # noqa: E731
        size, (ACCENT_TOP, ACCENT_DARK), CREAM, circle=True
    )

    out = os.path.join(ROOT, 'assets', 'icon')
    save(variant_a(1024), os.path.join(out, 'icon.png'))
    save(variant_b(1024), os.path.join(out, 'icon_dark_tile.png'))
    save(
        preview_sheet([('A 陶土橙底', variant_a), ('B 暖黑底', variant_b)]),
        os.path.join(ROOT, 'build', 'icon', 'preview.png'),
    )

    res = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')
    densities = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    for name, scale in densities.items():
        folder = os.path.join(res, f'mipmap-{name}')
        save(variant_a(round(48 * scale)), os.path.join(folder, 'ic_launcher.png'))
        save(variant_round(round(48 * scale)), os.path.join(folder, 'ic_launcher_round.png'))
        # 自适应图标前景：108dp 画布，记号缩进安全区
        save(draw_glyph(round(GRID * scale), CREAM), os.path.join(folder, 'ic_launcher_foreground.png'))
        # Android 13 主题图标的单色层
        save(
            draw_glyph(round(GRID * scale), (255, 255, 255)),
            os.path.join(folder, 'ic_launcher_monochrome.png'),
        )

    anydpi = os.path.join(res, 'mipmap-anydpi-v26')
    os.makedirs(anydpi, exist_ok=True)
    adaptive = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
"""
    for name in ('ic_launcher.xml', 'ic_launcher_round.xml'):
        io.open(os.path.join(anydpi, name), 'w', encoding='utf-8', newline='\n').write(adaptive)

    colors = os.path.join(res, 'values', 'colors.xml')
    s = io.open(colors, encoding='utf-8').read()
    if 'ic_launcher_background' not in s:
        s = s.replace(
            '</resources>',
            '    <!-- 自适应图标的底色：陶土橙的上端色 -->\n'
            '    <color name="ic_launcher_background">#E1805A</color>\n'
            '</resources>',
        )
        io.open(colors, 'w', encoding='utf-8', newline='\n').write(s)
    print('icons written')


if __name__ == '__main__':
    main()
