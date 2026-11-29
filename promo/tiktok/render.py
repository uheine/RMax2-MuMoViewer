"""Rendert das TikTok-Promo für Rokid MuMoViewer als Rohframes nach stdout.

Aufruf: python render.py [--frame SEK --png DATEI [--guides]] | ffmpeg ...
Alles wird hier per Code gezeichnet, es gibt keine externen Medien.
"""
import argparse
import math
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

import textures
from world import Camera, draw_grid, draw_panel, panel_corners, placements

VW, VH, FPS = 1080, 1920, 30
DURATION = 26.0
# Sichere Zone (TikTok-UI): oben 150, unten 350, rechts 140 frei
SAFE_L, SAFE_R, SAFE_T, SAFE_B = 60, VW - 140, 150, VH - 350
CX = (SAFE_L + SAFE_R) // 2           # 500
HORIZON = 960
AMBER = (255, 184, 77)
MINT = (94, 234, 196)
WHITE = (244, 247, 250)
GRAY = (150, 168, 180)
INK = (8, 14, 22)

FONT = "/System/Library/Fonts/SFNSRounded.ttf"
SYM = "/System/Library/Fonts/SFNS.ttf"
_fcache = {}


def font(size, weight="Bold", path=FONT):
    key = (size, weight, path)
    if key not in _fcache:
        f = ImageFont.truetype(path, size)
        try:
            f.set_variation_by_name(weight)
        except (OSError, ValueError):
            pass
        _fcache[key] = f
    return _fcache[key]


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease(x):
    x = clamp(x)
    return x * x * (3 - 2 * x)


def ease_out(x):
    return 1 - (1 - clamp(x)) ** 3


def track(t, keys):
    """Weich interpolierte Keyframes [(zeit, wert), ...]."""
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t < t1:
            return v0 + (v1 - v0) * ease((t - t0) / (t1 - t0))
    return keys[-1][1]


REPO = "uheine/rokid-mumoviewer"
MONO = "/System/Library/Fonts/SFNSMono.ttf"


def repo_pill(d, text, y, alpha, size=46):
    """Helle Pille mit dem Repo-Link in Monospace, zentriert."""
    if alpha <= 0:
        return
    fm = font(size, "Bold", MONO)
    w = fm.getlength(text)
    d.rounded_rectangle([CX - w / 2 - 30, y, CX + w / 2 + 30, y + size + 46], (size + 46) // 2,
                        fill=(255, 255, 255, int(235 * clamp(alpha))))
    d.text((CX - w / 2, y + 21), text, font=fm, fill=INK + (int(255 * clamp(alpha)),))


def window(t, t_in, t_out, fade=0.3):
    return clamp((t - t_in) / fade) * clamp((t_out - t) / fade)


def wrap(text, f, max_w):
    words, lines, cur = text.split(), [], ""
    for w in words:
        test = (cur + " " + w).strip()
        if f.getlength(test) <= max_w or not cur:
            cur = test
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def text_block(d, text, y, size, alpha, color=WHITE, weight="Bold",
               max_w=SAFE_R - SAFE_L, cx=CX, spacing=1.16, rise=0.0):
    """Zentrierter, umbrochener Text mit Schatten. Gibt die Unterkante zurück."""
    if alpha <= 0:
        return y
    f = font(size, weight)
    a = int(255 * clamp(alpha))
    y += int(rise * (1 - ease_out(alpha)) * 40)
    for line in wrap(text, f, max_w):
        w = f.getlength(line)
        d.text((cx - w / 2 + 3, y + 4), line, font=f, fill=INK + (int(a * 0.8),))
        d.text((cx - w / 2, y), line, font=f, fill=color + (a,))
        y += int(size * spacing)
    return y


# ---------- statische Bausteine ----------

def make_background():
    y = np.linspace(0, 1, VH)[:, None]
    x = np.linspace(0, 1, VW)[None, :]
    hz = HORIZON / VH
    band = np.exp(-((y - hz) / 0.06) ** 2)
    r = 6 + 6 * y + 10 * band + 0 * x
    g = 12 + 10 * y + 46 * band * (1 - 0.5 * np.abs(x - 0.46))
    b = 22 + 18 * y + 44 * band + 0 * x
    arr = np.dstack([r, g, b]).clip(0, 255).astype(np.uint8)
    img = Image.fromarray(arr, "RGB").convert("RGBA")
    d = ImageDraw.Draw(img)
    rnd = np.random.default_rng(5)
    for _ in range(140):                                  # Staub im Raum
        px, py = rnd.integers(0, VW), rnd.integers(0, HORIZON - 40)
        a = int(rnd.integers(30, 120))
        d.point((int(px), int(py)), fill=(200, 240, 235, a))
    return img


def slider(d, x0, y, w, label, value, lo, hi, alpha, unit="°"):
    """Regler im Stil des Bedienfelds der App."""
    if alpha <= 0:
        return
    a = int(255 * alpha)
    f = font(40, "Semibold")
    d.text((x0, y), label, font=f, fill=WHITE + (a,))
    val = f"{int(round(value)):+d}{unit}" if lo < 0 else f"{int(round(value))}{unit}"
    d.text((x0 + w - f.getlength(val), y), val, font=f, fill=AMBER + (a,))
    ty = y + 66
    d.rounded_rectangle([x0, ty, x0 + w, ty + 12], 6, fill=(255, 255, 255, int(50 * alpha)))
    k = (value - lo) / (hi - lo)
    d.rounded_rectangle([x0, ty, x0 + w * k, ty + 12], 6, fill=MINT + (a,))
    kx = x0 + w * k
    d.ellipse([kx - 20, ty - 14, kx + 20, ty + 26], fill=WHITE + (a,))


def slider_box(ov, rows, alpha, y=1290):
    """Halbtransparente Tafel mit bis zu zwei Reglern."""
    if alpha <= 0:
        return
    d = ImageDraw.Draw(ov)
    x0, x1 = SAFE_L + 30, SAFE_R - 30
    h = 40 + 130 * len(rows)
    d.rounded_rectangle([x0, y, x1, y + h], 32, fill=(20, 28, 38, int(215 * alpha)),
                        outline=(255, 255, 255, int(40 * alpha)), width=2)
    for i, (label, value, lo, hi) in enumerate(rows):
        slider(d, x0 + 44, y + 28 + i * 130, x1 - x0 - 88, label, value, lo, hi, alpha)


def head_diagram(d, yaw, alpha, cx=CX, cy=1440):
    """Draufsicht: Kopf dreht sich, das Bild bleibt an seinem Platz."""
    if alpha <= 0:
        return
    a = int(255 * alpha)
    sw = 230
    d.rounded_rectangle([cx - sw / 2, cy - 150, cx + sw / 2, cy - 136], 7, fill=AMBER + (a,))
    ang = math.radians(-yaw)                              # + = links
    p1 = (cx + 190 * math.sin(ang - 0.42), cy - 190 * math.cos(ang - 0.42))
    p2 = (cx + 190 * math.sin(ang + 0.42), cy - 190 * math.cos(ang + 0.42))
    d.polygon([(cx, cy), p1, p2], fill=MINT + (int(70 * alpha),))
    d.line([(cx, cy), p1], fill=MINT + (a,), width=3)
    d.line([(cx, cy), p2], fill=MINT + (a,), width=3)
    nose = [(cx + 62 * math.sin(ang), cy - 62 * math.cos(ang)),
            (cx + 40 * math.sin(ang - 0.35), cy - 40 * math.cos(ang - 0.35)),
            (cx + 40 * math.sin(ang + 0.35), cy - 40 * math.cos(ang + 0.35))]
    d.ellipse([cx - 44, cy - 44, cx + 44, cy + 44], fill=(32, 44, 56, a), outline=WHITE + (a,), width=4)
    d.polygon(nose, fill=WHITE + (a,))
    f = font(32, "Semibold")
    lab = "Von oben gesehen"
    d.text((cx - f.getlength(lab) / 2, cy + 60), lab, font=f, fill=GRAY + (a,))


def make_icon(kind, s=120):
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, s - 1, s - 1], 30, fill=(24, 36, 46, 255), outline=MINT + (255,), width=3)
    c = s / 2
    if kind == "menubar":
        d.rectangle([14, c - 30, s - 14, c - 14], fill=WHITE)
        d.rounded_rectangle([c - 4, c - 6, c + 40, c + 34], 8, fill=AMBER)
        for i in range(3):
            d.rounded_rectangle([c + 4, c + 2 + i * 10, c + 32, c + 6 + i * 10], 2, fill=INK)
    elif kind == "key":
        d.rounded_rectangle([c - 34, c - 34, c + 34, c + 30], 12, fill=(60, 72, 84), outline=WHITE, width=3)
        f = font(44, "Heavy")
        d.text((c - f.getlength("R") / 2, c - 30), "R", font=f, fill=AMBER)
    elif kind == "mouse":
        d.rounded_rectangle([c - 40, c - 32, c + 40, c + 22], 8, outline=WHITE, width=5)
        d.line([(c - 14, c + 34), (c + 14, c + 34)], fill=WHITE, width=5)
        arrow = [(c - 6, c - 18), (c - 6, c + 14), (c + 2, c + 6), (c + 8, c + 18),
                 (c + 14, c + 15), (c + 8, c + 3), (c + 18, c + 2)]
        d.polygon(arrow, fill=AMBER, outline=INK)
    return img


CARDS = [
    ("menubar", "Lebt in der Menüleiste", None),
    ("key", "⌃⌥⌘R holt das Bild wieder nach vorn", None),
    ("mouse", "Die Maus bleibt auf deinen Monitoren", None),
]


def phone_and_arrow(ov, alpha, y=1300):
    """Handy mit Spatial Video, Pfeil, SBS-Bild."""
    if alpha <= 0:
        return
    d = ImageDraw.Draw(ov)
    a = int(255 * alpha)
    px = SAFE_L + 90
    d.rounded_rectangle([px, y, px + 120, y + 210], 26, fill=(30, 40, 52, a), outline=WHITE + (a,), width=4)
    d.rounded_rectangle([px + 14, y + 18, px + 106, y + 192], 14, fill=(60, 40, 90, a))
    d.ellipse([px + 41, y + 86, px + 79, y + 124], fill=MINT + (a,))
    f = font(30, "Semibold")
    d.text((px + 60 - f.getlength("Spatial") / 2, y + 222), "Spatial", font=f, fill=GRAY + (a,))
    ax0, ax1, ay = px + 160, px + 370, y + 105
    d.line([(ax0, ay), (ax1 - 30, ay)], fill=AMBER + (a,), width=10)
    d.polygon([(ax1, ay), (ax1 - 40, ay - 26), (ax1 - 40, ay + 26)], fill=AMBER + (a,))
    sx = ax1 + 30
    d.rounded_rectangle([sx, y + 25, sx + 320, y + 185], 14, fill=(30, 40, 52, a), outline=WHITE + (a,), width=4)
    d.line([(sx + 160, y + 29), (sx + 160, y + 181)], fill=WHITE + (a,), width=3)
    fl = font(54, "Heavy")
    for i, lab in enumerate(("L", "R")):
        d.text((sx + 80 + i * 160 - fl.getlength(lab) / 2, y + 73), lab, font=fl,
               fill=(MINT if i else AMBER) + (a,))
    d.text((sx + 160 - f.getlength("SBS") / 2, y + 222), "SBS", font=f, fill=GRAY + (a,))


def logo_mark(ov, alpha, cx=CX, cy=330):
    """Eigenes Zeichen: zwei eingedrehte Flächen."""
    if alpha <= 0:
        return
    d = ImageDraw.Draw(ov)
    a = int(255 * alpha)
    d.polygon([(cx - 150, cy - 70), (cx - 14, cy - 50), (cx - 14, cy + 50), (cx - 150, cy + 70)],
              fill=MINT + (a,))
    d.polygon([(cx + 14, cy - 50), (cx + 150, cy - 70), (cx + 150, cy + 70), (cx + 14, cy + 50)],
              fill=AMBER + (a,))


class Video:
    def __init__(self):
        self.bg = make_background()
        self.tex = {"a": textures.desktop_editor(), "b": textures.desktop_charts(),
                    "sbs": textures.film_sbs()}
        self.icons = {k: make_icon(k) for k, _, _ in CARDS}

    def state(self, t):
        s = {}
        turn_ramp = clamp((t - 2.5) / 0.4) * clamp((7.1 - t) / 0.5)
        s["cam_yaw"] = 26 * turn_ramp * math.sin(2 * math.pi * (t - 2.6) / 3.0)
        s["f"] = track(t, [(0, 1080), (7.0, 1080), (8.0, 480), (11.8, 480), (12.6, 700), (15.2, 700),
                           (15.9, 1000), (20.0, 1000), (20.6, 900), (23.2, 900), (23.8, 1000)])
        s["kB"] = track(t, [(7.0, 0), (7.7, 1), (11.7, 1), (12.3, 0)])
        s["gap"] = track(t, [(7.0, 4), (8.5, 4), (9.3, 22), (9.8, 22), (10.4, 8)])
        s["turn"] = track(t, [(7.0, 0), (10.0, 0), (10.8, 35), (11.3, 35), (11.9, 12)])
        s["width"] = track(t, [(12.2, 36), (13.0, 64), (15.0, 64), (15.7, 40)])
        s["elev"] = track(t, [(13.3, 0), (13.9, 18), (14.2, 18), (14.8, -10), (15.0, -10), (15.5, 0)])
        s["dist"] = track(t, [(0, 10), (1.0, 2.0)])
        s["sbs"] = track(t, [(15.3, 0), (15.9, 1), (23.0, 1), (23.6, 0)])
        s["dim"] = track(t, [(19.8, 0), (20.3, 0.62), (22.9, 0.62), (23.4, 0.15)])
        return s

    def texture_a(self, mix):
        if mix <= 0:
            return self.tex["a"]
        if mix >= 1:
            return self.tex["sbs"]
        return Image.blend(self.tex["a"], self.tex["sbs"], mix)

    def frame(self, t):
        s = self.state(t)
        fr = self.bg.copy()
        cam = Camera(yaw=s["cam_yaw"], f=s["f"], cx=CX, cy=HORIZON)
        draw_grid(fr, cam)

        kB = s["kB"]
        pl = placements(2, s["width"], s["gap"], s["turn"])
        yawA, turnA = kB * pl[0][0], kB * pl[0][1]
        yawB, turnB = pl[1][0] - (1 - kB) * 14, pl[1][1]
        appear = ease_out(t / 0.8)
        cornersA = panel_corners(yawA, turnA, s["width"], s["elev"], s["dist"])
        if kB > 0:
            draw_panel(fr, cam, self.tex["b"], panel_corners(yawB, turnB, s["width"], s["elev"]),
                       alpha=kB, glow=AMBER)
        quadA = draw_panel(fr, cam, self.texture_a(s["sbs"]), cornersA, alpha=appear)

        if s["dim"] > 0:
            fr.alpha_composite(Image.new("RGBA", fr.size, INK + (int(255 * s["dim"]),)))

        ov = Image.new("RGBA", fr.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(ov)

        # 1 Hook
        a = window(t, 0.0, 2.5, 0.12)
        y = text_block(d, "Dein Mac-Bildschirm,", 190, 84, a, weight="Heavy")
        y = text_block(d, "frei im Raum.", y, 104, a, color=MINT, weight="Black")
        text_block(d, "Auf der Rokid Max 2.", 1330, 54, window(t, 0.6, 2.5, 0.2), color=GRAY, weight="Semibold")

        # 2 Kopf drehen
        a = window(t, 2.6, 7.0)
        y = text_block(d, "Dreh den Kopf.", 190, 84, a, weight="Heavy", rise=1)
        y = text_block(d, "Das Bild bleibt stehen.", y, 70, window(t, 3.2, 7.0), color=MINT, weight="Heavy", rise=1)
        text_block(d, "Die Brille misst jede Bewegung.", y + 14, 46, window(t, 3.8, 7.0), color=GRAY,
                   weight="Semibold")
        head_diagram(d, s["cam_yaw"], window(t, 2.8, 7.0))

        # 3 Zwei Monitore
        a = window(t, 7.1, 11.8)
        y = text_block(d, "Zwei Monitore nebeneinander.", 190, 80, a, weight="Heavy", rise=1)
        text_block(d, "Abstand und Winkel stellst du ein.", y + 10, 50, window(t, 7.6, 11.8), color=MINT,
                   weight="Semibold")
        slider_box(ov, [("Abstand", s["gap"], 0, 40), ("Drehung", s["turn"], -45, 60)], window(t, 8.0, 11.8))

        # 4 Größe und Höhe
        a = window(t, 12.0, 15.3)
        y = text_block(d, "Größe und Höhe nach Wunsch.", 190, 80, a, weight="Heavy", rise=1)
        text_block(d, "Von 20° bis 90° breit, dazu höher oder tiefer.", y + 10, 48, window(t, 12.4, 15.3),
                   color=MINT, weight="Semibold")
        slider_box(ov, [("Bildgröße", s["width"], 20, 90), ("Höhe", s["elev"], -90, 90)],
                   window(t, 12.2, 15.3), y=1330)

        # 5 3D und Spatial Video
        a = window(t, 15.5, 19.9)
        y = text_block(d, "3D-Filme im SBS-Format.", 190, 80, a, weight="Heavy", rise=1)
        if quadA and a > 0:
            fl = font(36, "Semibold")
            bl, br = quadA[3], quadA[2]
            yb = max(bl[1], br[1]) + 18
            for i, (lab, col) in enumerate((("linkes Auge", AMBER), ("rechtes Auge", MINT))):
                x = bl[0] + (br[0] - bl[0]) * (0.25 + 0.5 * i)
                d.text((x - fl.getlength(lab) / 2, yb), lab, font=fl, fill=col + (int(255 * window(t, 16.0, 19.9)),))
        a2 = window(t, 17.2, 19.9)
        text_block(d, "Spatial Videos vom iPhone wandelt die App in SBS um.", y + 14, 46, a2, color=MINT,
                   weight="Semibold", max_w=800)
        phone_and_arrow(ov, a2, y=1265)

        # 6 Karten
        for i, (icon, title, _) in enumerate(CARDS):
            t_in = 20.2 + i * 0.6
            a = window(t, t_in, 23.0, 0.3)
            if a <= 0:
                continue
            slide = (1 - ease_out((t - t_in) / 0.45)) * 140
            card = Image.new("RGBA", (SAFE_R - SAFE_L, 210), (0, 0, 0, 0))
            cd = ImageDraw.Draw(card)
            cd.rounded_rectangle([0, 0, card.width - 1, 209], 34, fill=(30, 44, 56, 252),
                                 outline=(255, 255, 255, 50), width=2)
            card.alpha_composite(self.icons[icon], (34, 45))
            ft = font(50, "Bold")
            if "⌃" in title:
                ft = font(50, "Bold", SYM)
            lines = wrap(title, ft, card.width - 220)
            ty = 105 - len(lines) * 30
            for ln in lines:
                cd.text((184, ty), ln, font=ft, fill=WHITE)
                ty += 60
            card.putalpha(card.getchannel("A").point(lambda v, a=a: int(v * a)))
            ov.alpha_composite(card, (int(SAFE_L + slide), 430 + i * 250))

        # 7 Call to Action
        a = window(t, 23.3, DURATION + 1, 0.4)
        logo_mark(ov, a, cy=300)
        text_block(d, "Rokid MuMoViewer", 420, 88, a, weight="Black")
        y = text_block(d, "Jetzt auf GitHub", 1200, 54, a, color=MINT, weight="Bold")
        repo_pill(d, REPO, y + 14, a)
        text_block(d, "Für macOS 27 und die Rokid Max 2", y + 150, 40, a, color=GRAY, weight="Semibold")
        text_block(d, "Nicht mit Rokid verbunden.", 1490, 34, a, color=GRAY, weight="Regular")

        fr.alpha_composite(ov)
        return fr.convert("RGB")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--frame", type=float, help="nur einen Zeitpunkt (Sekunden) rendern")
    ap.add_argument("--png", help="Ziel-PNG für --frame")
    ap.add_argument("--guides", action="store_true", help="Safe-Zones einzeichnen")
    args = ap.parse_args()
    v = Video()
    if args.frame is not None:
        img = v.frame(args.frame)
        if args.guides:
            g = ImageDraw.Draw(img)
            g.rectangle([0, 0, VW, SAFE_T], outline=(255, 0, 0), width=3)
            g.rectangle([0, SAFE_B, VW, VH], outline=(255, 0, 0), width=3)
            g.rectangle([SAFE_R, 0, VW, VH], outline=(255, 0, 0), width=3)
        img.save(args.png)
        return
    out = sys.stdout.buffer
    n = int(DURATION * FPS)
    for i in range(n):
        out.write(v.frame(i / FPS).tobytes())
        if i % 60 == 0:
            print(f"Frame {i}/{n}", file=sys.stderr)


if __name__ == "__main__":
    main()
