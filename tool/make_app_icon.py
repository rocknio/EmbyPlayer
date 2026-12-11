"""生成「云幕」的 App 图标：和「云序」同一套语言（米白纸感 + 陶土橙）。

记号：一块影院银幕（圆角屏幕框）+ 顶部垂褶檐幕（幕布）+ 银幕里一枚圆润播放芯。
底：米白纸感微渐变圆角方块 + 一圈浅描边（和云序一致）；Android 旧版图标用满方块，
自适应图标用同一张纸的渐变作背景、记号缩进安全区。

用法：python tool/make_app_icon.py
"""
import io
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GRID = 512
S = 4  # 超采样

PAPER_TOP = (0xFC, 0xFB, 0xF8)
PAPER_BOT = (0xF2, 0xEC, 0xE2)
BORDER = (0xE5, 0xDD, 0xD0)
TERRA = (0xB8, 0x5C, 0x38)
ACCENT_TOP = (0xCE, 0x6D, 0x43)
ACCENT_BOT = (0xA6, 0x4D, 0x2A)

# 银幕的几何（512 网格）：圆角长方形，上下边向内部微弯
# 银幕比画布小一圈，四周留白，别把图标塞满
SCREEN = (108.0, 141.0, 404.0, 383.0, 30.0)  # left, top, right, bottom, radius
EDGE_DIP = 7.0  # 上下边中点的内弯幅度
SCREEN_STROKE = 17.0
PLAY_CENTER = (256.0, 262.0)
PLAY_SCALE = 0.59


def _lerp(c1, c2, t):
    t = max(0.0, min(1.0, t))
    return tuple(round(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))


def _vertical_gradient(size, top, bottom):
    strip = Image.new('RGBA', (1, size))
    px = strip.load()
    for y in range(size):
        r, g, b = _lerp(top, bottom, y / max(1, size - 1))
        px[0, y] = (r, g, b, 255)
    return strip.resize((size, size), Image.NEAREST)


def _cubic(p0, p1, p2, p3, steps=24):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1 - t
        pts.append(
            (
                mt**3 * p0[0]
                + 3 * mt**2 * t * p1[0]
                + 3 * mt * t**2 * p2[0]
                + t**3 * p3[0],
                mt**3 * p0[1]
                + 3 * mt**2 * t * p1[1]
                + 3 * mt * t**2 * p2[1]
                + t**3 * p3[1],
            )
        )
    return pts


def _play_polygon(scale, center):
    """云序同款圆润播放三角（紧凑版），缩放到 [scale] 并平移到 [center]。"""
    # 原始包围盒 x 232..328 / y 189..323，中心 (280, 256)
    segs = [
        ((232, 204), (232, 195), (242, 189), (250, 194)),
        ((320, 244), (328, 249), (328, 263), (320, 268)),
        ((250, 318), (242, 323), (232, 317), (232, 308)),
    ]
    pts = []
    for p0, p1, p2, p3 in segs:
        pts.extend(_cubic(p0, p1, p2, p3, 20))
    ox, oy = 280.0, 256.0
    return [
        ((x - ox) * scale + center[0], (y - oy) * scale + center[1])
        for x, y in pts
    ]


def _stamp_line(draw, points, width, color):
    """圆头粗线：整段描线（joint=curve），两端补圆头。"""
    w = max(1, round(width))
    draw.line(points, fill=color, width=w, joint='curve')
    half = width / 2
    for x, y in (points[0], points[-1]):
        draw.ellipse([x - half, y - half, x + half, y + half], fill=color)


def _screen_path(px):
    """银幕轮廓：圆角长方形，上下两条边向内部微弯（弧形银幕）。

    返回按 px 缩放的采样点（闭合）。
    """
    s = px / GRID
    left, top, right, bottom, radius = SCREEN
    r = radius
    dip = EDGE_DIP
    pts = []

    # 上边：从左到右，中点向下微弯
    pts += _quad((left + r, top), (256.0, top + 2 * dip), (right - r, top), steps=60)
    # 右上圆角
    pts += _arc(right - r, top + r, r, -90, 0)
    # 右边
    pts += [(right, top + r), (right, bottom - r)]
    # 右下圆角
    pts += _arc(right - r, bottom - r, r, 0, 90)
    # 下边：从右到左，中点向上微弯
    pts += _quad((right - r, bottom), (256.0, bottom - 2 * dip), (left + r, bottom), steps=60)
    # 左下圆角
    pts += _arc(left + r, bottom - r, r, 90, 180)
    # 左边
    pts += [(left, bottom - r), (left, top + r)]
    # 左上圆角
    pts += _arc(left + r, top + r, r, 180, 270)
    return [(x * s, y * s) for x, y in pts]


def _quad(p0, control, p1, steps=24):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1 - t
        pts.append(
            (
                mt * mt * p0[0] + 2 * mt * t * control[0] + t * t * p1[0],
                mt * mt * p0[1] + 2 * mt * t * control[1] + t * t * p1[1],
            )
        )
    return pts


def _arc(cx, cy, r, start_deg, end_deg, steps=20):
    import math

    pts = []
    for i in range(steps + 1):
        a = math.radians(start_deg + (end_deg - start_deg) * (i / steps))
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def _play_layer(px, mono):
    """银幕里的播放三角：陶土渐变（单色层纯色）。"""
    s = px / GRID
    if mono:
        fill = Image.new('RGBA', (px, px), (255, 255, 255, 255))
    else:
        fill = _vertical_gradient(px, ACCENT_TOP, ACCENT_BOT)
    mask = Image.new('L', (px, px), 0)
    ImageDraw.Draw(mask).polygon(
        [(x * s, y * s) for x, y in _play_polygon(PLAY_SCALE, PLAY_CENTER)],
        fill=255,
    )
    out = Image.new('RGBA', (px, px), (0, 0, 0, 0))
    out.alpha_composite(
        Image.composite(fill, Image.new('RGBA', (px, px), (0, 0, 0, 0)), mask)
    )
    return out


def _mark_layer_px(px, scale=1.0, mono=False):
    """微弯银幕 + 播放芯，尺寸 px×px。mono 时整层一个纯色（主题图标用）。"""
    layer = Image.new('RGBA', (px, px), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    color = (255, 255, 255, 255) if mono else TERRA + (round(255 * 0.42),)
    _stamp_line(d, _screen_path(px) + [_screen_path(px)[0]], SCREEN_STROKE * px / GRID, color)
    layer.alpha_composite(_play_layer(px, mono))

    if scale != 1.0:
        inner = max(1, round(px * scale))
        glyph = layer.resize((inner, inner), Image.LANCZOS)
        out = Image.new('RGBA', (px, px), (0, 0, 0, 0))
        off = (px - inner) // 2
        out.alpha_composite(glyph, (off, off))
        layer = out
    return layer


def _mark_layer(size):
    """按目标尺寸出记号图层（超采样后缩回）。"""
    return _mark_layer_px(size * S).resize((size, size), Image.LANCZOS)


def _paper(size, radius_ratio=114 / 512, circle=False, border=True):
    px = size * S
    paper = _vertical_gradient(px, PAPER_TOP, PAPER_BOT)
    mask = Image.new('L', (px, px), 0)
    d = ImageDraw.Draw(mask)
    if circle:
        d.ellipse([0, 0, px, px], fill=255)
    else:
        d.rounded_rectangle([0, 0, px, px], round(radius_ratio * px), fill=255)
    paper.putalpha(mask)
    if border and not circle:
        line = Image.new('RGBA', (px, px), (0, 0, 0, 0))
        ImageDraw.Draw(line).rounded_rectangle(
            [2 * S, 2 * S, px - 2 * S, px - 2 * S],
            round(radius_ratio * px),
            outline=BORDER + (255,),
            width=2 * S,
        )
        line.putalpha(
            Image.composite(line.split()[3], Image.new('L', (px, px), 0), mask)
        )
        paper = Image.alpha_composite(paper, line)
    return paper.resize((size, size), Image.LANCZOS)


def icon_squircle(size):
    out = _paper(size)
    out.alpha_composite(_mark_layer(size))
    return out


def icon_solid(size):
    """满方块（旧版 Android 密度图 / 商店图）：启动器自己会做遮罩。"""
    px = size * S
    out = _vertical_gradient(px, PAPER_TOP, PAPER_BOT)
    out.alpha_composite(_mark_layer_px(px))
    return out.resize((size, size), Image.LANCZOS)


def icon_circle(size):
    out = _paper(size, circle=True, border=False)
    out.alpha_composite(_mark_layer(size))
    return out


def glyph_only(size, scale, mono=False):
    layer = _mark_layer_px(size * S, scale=scale, mono=mono)
    return layer.resize((size, size), Image.LANCZOS)


def save(img, path, size=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if size:
        img = img.resize((size, size), Image.LANCZOS)
    img.save(path)


def preview_sheet():
    sizes = (192, 96, 48, 32)
    pad = 24
    cell = max(sizes) + 40
    width = pad * 2 + cell * len(sizes)
    height = pad * 2 + cell * 2
    sheet = Image.new('RGBA', (width, height), (245, 241, 235, 255))
    d = ImageDraw.Draw(sheet)
    for row, bg in enumerate(((245, 241, 235, 255), (23, 20, 17, 255))):
        top = pad + row * cell
        d.rectangle([0, top - pad // 2, width, top + cell - pad // 2], fill=bg)
        for col, size in enumerate(sizes):
            img = icon_squircle(size)
            sheet.alpha_composite(
                img,
                (pad + col * cell + (cell - size) // 2, top + (cell - size) // 2),
            )
    return sheet


def main():
    out = os.path.join(ROOT, 'assets', 'icon')
    save(icon_squircle(1024), os.path.join(out, 'icon.png'))
    save(icon_solid(1024), os.path.join(out, 'icon_square.png'))
    save(preview_sheet(), os.path.join(ROOT, 'build', 'icon', 'preview.png'))

    res = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res')
    densities = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    for name, scale in densities.items():
        folder = os.path.join(res, f'mipmap-{name}')
        save(icon_solid(round(48 * scale)), os.path.join(folder, 'ic_launcher.png'))
        save(icon_circle(round(48 * scale)), os.path.join(folder, 'ic_launcher_round.png'))
        save(glyph_only(round(108 * scale), 0.72), os.path.join(folder, 'ic_launcher_foreground.png'))
        save(
            glyph_only(round(108 * scale), 0.72, mono=True),
            os.path.join(folder, 'ic_launcher_monochrome.png'),
        )

    drawable = os.path.join(res, 'drawable')
    os.makedirs(drawable, exist_ok=True)
    io.open(
        os.path.join(drawable, 'ic_launcher_background.xml'),
        'w',
        encoding='utf-8',
        newline='\n',
    ).write(
        '''<?xml version="1.0" encoding="utf-8"?>
<!-- 自适应图标底色：和「云序」同一张米白纸，自上而下的极轻渐变 -->
<shape xmlns:android="http://schemas.android.com/apk/res/android"
    android:shape="rectangle">
    <gradient
        android:startColor="#FCFBF8"
        android:endColor="#F2ECE2"
        android:angle="270" />
</shape>
'''
    )
    anydpi = os.path.join(res, 'mipmap-anydpi-v26')
    os.makedirs(anydpi, exist_ok=True)
    adaptive = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
'''
    for name in ('ic_launcher.xml', 'ic_launcher_round.xml'):
        io.open(os.path.join(anydpi, name), 'w', encoding='utf-8', newline='\n').write(adaptive)
    print('icons written')


if __name__ == '__main__':
    main()
