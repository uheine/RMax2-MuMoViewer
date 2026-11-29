"""Bildinhalte der virtuellen Bildschirme, alles per Code gezeichnet.

Zwei erfundene Mac-Schreibtische (Editor, Diagramme) und ein SBS-Filmbild.
Jede Textur hat einen schmalen transparenten Rand, damit die Kanten
nach der Perspektiv-Verzerrung weich werden.
"""
import math
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

TW, TH = 1280, 720
MARGIN = 4


def _gradient(w, h, top, bottom, diag=0.0):
    y = np.linspace(0, 1, h)[:, None]
    x = np.linspace(0, 1, w)[None, :]
    k = np.clip(y * (1 - diag) + x * diag, 0, 1)[..., None]
    arr = np.array(top)[None, None, :] * (1 - k) + np.array(bottom)[None, None, :] * k
    return Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")


def _finish(img):
    """Transparenter Rand für weiche Kanten."""
    out = Image.new("RGBA", (TW + 2 * MARGIN, TH + 2 * MARGIN), (0, 0, 0, 0))
    out.paste(img, (MARGIN, MARGIN))
    return out


def _window(d, box, title_w=0.3, fill=(28, 32, 40, 245)):
    x0, y0, x1, y1 = box
    d.rounded_rectangle(box, 14, fill=fill, outline=(255, 255, 255, 40), width=2)
    d.rounded_rectangle([x0, y0, x1, y0 + 34], 14, fill=(44, 48, 58, 255))
    d.rectangle([x0, y0 + 20, x1, y0 + 34], fill=(44, 48, 58, 255))
    for i, c in enumerate([(240, 96, 88), (240, 190, 70), (90, 200, 110)]):
        d.ellipse([x0 + 14 + i * 22, y0 + 11, x0 + 28 + i * 22, y0 + 25], fill=c)
    mx = (x0 + x1) / 2
    d.rounded_rectangle([mx - (x1 - x0) * title_w / 2, y0 + 13, mx + (x1 - x0) * title_w / 2, y0 + 22],
                        4, fill=(110, 116, 130, 255))


def _topbar(d, w):
    d.rectangle([0, 0, w, 26], fill=(16, 18, 24, 200))
    x = 18
    for bw in (18, 46, 40, 54, 38):
        d.rounded_rectangle([x, 8, x + bw, 18], 4, fill=(200, 205, 215, 220))
        x += bw + 18
    for i in range(4):
        d.rounded_rectangle([w - 30 - i * 34, 8, w - 12 - i * 34, 18], 4, fill=(200, 205, 215, 200))


def desktop_editor():
    img = _gradient(TW, TH, (20, 70, 90), (40, 30, 90), diag=0.4)
    d = ImageDraw.Draw(img)
    rnd = random.Random(4)
    for _ in range(5):                                   # weiche Farbflecken
        x, y, r = rnd.randrange(TW), rnd.randrange(TH), rnd.randrange(120, 260)
        blob = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ImageDraw.Draw(blob).ellipse([x - r, y - r, x + r, y + r], fill=(94, 234, 196, 40))
        img.alpha_composite(blob.filter(ImageFilter.GaussianBlur(60)))
    d = ImageDraw.Draw(img)
    _topbar(d, TW)
    box = (60, 70, 900, 660)
    _window(d, box)
    x0, y0, x1, y1 = box
    d.rectangle([x0 + 2, y0 + 34, x0 + 190, y1 - 14], fill=(22, 25, 32, 255))
    for i in range(12):                                  # Dateiliste
        w = rnd.randrange(70, 150)
        col = (255, 184, 77) if i == 3 else (120, 128, 145)
        d.rounded_rectangle([x0 + 22, y0 + 58 + i * 34, x0 + 22 + w, y0 + 68 + i * 34], 4, fill=col)
    palette = [(94, 234, 196), (255, 184, 77), (140, 170, 255), (230, 120, 170), (190, 196, 210)]
    y = y0 + 56
    indent = 0
    while y < y1 - 40:                                   # Codezeilen
        d.text((x0 + 206, y - 4), f"{(y - y0 - 56) // 28 + 1:>2}", fill=(80, 86, 100))
        x = x0 + 250 + indent * 34
        for _ in range(rnd.randrange(1, 5)):
            w = rnd.randrange(30, 140)
            if x + w > x1 - 30:
                break
            d.rounded_rectangle([x, y, x + w, y + 12], 5, fill=rnd.choice(palette))
            x += w + 14
        indent = max(0, min(3, indent + rnd.choice([-1, 0, 0, 1])))
        y += 28
    nb = (940, 120, 1220, 420)                           # Notizzettel
    _window(d, nb, 0.4, fill=(36, 38, 46, 245))
    for i in range(7):
        w = rnd.randrange(120, 230)
        d.rounded_rectangle([nb[0] + 22, nb[1] + 60 + i * 32, nb[0] + 22 + w, nb[1] + 70 + i * 32],
                            4, fill=(170, 176, 190))
    d.ellipse([1000, 480, 1160, 640], fill=(255, 184, 77, 60))
    d.ellipse([1040, 520, 1120, 600], fill=(255, 184, 77, 200))
    return _finish(img)


def desktop_charts():
    img = _gradient(TW, TH, (70, 40, 60), (20, 40, 70), diag=0.6)
    d = ImageDraw.Draw(img)
    _topbar(d, TW)
    box = (50, 60, 1230, 670)
    _window(d, box, 0.2, fill=(26, 30, 38, 245))
    x0, y0, x1, y1 = box
    rnd = random.Random(11)
    # Balkendiagramm
    bx, by, bw, bh = x0 + 40, y0 + 70, 520, 300
    d.rounded_rectangle([bx - 16, by - 16, bx + bw + 16, by + bh + 16], 12, fill=(34, 38, 48))
    for i in range(10):
        h = rnd.randrange(60, bh - 20)
        col = (255, 184, 77) if i in (3, 7) else (94, 234, 196)
        d.rounded_rectangle([bx + i * 52, by + bh - h, bx + i * 52 + 34, by + bh], 6, fill=col)
    # Liniendiagramm
    lx, ly, lw, lh = x0 + 620, y0 + 70, 500, 300
    d.rounded_rectangle([lx - 16, ly - 16, lx + lw + 16, ly + lh + 16], 12, fill=(34, 38, 48))
    for k in range(5):
        d.line([(lx, ly + k * lh / 4), (lx + lw, ly + k * lh / 4)], fill=(60, 66, 80), width=1)
    pts = [(lx + i * lw / 24, ly + lh * (0.55 - 0.3 * math.sin(i / 3.3) - 0.012 * i)) for i in range(25)]
    d.line(pts, fill=(140, 170, 255), width=5, joint="curve")
    pts2 = [(lx + i * lw / 24, ly + lh * (0.8 - 0.2 * math.cos(i / 2.4))) for i in range(25)]
    d.line(pts2, fill=(230, 120, 170), width=4, joint="curve")
    # Tabelle
    ty = y0 + 420
    for r in range(5):
        fill = (40, 44, 56) if r % 2 else (32, 36, 46)
        d.rectangle([x0 + 24, ty + r * 34, x1 - 24, ty + r * 34 + 32], fill=fill)
        for c in range(6):
            w = rnd.randrange(50, 130)
            col = (200, 205, 215) if r else (255, 184, 77)
            d.rounded_rectangle([x0 + 44 + c * 190, ty + r * 34 + 11, x0 + 44 + c * 190 + w, ty + r * 34 + 21],
                                4, fill=col)
    return _finish(img)


def _film_scene(shift):
    """Nachtlandschaft mit schwebendem Planeten; shift verschiebt Nahes stärker."""
    w, h = TW, TH
    img = _gradient(w, h, (12, 16, 48), (60, 40, 90))
    d = ImageDraw.Draw(img)
    rnd = random.Random(2)
    for _ in range(90):
        x, y = rnd.randrange(w), rnd.randrange(int(h * 0.6))
        d.point((x, y), fill=(255, 255, 255, rnd.randrange(120, 255)))

    def layer(depth, draw):
        lay = Image.new("RGBA", (w + 200, h), (0, 0, 0, 0))
        draw(ImageDraw.Draw(lay))
        img.alpha_composite(lay.crop((100 - int(shift * depth), 0, 100 - int(shift * depth) + w, h)))

    layer(0.1, lambda dd: dd.ellipse([900, 90, 1060, 250], fill=(255, 226, 170)))
    layer(0.3, lambda dd: dd.polygon([(100, 720), (100, 470), (380, 300), (620, 460), (900, 280),
                                      (1380, 520), (1380, 720)], fill=(40, 30, 80)))
    layer(0.6, lambda dd: dd.polygon([(100, 720), (100, 560), (420, 470), (800, 590), (1150, 480),
                                      (1380, 600), (1380, 720)], fill=(26, 18, 52)))

    def planet(dd):
        dd.ellipse([520, 200, 820, 500], fill=(94, 234, 196))
        dd.ellipse([560, 230, 800, 470], fill=(120, 245, 214))
        dd.ellipse([440, 330, 900, 380], outline=(255, 184, 77), width=10)
    layer(1.0, planet)
    return img


def film_sbs():
    """Halbes SBS: links und rechts je ein gestauchtes Augenbild."""
    left = _film_scene(+30).resize((TW // 2, TH), Image.LANCZOS)
    right = _film_scene(-30).resize((TW // 2, TH), Image.LANCZOS)
    img = Image.new("RGBA", (TW, TH))
    img.paste(left, (0, 0))
    img.paste(right, (TW // 2, 0))
    ImageDraw.Draw(img).line([(TW // 2, 0), (TW // 2, TH)], fill=(10, 10, 20), width=3)
    return _finish(img)
