"""Kleine 3D-Welt: Kamera, Bodengitter und schwebende Bildschirmflächen.

Die Lage der Flächen folgt der Geometrie der App (RokidCore/ScreenGeometry.swift):
Abstand 2 m, Breite als Sichtwinkel, Gieren um den Betrachter (+ = links),
Drehung um die eigene Achse und Höhe als Neigung nach oben oder unten.
Koordinaten: x rechts, y oben, z nach vorn.
"""
import math

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

DIST = 2.0
ASPECT = 16 / 9


def rad(d):
    return d * math.pi / 180


def _inner_edge_deg(width_deg, turn_deg):
    hw = DIST * math.tan(rad(width_deg) / 2)
    t = rad(turn_deg)
    depth = max(DIST - hw * math.sin(t), 0.01)
    return math.degrees(math.atan(hw * math.cos(t) / depth))


def placements(count, width_deg, gap_deg, turn_deg):
    """Wie ScreenGeometry.placements: Liste (Gieren, Eigendrehung) in Grad."""
    if count < 2:
        return [(0.0, 0.0)] if count == 1 else []
    step = 2 * _inner_edge_deg(width_deg, turn_deg) + gap_deg
    first = step * (count - 1) / 2
    out = []
    for i in range(count):
        yaw = first - step * i
        out.append((yaw, -turn_deg if yaw > 0 else (turn_deg if yaw < 0 else 0.0)))
    return out


class Camera:
    def __init__(self, yaw=0.0, f=1000.0, cx=500.0, cy=960.0):
        self.yaw, self.f, self.cx, self.cy = rad(yaw), f, cx, cy
        self._c, self._s = math.cos(-self.yaw), math.sin(-self.yaw)

    def project(self, p):
        x, y, z = p
        x, z = x * self._c - z * self._s, x * self._s + z * self._c
        if z < 0.05:
            return None
        return (self.cx + self.f * x / z, self.cy - self.f * y / z, z)


def panel_corners(yaw, turn, width_deg, elev=0.0, dist=DIST):
    """Weltpunkte TL, TR, BR, BL einer Fläche."""
    hw = dist * math.tan(rad(width_deg) / 2)
    hh = hw / ASPECT
    p, e, rt = rad(yaw), rad(elev), rad(yaw + turn)
    c = np.array([-math.sin(p) * math.cos(e), math.sin(e), math.cos(p) * math.cos(e)]) * dist
    r = np.array([math.cos(rt), 0.0, math.sin(rt)])
    u = np.array([math.sin(p) * math.sin(e), math.cos(e), -math.cos(p) * math.sin(e)])
    return [c - r * hw + u * hh, c + r * hw + u * hh, c + r * hw - u * hh, c - r * hw - u * hh]


def _coeffs(dst, src):
    """Koeffizienten für Image.PERSPECTIVE (Ziel -> Quelle)."""
    a, b = [], []
    for (X, Y), (u, v) in zip(dst, src):
        a.append([X, Y, 1, 0, 0, 0, -u * X, -u * Y])
        a.append([0, 0, 0, X, Y, 1, -v * X, -v * Y])
        b += [u, v]
    return np.linalg.solve(np.array(a, float), np.array(b, float)).tolist()


def draw_panel(frame, cam, texture, corners, alpha=1.0, glow=(94, 234, 196)):
    """Zeichnet die Textur perspektivisch in frame. Gibt die Bildschirmecken zurück."""
    pts = [cam.project(c) for c in corners]
    if alpha <= 0.01 or any(p is None for p in pts):
        return None
    xy = [(p[0], p[1]) for p in pts]
    W, H = frame.size
    x0 = max(int(min(x for x, _ in xy)) - 60, -200)
    y0 = max(int(min(y for _, y in xy)) - 60, -200)
    x1 = min(int(max(x for x, _ in xy)) + 60, W + 200)
    y1 = min(int(max(y for _, y in xy)) + 60, H + 200)
    if x1 <= x0 or y1 <= y0:
        return xy
    local = [(x - x0, y - y0) for x, y in xy]
    size = (x1 - x0, y1 - y0)

    halo = Image.new("RGBA", size, (0, 0, 0, 0))
    ImageDraw.Draw(halo).polygon(local, fill=glow + (int(110 * alpha),))
    halo = halo.filter(ImageFilter.GaussianBlur(28))
    _paste(frame, halo, x0, y0)

    tw, th = texture.size
    src = [(0, 0), (tw, 0), (tw, th), (0, th)]
    img = texture.transform(size, Image.PERSPECTIVE, _coeffs(local, src), Image.BICUBIC)
    d = ImageDraw.Draw(img)
    d.line(local + [local[0]], fill=(255, 255, 255, 110), width=2)
    if alpha < 1:
        img.putalpha(img.getchannel("A").point(lambda v: int(v * alpha)))
    _paste(frame, img, x0, y0)
    return xy


def _paste(frame, img, x0, y0):
    """alpha_composite mit Zuschnitt, falls img über den Rand ragt."""
    W, H = frame.size
    cx0, cy0 = max(0, -x0), max(0, -y0)
    cx1, cy1 = min(img.width, W - x0), min(img.height, H - y0)
    if cx1 <= cx0 or cy1 <= cy0:
        return
    frame.alpha_composite(img.crop((cx0, cy0, cx1, cy1)), (x0 + cx0, y0 + cy0))


def draw_grid(frame, cam, color=(94, 234, 196), floor=-1.1, alpha=1.0):
    """Bodengitter, das nach hinten ausblendet."""
    layer = Image.new("RGBA", frame.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    far = 16.0

    def seg(p, q):
        a, b = cam.project(p), cam.project(q)
        if a is None or b is None:
            return
        fade = max(0.0, 1 - ((a[2] + b[2]) / 2) / far)
        d.line([a[:2], b[:2]], fill=color + (int(150 * fade * fade * alpha),), width=2)

    step = 0.8
    for x in np.arange(-12, 12.01, step):
        zs = np.arange(0.2, far, 0.6)
        for z0, z1 in zip(zs[:-1], zs[1:]):
            seg((x, floor, z0), (x, floor, z1))
    for z in np.arange(0.4, far, step):
        xs = np.arange(-16, 16.01, 0.8)
        for x0, x1 in zip(xs[:-1], xs[1:]):
            seg((x0, floor, z), (x1, floor, z))
    frame.alpha_composite(layer)
