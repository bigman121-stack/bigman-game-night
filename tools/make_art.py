# Generates the store art for Game Night: experience icon, slideshow
# thumbnails (one per game + a hub overview) and pass/product icons.
#   py tools/make_art.py   -> writes PNGs into art/
# Everything is drawn from code with fonts that ship with Windows and
# Roblox Studio, so it can be re-run any time names or prices change.
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "art")
os.makedirs(OUT, exist_ok=True)

STUDIO_FONTS = os.path.expandvars(r"%LOCALAPPDATA%\Roblox\Versions\version-f4c79f07a7ec40d0\content\fonts")
WIN_FONTS = r"C:\Windows\Fonts"
TITLE = os.path.join(STUDIO_FONTS, "LuckiestGuy-Regular.ttf")
BODY = os.path.join(STUDIO_FONTS, "FredokaOne-Regular.ttf")
EMOJI = os.path.join(WIN_FONTS, "seguiemj.ttf")
SYMBOL = os.path.join(WIN_FONTS, "seguisym.ttf")

S = 2  # supersampling factor: draw big, shrink at the end for smooth edges

DARK = (24, 14, 40)
GOLD = (255, 200, 50)
WHITE = (255, 255, 255)


def font(path, size):
    return ImageFont.truetype(path, int(size * S))


def p(*v):
    """Scale base coordinates to the supersampled canvas."""
    return [int(x * S) for x in v]


# ------------------------------------------------------------ primitives
def gradient(w, h, top, bottom):
    base = Image.linear_gradient("L").resize((w * S, h * S))
    a = Image.new("RGB", (w * S, h * S), top)
    b = Image.new("RGB", (w * S, h * S), bottom)
    return Image.composite(b, a, base).convert("RGBA")


def glow(img, cx, cy, r, color, strength=200):
    """Soft round light. Built from a blurred disc so it fades to exactly
    zero well inside its square (no visible box edges)."""
    size = p(r * 2, r * 2)
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).ellipse(p(r * 0.45, r * 0.45, r * 1.55, r * 1.55), fill=strength)
    mask = mask.filter(ImageFilter.GaussianBlur(r * 0.28 * S))
    layer = Image.new("RGBA", size, color + (0,))
    layer.putalpha(mask)
    img.alpha_composite(layer, tuple(p(cx - r, cy - r)))


def fade_left(layer, x0, x1):
    """Fade a full-canvas layer in from transparent at x0 to opaque at x1."""
    ramp = Image.linear_gradient("L").rotate(90, expand=True)  # 0 on the left, 255 on the right
    w, h = layer.size
    mask = Image.new("L", (w, h), 0)
    a, b = int(x0 * S), int(x1 * S)
    mask.paste(ramp.resize((max(1, b - a), h)), (a, 0))
    mask.paste(255, (b, 0, w, h))
    alpha = layer.getchannel("A")
    from PIL import ImageChops
    layer.putalpha(ImageChops.multiply(alpha, mask))
    return layer


def stars(img, w, h, n, seed, max_y=None):
    rnd = random.Random(seed)
    d = ImageDraw.Draw(img)
    for _ in range(n):
        x, y = rnd.uniform(0, w), rnd.uniform(0, max_y or h)
        r = rnd.choice([1, 1, 1.5, 2, 2.5])
        a = rnd.randint(90, 230)
        d.ellipse(p(x - r, y - r, x + r, y + r), fill=(255, 255, 255, a))


def neon_floor(img, w, h, horizon, color_a, color_b):
    """Perspective grid floor like the hub plaza."""
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    vx = w / 2
    for i in range(-14, 15):
        x = vx + i * 160
        d.line(p(vx + i * 8, horizon, x * 1.0 + (x - vx) * 2.2, h + 40), fill=color_a + (150,), width=int(3 * S))
    y, step = horizon + 6, 10
    while y < h + 20:
        d.line(p(0, y, w, y), fill=color_b + (140,), width=int(3 * S))
        step *= 1.35
        y += step
    blur = layer.filter(ImageFilter.GaussianBlur(6 * S))
    img.alpha_composite(blur)
    img.alpha_composite(layer)


def shadow_text(img, xy, text, f, fill, stroke=8, anchor="la", shadow=10, stroke_fill=DARK):
    d = ImageDraw.Draw(img)
    x, y = p(*xy)
    if shadow:
        d.text((x + shadow * S, y + shadow * S), text, font=f, fill=(0, 0, 0, 150), anchor=anchor,
               stroke_width=int(stroke * S), stroke_fill=(0, 0, 0, 150))
    d.text((x, y), text, font=f, fill=fill, anchor=anchor, stroke_width=int(stroke * S), stroke_fill=stroke_fill)


def gradient_text(img, xy, text, f, top, bottom, stroke=10, anchor="la", shadow=12):
    """Bold title: dark outline + drop shadow, vertical gradient fill."""
    d = ImageDraw.Draw(img)
    x, y = p(*xy)
    if shadow:
        d.text((x + shadow * S, y + shadow * S), text, font=f, fill=(0, 0, 0, 160), anchor=anchor,
               stroke_width=int(stroke * S), stroke_fill=(0, 0, 0, 160))
    d.text((x, y), text, font=f, fill=DARK, anchor=anchor, stroke_width=int(stroke * S), stroke_fill=DARK)
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).text((x, y), text, font=f, fill=255, anchor=anchor)
    box = mask.getbbox()
    if not box:
        return
    grad = Image.linear_gradient("L").resize((box[2] - box[0], box[3] - box[1]))
    a = Image.new("RGBA", grad.size, top + (255,))
    b = Image.new("RGBA", grad.size, bottom + (255,))
    fillimg = Image.composite(b, a, grad)
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    layer.paste(fillimg, box[:2])
    img.paste(layer, (0, 0), mask)


def emoji(img, ch, cx, cy, size, rotate=0, shadow=True):
    """Draw a colour emoji centred on (cx, cy), `size` px tall (base coords)."""
    # Render at (about) the final pixel size so big emoji stay crisp.
    fs = max(64, int(size * S * 1.05))
    f = ImageFont.truetype(EMOJI, fs)
    tmp = Image.new("RGBA", (fs * 3, fs * 3), (0, 0, 0, 0))
    ImageDraw.Draw(tmp).text((fs, fs), ch, font=f, embedded_color=True)
    tmp = tmp.crop(tmp.getbbox())
    scale = size * S / tmp.height
    tmp = tmp.resize((max(1, int(tmp.width * scale)), max(1, int(tmp.height * scale))), Image.LANCZOS)
    if rotate:
        tmp = tmp.rotate(rotate, resample=Image.BICUBIC, expand=True)
    x, y = int(cx * S - tmp.width / 2), int(cy * S - tmp.height / 2)
    if shadow:
        sh = Image.new("RGBA", tmp.size, (0, 0, 0, 0))
        sh.putalpha(tmp.getchannel("A").point(lambda v: v * 0.45))
        sh = sh.filter(ImageFilter.GaussianBlur(8 * S))
        img.alpha_composite(sh, (x + 10 * S, y + 16 * S))
    img.alpha_composite(tmp, (x, y))


def rrect(img, box, r, fill, outline=None, width=0, shadow=0):
    if shadow:
        sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
        bx = [box[0] + shadow, box[1] + shadow * 1.4, box[2] + shadow, box[3] + shadow * 1.4]
        ImageDraw.Draw(sh).rounded_rectangle(p(*bx), radius=r * S, fill=(0, 0, 0, 120))
        img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(10 * S)))
    ImageDraw.Draw(img).rounded_rectangle(p(*box), radius=r * S, fill=fill, outline=outline,
                                          width=int(width * S))


def rotated_layer(img, w, h, cx, cy, angle, draw_fn):
    """Draw onto a w*h layer with draw_fn(layer), rotate, centre at (cx, cy)."""
    layer = Image.new("RGBA", p(w, h), (0, 0, 0, 0))
    draw_fn(layer)
    layer = layer.rotate(angle, resample=Image.BICUBIC, expand=True)
    img.alpha_composite(layer, (int(cx * S - layer.width / 2), int(cy * S - layer.height / 2)))


def _greedy(words, f, max_w):
    lines, cur = [], ""
    for wd in words:
        test = (cur + " " + wd).strip()
        if f.getlength(test) <= max_w * S or not cur:
            cur = test
        else:
            lines.append(cur)
            cur = wd
    if cur:
        lines.append(cur)
    return lines


def wrap(text, f, max_w):
    """Word-wrap, then even the lines out so there's no lonely last word."""
    words = text.split()
    lines = _greedy(words, f, max_w)
    n = len(lines)
    w = max_w
    while n > 1 and w > 200:
        trial = _greedy(words, f, w - 10)
        if len(trial) > n:
            break
        w -= 10
        lines = trial
    return lines


def finish(img, w, h, name):
    out = img.resize((w, h), Image.LANCZOS).convert("RGB")
    out.save(os.path.join(OUT, name), optimize=True)
    print("wrote", name)


# ------------------------------------------------------------ coin + wheel art
def coin(img, cx, cy, r):
    d = ImageDraw.Draw(img)
    d.ellipse(p(cx - r, cy - r + r * 0.12, cx + r, cy + r + r * 0.12), fill=(170, 105, 10))
    d.ellipse(p(cx - r, cy - r, cx + r, cy + r), fill=(255, 196, 40), outline=DARK, width=int(max(2, r * 0.08) * S))
    d.ellipse(p(cx - r * 0.72, cy - r * 0.72, cx + r * 0.72, cy + r * 0.72), outline=(255, 232, 140),
              width=int(max(2, r * 0.07) * S))
    star(img, cx, cy, r * 0.42, (255, 245, 190), DARK)


def star(img, cx, cy, r, fill, outline=None, points=5, inner=0.45, rot=-90):
    pts = []
    for i in range(points * 2):
        rr = r if i % 2 == 0 else r * inner
        a = math.radians(rot + i * 180 / points)
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    ImageDraw.Draw(img).polygon([tuple(p(*pt)) for pt in pts], fill=fill, outline=outline)


def wheel(img, cx, cy, r, n=8):
    cols = [(214, 64, 69), (232, 126, 44), (230, 180, 40), (64, 168, 96), (38, 160, 170), (58, 110, 205),
            (128, 82, 196), (205, 76, 150)]
    d = ImageDraw.Draw(img)
    d.ellipse(p(cx - r - r * 0.12, cy - r - r * 0.12, cx + r + r * 0.12, cy + r + r * 0.12), fill=(230, 170, 30),
              outline=DARK, width=int(r * 0.04 * S))
    seg = 360 / n
    for i in range(n):
        d.pieslice(p(cx - r, cy - r, cx + r, cy + r), -90 + i * seg - seg / 2, -90 + (i + 1) * seg - seg / 2,
                   fill=cols[i % 8], outline=(255, 240, 200), width=int(max(2, r * 0.02) * S))
    for i in range(n * 2):
        a = math.radians(i * 180 / n)
        bx, by = cx + r * 1.06 * math.cos(a), cy + r * 1.06 * math.sin(a)
        br = r * 0.035
        d.ellipse(p(bx - br, by - br, bx + br, by + br), fill=(255, 250, 220))
    cr = r * 0.22
    d.ellipse(p(cx - cr, cy - cr, cx + cr, cy + cr), fill=(255, 215, 90), outline=(150, 95, 10),
              width=int(r * 0.03 * S))
    # pointer
    d.polygon([tuple(p(cx, cy - r * 0.86)), tuple(p(cx - r * 0.13, cy - r * 1.2)),
               tuple(p(cx + r * 0.13, cy - r * 1.2))], fill=GOLD, outline=DARK)


# ------------------------------------------------------------ game illustrations
# Each draws into the right-hand area of a 1920x1080 thumbnail.
def art_deadeye(img):
    glow(img, 1400, 520, 560, (255, 150, 60), 230)
    d = ImageDraw.Draw(img)
    d.ellipse(p(1170, 230, 1630, 690), fill=(255, 190, 90))  # setting sun
    ground = Image.new("RGBA", img.size, (0, 0, 0, 0))
    g = ImageDraw.Draw(ground)
    g.polygon([tuple(p(820, 650)), tuple(p(1100, 600)), tuple(p(1320, 640)), tuple(p(1560, 590)),
               tuple(p(1920, 620)), tuple(p(1920, 1080)), tuple(p(820, 1080))], fill=(120, 60, 32))
    g.polygon([tuple(p(820, 720)), tuple(p(1300, 690)), tuple(p(1920, 700)), tuple(p(1920, 1080)),
               tuple(p(820, 1080))], fill=(150, 80, 40))
    for x, y in [(1150, 820), (1500, 900), (1780, 800), (1300, 990)]:
        g.ellipse(p(x - 60, y - 8, x + 60, y + 8), fill=(170, 95, 50))
    img.alpha_composite(fade_left(ground, 860, 1120))
    emoji(img, "🌵", 1080, 560, 260)
    emoji(img, "🌵", 1800, 600, 200)
    emoji(img, "🤠", 1420, 520, 430)
    burst(img, 1720, 300, 150, "DRAW!")


def burst(img, cx, cy, r, text):
    star(img, cx, cy, r, (255, 70, 60), DARK, points=12, inner=0.72, rot=-8)
    star(img, cx, cy, r * 0.82, (255, 215, 60), None, points=12, inner=0.72, rot=-8)
    shadow_text(img, (cx, cy + 6), text, font(TITLE, r * 0.46), WHITE, stroke=6, anchor="mm", shadow=0)


def card(layer, color, label, sub=""):
    w, h = layer.size
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle((0, 0, w - 1, h - 1), radius=int(w * 0.12), fill=WHITE, outline=DARK, width=int(8 * S))
    m = int(w * 0.08)
    d.rounded_rectangle((m, m, w - m, h - m), radius=int(w * 0.09), fill=color)
    f = ImageFont.truetype(TITLE, int(h * 0.42))
    d.text((w / 2, h / 2 + h * 0.03), label, font=f, fill=WHITE, anchor="mm", stroke_width=int(7 * S),
           stroke_fill=DARK)
    fs = ImageFont.truetype(TITLE, int(h * 0.12))
    d.text((m * 1.7, m * 1.5), label, font=fs, fill=WHITE, anchor="la", stroke_width=int(3 * S), stroke_fill=DARK)


def art_colorcrash(img):
    glow(img, 1400, 560, 520, (255, 80, 120), 220)
    specs = [((220, 50, 60), "7", -28, 1120, 640), ((40, 120, 230), "+2", -12, 1290, 560),
             ((250, 190, 30), "4", 6, 1460, 540), ((50, 170, 80), "9", 22, 1630, 600)]
    for color, lab, ang, cx, cy in specs:
        rotated_layer(img, 300, 440, cx, cy, -ang, lambda L, c=color, l=lab: card(L, c, l))
    burst(img, 1720, 260, 150, "CRASH!")


def art_dashhome(img):
    glow(img, 1400, 560, 560, (90, 200, 255), 220)
    # A 15x15 race board: four 6x6 home yards, a 3-wide cross track with a
    # coloured home lane in each arm, and a centre goal.
    RED, GRN, YEL, BLU = (226, 64, 70), (60, 170, 90), (245, 190, 40), (60, 140, 230)
    cx, cy, side = 1400, 555, 780
    c = side / 15
    x0, y0 = cx - side / 2, cy - side / 2
    rrect(img, (x0 - 18, y0 - 18, x0 + side + 18, y0 + side + 18), 36, (250, 246, 236), DARK, 8, shadow=16)
    d = ImageDraw.Draw(img)

    def cell(col, row, fill):
        d.rectangle(p(x0 + col * c + 2, y0 + row * c + 2, x0 + (col + 1) * c - 2, y0 + (row + 1) * c - 2),
                    fill=fill, outline=(90, 80, 110), width=int(2 * S))

    for i in range(15):
        for j in range(15):
            in_v = 6 <= i <= 8 and (j < 6 or j > 8)
            in_h = 6 <= j <= 8 and (i < 6 or i > 8)
            if in_v or in_h:
                fill = WHITE
                if i == 7 and 1 <= j <= 5:
                    fill = GRN
                elif i == 7 and 9 <= j <= 13:
                    fill = BLU
                elif j == 7 and 1 <= i <= 5:
                    fill = RED
                elif j == 7 and 9 <= i <= 13:
                    fill = YEL
                cell(i, j, fill)
    for (fill, ci, cj) in [(RED, 1, 6), (GRN, 8, 1), (YEL, 13, 8), (BLU, 6, 13)]:
        cell(ci, cj, fill)  # start squares
    for col, (ci, cj) in [(RED, (0, 0)), (GRN, (9, 0)), (YEL, (9, 9)), (BLU, (0, 9))]:
        bx, by = x0 + ci * c, y0 + cj * c
        rrect(img, (bx + 6, by + 6, bx + 6 * c - 6, by + 6 * c - 6), 26, col, DARK, 5)
        rrect(img, (bx + c, by + c, bx + 5 * c, by + 5 * c), 22, WHITE, None, 0)
        for tx, ty in [(2, 2), (4, 2), (2, 4), (4, 4)]:
            px, py = bx + tx * c, by + ty * c
            d.ellipse(p(px - c * 0.62, py - c * 0.62, px + c * 0.62, py + c * 0.62), fill=col, outline=DARK,
                      width=int(4 * S))
    gx, gy = x0 + 6 * c, y0 + 6 * c
    mid = (gx + 1.5 * c, gy + 1.5 * c)
    for fill, a, b in [(RED, (gx, gy), (gx, gy + 3 * c)), (GRN, (gx, gy), (gx + 3 * c, gy)),
                       (YEL, (gx + 3 * c, gy), (gx + 3 * c, gy + 3 * c)), (BLU, (gx, gy + 3 * c), (gx + 3 * c, gy + 3 * c))]:
        d.polygon([tuple(p(*a)), tuple(p(*b)), tuple(p(*mid))], fill=fill, outline=DARK)
    star(img, mid[0], mid[1], c * 0.75, GOLD, DARK)
    # a few tokens out on the track
    for col, (ci, cj) in [(RED, (3, 6)), (BLU, (8, 4)), (YEL, (11, 8)), (GRN, (6, 11))]:
        px, py = x0 + (ci + 0.5) * c, y0 + (cj + 0.5) * c
        d.ellipse(p(px - c * 0.42, py - c * 0.42, px + c * 0.42, py + c * 0.42), fill=col, outline=DARK,
                  width=int(4 * S))
    emoji(img, "🎲", 1760, 250, 200, rotate=-14)
    emoji(img, "🎲", 1060, 880, 160, rotate=18)


def piece(img, ch, cx, cy, size, white=True):
    f = font(SYMBOL, size)
    fill = (250, 246, 236) if white else (40, 34, 52)
    edge = DARK if white else (230, 220, 255)
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).text(p(cx + 14, cy + 20), ch, font=f, fill=(0, 0, 0, 150), anchor="mm")
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(8 * S)))
    ImageDraw.Draw(img).text(p(cx, cy), ch, font=f, fill=fill, anchor="mm", stroke_width=int(6 * S),
                             stroke_fill=edge)


def art_chess(img):
    glow(img, 1400, 520, 520, (170, 120, 255), 220)
    # board in perspective
    d = ImageDraw.Draw(img)
    top_y, bot_y, top_w, bot_w, cx = 600, 1040, 560, 980, 1400
    rows = 6
    for r in range(rows):
        t0 = r / rows
        t1 = (r + 1) / rows
        y0 = top_y + (bot_y - top_y) * (t0 ** 1.2)
        y1 = top_y + (bot_y - top_y) * (t1 ** 1.2)
        w0 = top_w + (bot_w - top_w) * t0
        w1 = top_w + (bot_w - top_w) * t1
        for c in range(8):
            xa0 = cx - w0 / 2 + w0 * c / 8
            xb0 = cx - w0 / 2 + w0 * (c + 1) / 8
            xa1 = cx - w1 / 2 + w1 * c / 8
            xb1 = cx - w1 / 2 + w1 * (c + 1) / 8
            col = (236, 220, 190) if (r + c) % 2 == 0 else (120, 80, 160)
            d.polygon([tuple(p(xa0, y0)), tuple(p(xb0, y0)), tuple(p(xb1, y1)), tuple(p(xa1, y1))], fill=col)
    # solid glyphs (the outline king/queen read as crowns, not pieces)
    piece(img, "♜", 1250, 500, 400, white=False)
    piece(img, "♞", 1580, 460, 440, white=True)
    piece(img, "♟", 1790, 740, 240, white=False)
    piece(img, "♟", 1060, 780, 220, white=True)


def art_manor(img):
    glow(img, 1400, 520, 540, (120, 200, 255), 160)
    d = ImageDraw.Draw(img)
    # crescent moon: a disc with an offset disc cut out of its alpha
    moon = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(moon).ellipse(p(1560, 130, 1780, 350), fill=(250, 245, 215, 255))
    ImageDraw.Draw(moon).ellipse(p(1620, 110, 1820, 310), fill=(0, 0, 0, 0))
    glow(img, 1670, 240, 220, (250, 245, 215), 90)
    img.alpha_composite(moon)
    d = ImageDraw.Draw(img)
    sil = (32, 20, 52)
    # mansion silhouette with lit windows
    d.rectangle(p(1060, 520, 1760, 1000), fill=sil)
    d.polygon([tuple(p(1040, 530)), tuple(p(1410, 330)), tuple(p(1780, 530))], fill=sil)
    d.rectangle(p(1100, 360, 1220, 600), fill=sil)
    d.polygon([tuple(p(1080, 370)), tuple(p(1160, 250)), tuple(p(1240, 370))], fill=sil)
    d.rectangle(p(1600, 380, 1720, 600), fill=sil)
    d.polygon([tuple(p(1580, 390)), tuple(p(1660, 270)), tuple(p(1740, 390))], fill=sil)
    for wx in range(1130, 1740, 110):
        for wy in (640, 790):
            lit = (wx // 110 + wy // 150) % 3 != 0
            d.rounded_rectangle(p(wx, wy, wx + 60, wy + 90), radius=8 * S,
                                fill=(255, 210, 110) if lit else (70, 55, 100))
    d.rounded_rectangle(p(1365, 840, 1455, 1000), radius=40 * S, fill=(255, 190, 90))
    emoji(img, "🔍", 1330, 560, 300, rotate=10)
    emoji(img, "🕯️", 1810, 900, 140)


def art_trivia(img):
    glow(img, 1400, 540, 540, (60, 200, 255), 230)
    answers = [("A", (230, 70, 80)), ("B", (60, 140, 235)), ("C", (250, 180, 40)), ("D", (60, 175, 95))]
    for i, (lab, col) in enumerate(answers):
        x = 1080 + (i % 2) * 400
        y = 600 + (i // 2) * 190
        rrect(img, (x, y, x + 370, y + 160), 34, col, DARK, 7, shadow=10)
        shadow_text(img, (x + 70, y + 84), lab, font(TITLE, 100), WHITE, stroke=6, anchor="mm", shadow=0)
        ImageDraw.Draw(img).rounded_rectangle(p(x + 130, y + 62, x + 330, y + 100), radius=18 * S,
                                              fill=(255, 255, 255, 170))
    rrect(img, (1100, 170, 1830, 520), 50, (255, 255, 255), DARK, 8, shadow=14)
    shadow_text(img, (1465, 350), "?", font(TITLE, 300), (120, 80, 220), stroke=10, anchor="mm", shadow=8)
    emoji(img, "⏱️", 1820, 200, 170, rotate=-12)


def art_hide(img):
    glow(img, 1400, 520, 560, (120, 255, 150), 190)
    scene = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(scene)
    d.rectangle(p(820, 770, 1920, 1080), fill=(60, 130, 60))
    for k, y in enumerate(range(800, 1080, 70)):
        d.ellipse(p(900 + k * 170, y, 1060 + k * 170, y + 26), fill=(74, 150, 72))
    for i, x in enumerate(range(860, 1920, 150)):
        h = 300 + (i % 3) * 40
        d.rounded_rectangle(p(x, 780 - h, x + 170, 800), radius=60 * S, fill=(46, 120, 60), outline=(20, 60, 30),
                            width=int(6 * S))
    img.alpha_composite(fade_left(scene, 860, 1080))
    emoji(img, "🪴", 1180, 640, 300)
    emoji(img, "🌷", 1460, 720, 200)
    emoji(img, "👀", 1215, 600, 110, shadow=False)
    emoji(img, "🌻", 1720, 640, 280)
    emoji(img, "🔦", 1700, 280, 200, rotate=-30)


def art_stack(img):
    glow(img, 1400, 560, 540, (255, 170, 60), 220)
    cols = [(230, 70, 80), (250, 170, 40), (70, 180, 100), (60, 140, 235), (160, 90, 220), (240, 110, 180),
            (40, 190, 200), (255, 210, 60)]
    y = 980
    x = 1400
    w = 420
    for i, c in enumerate(cols):
        h = 92
        off = math.sin(i * 0.9) * 40 + i * 6
        ang = (i - 3) * 1.6 if i > 2 else 0
        rotated_layer(img, w, h, x + off, y - h / 2, ang,
                      lambda L, col=c: ImageDraw.Draw(L).rounded_rectangle(
                          (0, 0, L.width - 1, L.height - 1), radius=int(18 * S), fill=col, outline=DARK,
                          width=int(6 * S)))
        y -= h - 4
        w -= 22
    ImageDraw.Draw(img).rounded_rectangle(p(1120, 975, 1680, 1010), radius=12 * S, fill=(50, 40, 70))
    burst(img, 1750, 260, 140, "WOBBLE!")


def art_realty(img):
    glow(img, 1400, 520, 540, (90, 255, 200), 200)
    d = ImageDraw.Draw(img)
    blds = [(1040, 520, 170, (90, 110, 200)), (1220, 330, 190, (230, 90, 120)), (1420, 420, 170, (250, 180, 50)),
            (1600, 260, 200, (70, 180, 130)), (1800, 480, 150, (150, 100, 220))]
    for x, top, w, col in blds:
        d.rectangle(p(x, top, x + w, 1000), fill=col, outline=DARK, width=int(6 * S))
        for wy in range(top + 40, 960, 80):
            for wx in range(x + 25, x + w - 40, 55):
                d.rectangle(p(wx, wy, wx + 30, wy + 42), fill=(255, 240, 180))
    street = Image.new("RGBA", img.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(street)
    sd.rectangle(p(820, 990, 1920, 1080), fill=(40, 30, 60))
    for x in range(860, 1920, 140):
        sd.rectangle(p(x, 1030, x + 70, 1040), fill=(255, 220, 90))
    img.alpha_composite(fade_left(street, 860, 1040))
    rotated_layer(img, 340, 120, 1480, 250, 10, lambda L: (
        ImageDraw.Draw(L).rounded_rectangle((0, 0, L.width - 1, L.height - 1), radius=int(20 * S),
                                            fill=(230, 50, 60), outline=WHITE, width=int(8 * S)),
        ImageDraw.Draw(L).text((L.width / 2, L.height / 2), "SOLD!", font=font(TITLE, 80), fill=WHITE,
                               anchor="mm")))
    for i, (cx, cy) in enumerate([(1130, 860), (1220, 900), (1720, 880)]):
        coin(img, cx, cy, 60)


def art_hub(img):
    glow(img, 960, 600, 700, (150, 90, 255), 160)
    tiles = [("🤠", "Deadeye"), ("🃏", "Color Crash"), ("🎲", "Dash Home"), ("♟️", "Giant Chess"),
             ("🔍", "Mallow Manor"), ("❓", "Trivia"), ("🌿", "Hide & Seek"), ("🧱", "Stack Attack"),
             ("🏙️", "Realty Rumble")]
    cols = [(230, 90, 60), (220, 60, 110), (60, 140, 235), (130, 90, 220), (90, 80, 160), (40, 170, 200),
            (60, 160, 90), (240, 150, 40), (60, 180, 140)]
    tw, th, gap = 270, 230, 26
    x0 = 1920 - 3 * tw - 2 * gap - 90
    y0 = 1080 / 2 - (3 * th + 2 * gap) / 2 + 40
    for i, (em, name) in enumerate(tiles):
        x = x0 + (i % 3) * (tw + gap)
        y = y0 + (i // 3) * (th + gap)
        rrect(img, (x, y, x + tw, y + th), 34, cols[i], WHITE, 6, shadow=10)
        if em == "♟️":  # the emoji pawn is too dark on purple; use a white knight
            piece(img, "♞", x + tw / 2, y + 92, 130, white=True)
        else:
            emoji(img, em, x + tw / 2, y + 92, 120, shadow=False)
        shadow_text(img, (x + tw / 2, y + 190), name, font(BODY, 34), WHITE, stroke=5, anchor="mm", shadow=0)


GAMES = [
    ("hub", "9 GAMES. ONE NIGHT.", "Jump through a portal and play with friends — bots fill empty seats so you never wait!",
     ["9 party games", "Play solo or with friends"], art_hub, (70, 30, 130), (20, 10, 45), (150, 90, 255)),
    ("deadeye", "DEADEYE SHOOTOUT", "Outdraw. Take cover. Last cowboy standing.", ["1-4 players", "Wild West duels"],
     art_deadeye, (120, 50, 60), (40, 16, 40), (255, 150, 60)),
    ("colorcrash", "COLOR CRASH", "Match colours, stack +2s and shout CRASH!", ["1-4 players", "Fast card battles"],
     art_colorcrash, (110, 30, 90), (35, 12, 45), (255, 80, 120)),
    ("dashhome", "DASH HOME", "Roll, race and bonk your mates back to base.", ["1-4 players", "Dice board race"],
     art_dashhome, (30, 60, 130), (12, 16, 45), (90, 200, 255)),
    ("chess", "GIANT CHESS", "Command life-size pieces on a giant board.", ["2 players", "Play a friend or a bot"],
     art_chess, (60, 40, 120), (18, 12, 40), (170, 120, 255)),
    ("manor", "MYSTERY AT MALLOW MANOR", "Search the mansion, question suspects and solve it first.",
     ["1-6 players", "Detective mystery"], art_manor, (52, 34, 92), (14, 10, 34), (120, 200, 255)),
    ("trivia", "TRIVIA SHOWDOWN", "Buzz in fast. Quick answers score big!", ["1-6 players", "Quiz battles"],
     art_trivia, (20, 70, 120), (10, 18, 44), (60, 200, 255)),
    ("hidegarden", "HIDE & SEEK GARDEN", "Disguise as a garden prop while the seekers hunt you down.",
     ["2-6 players", "Prop hunt"], art_hide, (24, 80, 60), (10, 26, 24), (120, 255, 150)),
    ("stackattack", "STACK ATTACK", "Stack blocks sky-high without toppling the tower.", ["1-4 players", "Physics tower"],
     art_stack, (120, 60, 30), (38, 16, 20), (255, 170, 60)),
    ("realty", "REALTY RUMBLE", "Buy the block, build towers and bankrupt your friends.",
     ["1-4 players", "Property tycoon"], art_realty, (20, 90, 90), (10, 26, 34), (90, 255, 200)),
]


def brand_pill(img, x, y):
    f = font(TITLE, 40)
    tw = f.getlength("GAME NIGHT") / S
    rrect(img, (x, y, x + tw + 120, y + 74), 37, (255, 200, 50), DARK, 5, shadow=6)
    emoji(img, "🎲", x + 42, y + 37, 48, shadow=False)
    ImageDraw.Draw(img).text(p(x + 78, y + 41), "GAME NIGHT", font=f, fill=DARK, anchor="lm")


def chip(img, x, y, text, color):
    f = font(BODY, 34)
    w = f.getlength(text) / S + 56
    rrect(img, (x, y, x + w, y + 64), 32, color + (230,), WHITE, 4)
    ImageDraw.Draw(img).text(p(x + w / 2, y + 33), text, font=f, fill=WHITE, anchor="mm")
    return w


def thumbnail(i, key, title, tagline, chips, art, top, bottom, accent):
    W, H = 1920, 1080
    col_w = 800 if key == "hub" else 960  # the hub's tile grid starts further left
    img = gradient(W, H, top, bottom)
    stars(img, W, H, 220, seed=i * 7 + 3, max_y=700)
    neon_floor(img, W, H, 760, accent, (255, 80, 200))
    art(img)
    # left text column on a soft dark wash for readability
    wash = Image.new("RGBA", img.size, (0, 0, 0, 0))
    wd = ImageDraw.Draw(wash)
    for k in range(60):
        a = int(150 * (1 - k / 60))
        wd.rectangle(p(k * 16, 0, k * 16 + 16, H), fill=bottom + (a,))
    img.alpha_composite(wash)
    brand_pill(img, 80, 70)
    size = 150
    tf = font(TITLE, size)
    lines = wrap(title, tf, col_w)
    while len(lines) > 2 or any(tf.getlength(l) / S > col_w for l in lines):
        size -= 6
        tf = font(TITLE, size)
        lines = wrap(title, tf, col_w)
    y = 230 if len(lines) == 1 else 200
    for line in lines:
        gradient_text(img, (84, y), line, tf, (255, 245, 170), (255, 170, 30), stroke=10)
        y += size * 1.02
    bf = font(BODY, 50)
    y += 30
    for line in wrap(tagline, bf, col_w - 60):
        shadow_text(img, (88, y), line, bf, WHITE, stroke=5, shadow=5)
        y += 64
    y += 34
    x = 88
    for c in chips:
        x += chip(img, x, y, c, accent if c == chips[0] else (40, 30, 70)) + 18
    finish(img, W, H, f"thumb_{i:02d}_{key}.png")


# ------------------------------------------------------------ experience icon
def experience_icon():
    W = H = 512
    img = gradient(W, H, (90, 40, 160), (25, 12, 55))
    stars(img, W, H, 70, seed=42)
    glow(img, 256, 230, 260, (255, 120, 220), 170)
    emoji(img, "🃏", 150, 190, 150, rotate=16)
    emoji(img, "🎲", 362, 196, 150, rotate=-14)
    emoji(img, "👑", 256, 120, 120)
    gradient_text(img, (256, 330), "GAME", font(TITLE, 118), (255, 250, 190), (255, 175, 30), stroke=9,
                  anchor="mm", shadow=8)
    gradient_text(img, (256, 435), "NIGHT", font(TITLE, 118), (255, 250, 190), (255, 175, 30), stroke=9,
                  anchor="mm", shadow=8)
    ImageDraw.Draw(img).rounded_rectangle(p(10, 10, 502, 502), radius=60 * S, outline=GOLD, width=int(12 * S))
    finish(img, W, H, "icon_game_night.png")


# ------------------------------------------------------------ store item icons
# Pass icons are shown as circles on Roblox, so everything important sits in
# the middle ~70%.
def item_base(color, color2):
    W = H = 512
    img = gradient(W, H, color, color2)
    glow(img, 256, 230, 300, (255, 255, 255), 120)
    rnd = random.Random(sum(color))
    for _ in range(14):
        x, y = rnd.uniform(90, 420), rnd.uniform(70, 300)
        star(img, x, y, rnd.uniform(6, 13), (255, 255, 255, 200), None, points=4, inner=0.3)
    return img


def item_label(img, text, size=78, y=392):
    gradient_text(img, (256, y), text, font(TITLE, size), (255, 255, 255), (255, 225, 140), stroke=8,
                  anchor="mm", shadow=6)


def revolver(img, cx, cy, s):
    """A simple golden six-shooter, drawn (the emoji pistol is a water gun)."""
    gold, light, deep, edge = (255, 200, 50), (255, 236, 150), (205, 140, 20), DARK
    wood, wood2 = (150, 82, 36), (190, 110, 55)
    lw = int(7 * S)

    def P(*pts):
        return [tuple(p(cx + x * s, cy + y * s)) for x, y in pts]

    def R(x0, y0, x1, y1):
        return p(cx + x0 * s, cy + y0 * s, cx + x1 * s, cy + y1 * s)

    d = ImageDraw.Draw(img)
    # drop shadow of the whole silhouette
    sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    sd.rounded_rectangle(R(-60, -52, 200, -10), radius=int(16 * s * S), fill=(0, 0, 0, 120))
    sd.polygon(P((-150, -60), (-30, -60), (-30, 20), (-70, 30), (-95, 160), (-190, 145)), fill=(0, 0, 0, 120))
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(12 * S)), (int(12 * S), int(18 * S)))
    # grip (wood) with a lighter panel and screw
    d.polygon(P((-150, -30), (-70, -10), (-92, 150), (-180, 138)), fill=wood, outline=edge, width=lw)
    d.polygon(P((-138, -8), (-86, 4), (-102, 124), (-162, 116)), fill=wood2)
    d.ellipse(R(-133, 46, -113, 66), fill=light, outline=edge, width=int(3 * S))
    # barrel + ejector rod + front sight
    d.rounded_rectangle(R(-40, -58, 200, -22), radius=int(14 * s * S), fill=gold, outline=edge, width=lw)
    d.rectangle(R(-30, -52, 190, -44), fill=light)
    d.rounded_rectangle(R(0, -24, 160, -6), radius=int(8 * s * S), fill=deep, outline=edge, width=int(5 * S))
    d.rounded_rectangle(R(178, -74, 192, -56), radius=int(3 * s * S), fill=gold, outline=edge, width=int(4 * S))
    # frame
    d.rounded_rectangle(R(-160, -72, -20, 10), radius=int(20 * s * S), fill=gold, outline=edge, width=lw)
    # trigger guard + trigger
    d.arc(R(-110, -20, -30, 60), 0, 180, fill=edge, width=int(10 * S))
    d.arc(R(-110, -20, -30, 60), 0, 180, fill=gold, width=int(4 * S))
    d.polygon(P((-78, 6), (-66, 6), (-74, 36)), fill=deep, outline=edge)
    # hammer
    d.polygon(P((-158, -64), (-200, -100), (-182, -112), (-140, -72)), fill=deep, outline=edge)
    # cylinder with flutes and highlight
    d.rounded_rectangle(R(-126, -86, -32, 4), radius=int(26 * s * S), fill=light, outline=edge, width=lw)
    for fy in (-62, -40, -18):
        d.line(R(-116, fy, -42, fy), fill=deep, width=int(6 * S))
    d.rounded_rectangle(R(-114, -80, -60, -72), radius=int(4 * s * S), fill=WHITE)
    # sparkle
    star(img, cx + 170 * s, cy - 100 * s, 26 * s, WHITE, None, points=4, inner=0.25)


ITEMS = [
    # file, base colours, draw
    ("pass_vip", ((255, 190, 40), (190, 90, 10)), lambda im: (emoji(im, "👑", 256, 215, 230), item_label(im, "VIP", 120))),
    ("pass_2x_xp", ((60, 190, 255), (30, 70, 180)), lambda im: (emoji(im, "⚡", 256, 200, 210), item_label(im, "2X XP", 100))),
    ("pass_fireworks", ((255, 80, 130), (90, 20, 90)), lambda im: (emoji(im, "🎆", 256, 210, 240), item_label(im, "BOOM!", 92))),
    ("pass_neon_aura", ((170, 90, 255), (50, 20, 120)), lambda im: (glow(im, 256, 215, 170, (255, 240, 150), 255), emoji(im, "🌟", 256, 210, 220), item_label(im, "AURA", 100))),
    ("pass_golden_gun", ((240, 170, 40), (120, 60, 10)), lambda im: (revolver(im, 256, 200, 1.15), item_label(im, "GOLDEN", 84))),
    ("pass_royal_crown", ((210, 60, 70), (90, 20, 40)), lambda im: (emoji(im, "🎩", 220, 200, 200), emoji(im, "🎲", 340, 250, 120, rotate=-15), item_label(im, "ROYAL", 96))),
    ("pass_rainbow_trail", ((80, 200, 140), (30, 90, 120)), lambda im: (emoji(im, "🌈", 256, 210, 210), item_label(im, "RAINBOW", 78))),
    ("product_starter_pack", ((255, 120, 60), (150, 30, 80)), lambda im: (emoji(im, "🎁", 256, 205, 220), item_label(im, "STARTER", 84))),
    ("product_coins_500", ((255, 200, 60), (190, 110, 10)), lambda im: (coins_pile(im, 1), item_label(im, "500", 120))),
    ("product_coins_1500", ((255, 200, 60), (190, 110, 10)), lambda im: (coins_pile(im, 2), item_label(im, "1,500", 110))),
    ("product_coins_5000", ((255, 200, 60), (190, 110, 10)), lambda im: (coins_pile(im, 3), item_label(im, "5,000", 110))),
    ("product_coins_12000", ((255, 200, 60), (190, 110, 10)), lambda im: (coins_pile(im, 4), item_label(im, "12,000", 100))),
    ("product_spin_1", ((255, 130, 60), (150, 40, 90)), lambda im: (wheel(im, 256, 215, 130), item_label(im, "1 SPIN", 92))),
    ("product_spin_5", ((255, 130, 60), (150, 40, 90)), lambda im: (wheel(im, 256, 215, 130), item_label(im, "5 SPINS", 88))),
    ("product_spin_12", ((255, 130, 60), (150, 40, 90)), lambda im: (wheel(im, 256, 215, 130), item_label(im, "12 SPINS", 84))),
    ("product_tip", ((255, 110, 150), (130, 30, 90)), lambda im: (emoji(im, "💖", 256, 210, 220), item_label(im, "THANKS!", 86))),
]


def coins_pile(img, level):
    spots = {
        1: [(256, 215, 110)],
        2: [(200, 240, 90), (300, 200, 100)],
        3: [(170, 250, 80), (256, 190, 100), (340, 250, 80)],
        4: [(160, 260, 78), (350, 260, 78), (210, 180, 88), (305, 175, 92), (256, 255, 96)],
    }[level]
    for cx, cy, r in spots:
        coin(img, cx, cy, r)


def item_icons():
    for name, (c1, c2), draw in ITEMS:
        img = item_base(c1, c2)
        draw(img)
        finish(img, 512, 512, name + ".png")


if __name__ == "__main__":
    experience_icon()
    for i, g in enumerate(GAMES, start=1):
        thumbnail(i, *g)
    item_icons()
