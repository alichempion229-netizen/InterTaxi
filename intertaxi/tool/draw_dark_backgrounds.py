"""Draws the dark theme backgrounds. Run from the app folder: python tool/draw_dark_backgrounds.py"""
import math
import random

from PIL import Image, ImageDraw, ImageFilter

W, H, S = 941, 1672, 2  # picture size, supersampling
INK, DEEP, SLATE, STEEL, MIST, PALE = (
    (6, 20, 27), (17, 33, 45), (37, 55, 69), (74, 92, 106), (155, 168, 171), (204, 208, 207))
GOLD = (252, 163, 17)


def canvas():
    column = Image.new('RGB', (1, H * S))
    for y in range(H * S):
        t = max(0, y / (H * S) - 0.35) / 0.65
        column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(INK, DEEP)))
    return column.resize((W * S, H * S)).convert('RGBA')


def layer(image, paint, blur=0):
    """Draws on a clear sheet, so that alpha blends with what is below."""
    sheet = Image.new('RGBA', image.size, (0, 0, 0, 0))
    paint(ImageDraw.Draw(sheet))
    if blur:
        sheet = sheet.filter(ImageFilter.GaussianBlur(blur * S))
    image.alpha_composite(sheet)


def pts(points):
    return [(x * S, y * S) for x, y in points]


def box(x, y, r):
    return [(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S]


def glow(image, x, y, r, color, alpha):
    layer(image, lambda d: d.ellipse(box(x, y, r), fill=color + (alpha,)), blur=r * 0.55)


def stars(image, seed, count=70, bottom=640):
    rnd = random.Random(seed)

    def paint(d):
        for _ in range(count):
            x, y = rnd.uniform(0, W), rnd.uniform(0, bottom)
            d.ellipse(box(x, y, rnd.choice([1, 1.3, 1.8])),
                      fill=PALE + (round(rnd.uniform(40, 130) * (1 - y / (bottom * 1.3))),))
    layer(image, paint)


def ridge(seed, base, height, step):
    rnd = random.Random(seed)
    points = [(x, base - rnd.uniform(0.25, 1) * height * (1 if i % 2 else 0.45))
              for i, x in enumerate(range(-step, W + step * 2, step))]
    return points + [(W + step * 2, H), (-step, H)]


def mountains(image, seed, base):
    for i, (color, lift, height, step) in enumerate(
            [(SLATE, 0, 250, 120), (DEEP, 110, 190, 95), (INK, 230, 120, 140)]):
        shape = ridge(seed + i, base + lift, height, step)
        layer(image, lambda d: d.polygon(pts(shape), fill=color + (255,)))
        layer(image, lambda d: d.line(pts(shape[:-2]), fill=STEEL + (110 - i * 30,), width=2 * S))


def bezier(a, b, c, d, n=160):
    return [tuple((1 - t) ** 3 * a[i] + 3 * (1 - t) ** 2 * t * b[i]
                  + 3 * (1 - t) * t * t * c[i] + t ** 3 * d[i] for i in (0, 1))
            for t in (k / n for k in range(n + 1))]


def pin(image, x, y, r):
    glow(image, x, y - r * 2, r * 3, GOLD, 55)

    def paint(d):
        d.polygon(pts([(x - r * 0.87, y - r * 1.5), (x + r * 0.87, y - r * 1.5), (x, y)]),
                  fill=GOLD + (255,))
        d.ellipse(box(x, y - r * 2, r), fill=GOLD + (255,))
        d.ellipse(box(x, y - r * 2, r * 0.4), fill=INK + (255,))
    layer(image, paint)


def route(image, path, alpha=210):
    """A dashed gold trip line from a start dot to a map pin."""
    def paint(d):
        for i in range(0, len(path) - 4, 8):
            d.line(pts(path[i:i + 5]), fill=GOLD + (alpha,), width=4 * S, joint='curve')
        d.ellipse(box(*path[0], 9), outline=GOLD + (alpha,), width=4 * S)
    layer(image, paint)
    pin(image, path[-1][0], path[-1][1] - 8, 17)


def contours(image, x, y, rings, seed):
    """Map-like contour lines around a point."""
    rnd = random.Random(seed)
    a, b = rnd.uniform(0, 6), rnd.uniform(0, 6)

    def paint(d):
        for k in range(1, rings + 1):
            line = []
            for step in range(181):
                t = math.radians(step * 2)
                r = k * 46 * (1 + 0.13 * math.sin(3 * t + a + k * 0.22) + 0.07 * math.sin(5 * t + b))
                line.append((x + r * math.cos(t), y + r * math.sin(t)))
            d.line(pts(line), fill=STEEL + (max(30, 130 - k * 11),), width=2 * S)
    layer(image, paint)


def skyline(image, seed, base):
    rnd = random.Random(seed)
    for color, lift, tall, lit in [(SLATE, -60, 250, 0.05), (DEEP, 40, 190, 0.09)]:
        def paint(d):
            x = -20
            while x < W:
                w, h = rnd.randint(55, 105), rnd.randint(80, tall)
                top = base + lift - h
                d.rectangle(pts([(x, top), (x + w, H)]), fill=color + (255,))
                for wx in range(x + 12, x + w - 14, 22):
                    for wy in range(int(top) + 16, int(base + lift), 30):
                        if rnd.random() < lit:
                            d.rectangle(pts([(wx, wy), (wx + 7, wy + 11)]), fill=GOLD + (170,))
                x += w + rnd.randint(4, 16)
        layer(image, paint)


def road(image, horizon):
    """A road running from the bottom edge towards the horizon."""
    left = bezier((110, H), (330, 1520), (560, 1460), (462, horizon))
    right = bezier((830, H), (700, 1520), (620, 1430), (478, horizon))
    centre = [((a[0] + b[0]) / 2, (a[1] + b[1]) / 2) for a, b in zip(left, right)]
    layer(image, lambda d: d.polygon(pts(left + right[::-1]), fill=INK + (255,)))

    def paint(d):
        for edge in (left, right):
            d.line(pts(edge), fill=MIST + (90,), width=3 * S, joint='curve')
        for i in range(0, 140, 14):
            d.line(pts(centre[i:i + 8]), fill=GOLD + (220,), width=max(2, 9 - i // 18) * S)
    layer(image, paint)


def car(image, x, y):
    """A side view of a taxi; (x, y) is the middle of the road under it."""
    def p(points):
        return pts([(x + px, y + py) for px, py in points])

    body = [(-250, -55), (-240, -105), (-150, -120), (-90, -180), (70, -182),
            (150, -122), (235, -105), (255, -75), (250, -45), (-245, -40)]
    glow(image, x + 300, y - 70, 70, GOLD, 90)
    layer(image, lambda d: d.ellipse(p([(-270, -18), (280, 22)]), fill=INK + (220,)), blur=8)

    def paint(d):
        d.polygon(p(body), fill=STEEL + (255,))
        d.line(p(body + body[:1]), fill=MIST + (255,), width=3 * S, joint='curve')
        d.polygon(p([(-125, -123), (-80, -166), (-12, -167), (-12, -122)]), fill=INK + (255,))
        d.polygon(p([(8, -122), (8, -167), (62, -167), (118, -123)]), fill=INK + (255,))
        d.rectangle(p([(-45, -205), (35, -183)]), fill=GOLD + (255,))
        d.rectangle(p([(-245, -82), (252, -72)]), fill=GOLD + (230,))
        d.ellipse(p([(228, -102), (250, -86)]), fill=PALE + (255,))
        for cx in (-150, 155):
            for r, color in ((52, INK), (38, SLATE), (15, MIST)):
                d.ellipse(p([(cx - r, -45 - r), (cx + r, -45 + r)]), fill=color + (255,))
    layer(image, paint)


def save(image, name):
    out = image.convert('RGB').resize((W, H), Image.LANCZOS)
    out.save(f'assets/{name}.png', optimize=True)


def main():
    # Home and first setup: mountains and a trip line above them.
    im = canvas()
    glow(im, 800, 150, 230, STEEL, 120)
    stars(im, 1)
    route(im, bezier((250, 250), (420, 40), (560, 330), (760, 190)))
    mountains(im, 11, 1460)
    save(im, 'background2')

    # Pages with a lot of content: quiet map lines in two corners.
    im = canvas()
    glow(im, 60, 90, 260, SLATE, 210)
    contours(im, 900, 40, 7, 2)
    contours(im, 20, 1660, 8, 3)
    route(im, bezier((120, 1590), (330, 1440), (560, 1650), (800, 1500)), alpha=150)
    save(im, 'background all2')

    # Announcements: the city at night.
    im = canvas()
    glow(im, 150, 130, 240, STEEL, 100)
    stars(im, 4)
    glow(im, 470, 1500, 420, SLATE, 170)
    skyline(im, 5, 1590)
    save(im, 'backgroundannounce2')

    # Welcome back: a crescent moon over the mountains.
    im = canvas()
    stars(im, 6, count=110, bottom=760)
    glow(im, 740, 190, 150, MIST, 80)
    layer(im, lambda d: d.ellipse(box(740, 190, 46), fill=PALE + (235,)))
    layer(im, lambda d: d.ellipse(box(761, 176, 42), fill=(30, 45, 55, 255)))
    mountains(im, 21, 1430)
    save(im, 'again2')

    # Splash: the road ahead.
    im = canvas()
    glow(im, 470, 80, 330, SLATE, 190)
    stars(im, 7, count=90)
    glow(im, 470, 1290, 250, STEEL, 120)
    mountains(im, 31, 1310)
    road(im, 1420)
    save(im, 'alice2')

    # Car details: a taxi on the road in front of the mountains.
    im = canvas()
    glow(im, 780, 120, 250, SLATE, 200)
    contours(im, 40, 60, 5, 8)
    mountains(im, 41, 1270)
    layer(im, lambda d: d.rectangle(pts([(0, 1545), (W, H)]), fill=INK + (255,)))
    layer(im, lambda d: d.line(pts([(0, 1545), (W, 1545)]), fill=STEEL + (200,), width=3 * S))
    layer(im, lambda d: [d.line(pts([(x, 1610), (x + 70, 1610)]), fill=GOLD + (170,), width=6 * S)
                         for x in range(30, W, 150)])
    car(im, 460, 1545)
    save(im, 'informationvar2')


if __name__ == '__main__':
    main()
