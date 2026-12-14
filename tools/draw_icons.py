"""Draws the HUD icons (relics, abilities, health) as 128x128 PNGs into assets/ui/icons/.

Run:  python3 tools/draw_icons.py
Each icon is a simple engraved-metal / painted glyph with a dark outline, drawn with cairo,
so it reads at 40 px. Rarity frames and glows are drawn by the HUD, not here.
"""
import math
import os
import sys

import cairocffi as cairo

S = 128
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "ui", "icons")

DARK = (0.06, 0.04, 0.03)
IVORY = (0.93, 0.87, 0.72)
BONE = (0.9, 0.85, 0.74)
BRONZE = (0.8, 0.56, 0.24)
GOLD = (0.96, 0.76, 0.3)
IRON = (0.62, 0.64, 0.68)
STEEL = (0.8, 0.83, 0.88)
WOOD = (0.55, 0.34, 0.17)
RED = (0.78, 0.1, 0.1)
BLOOD = (0.62, 0.02, 0.05)
FLAME = (1.0, 0.62, 0.15)
BLUE = (0.45, 0.72, 1.0)
WATER = (0.25, 0.5, 0.75)
GREEN = (0.45, 0.62, 0.25)
STONE = (0.55, 0.53, 0.5)
VIOLET = (0.62, 0.3, 1.0)
VIOLET_HI = (0.85, 0.7, 1.0)


def shade(c, k):
    return tuple(max(0.0, min(1.0, v * k)) for v in c)


class Icon:
    def __init__(self):
        self.surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
        self.c = cairo.Context(self.surf)
        self.c.set_line_join(cairo.LINE_JOIN_ROUND)
        self.c.set_line_cap(cairo.LINE_CAP_ROUND)

    def ink(self, path, color, outline=7.0, grad=True, hi=True):
        """Outline, then a top-lit fill, for a path drawn by `path(c)`."""
        c = self.c
        c.save()
        path(c)
        c.set_source_rgb(*DARK)
        c.set_line_width(outline)
        c.stroke_preserve()
        if grad:
            x0, y0, x1, y1 = c.fill_extents()
            g = cairo.LinearGradient(x0, y0, x1 * 0.4 + x0 * 0.6, y1)
            g.add_color_stop_rgb(0, *shade(color, 1.25))
            g.add_color_stop_rgb(0.55, *color)
            g.add_color_stop_rgb(1, *shade(color, 0.62))
            c.set_source(g)
        else:
            c.set_source_rgb(*color)
        c.fill()
        c.restore()

    def line(self, pts, color, width, outline=True):
        c = self.c
        for pass_ in ([(DARK, width + 6)] if outline else []) + [(color, width)]:
            c.move_to(*pts[0])
            for p in pts[1:]:
                c.line_to(*p)
            c.set_source_rgb(*pass_[0])
            c.set_line_width(pass_[1])
            c.stroke()

    def circle(self, x, y, r, color, outline=7.0):
        self.ink(lambda c: c.arc(x, y, r, 0, math.tau), color, outline)

    def poly(self, pts, color, outline=7.0):
        def p(c):
            c.move_to(*pts[0])
            for q in pts[1:]:
                c.line_to(*q)
            c.close_path()
        self.ink(p, color, outline)

    def rrect(self, x, y, w, h, r, color, outline=7.0):
        def p(c):
            c.new_sub_path()
            c.arc(x + w - r, y + r, r, -math.pi / 2, 0)
            c.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
            c.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
            c.arc(x + r, y + r, r, math.pi, 1.5 * math.pi)
            c.close_path()
        self.ink(p, color, outline)

    def glow(self, x, y, r, color, a=0.6):
        g = cairo.RadialGradient(x, y, 0, x, y, r)
        g.add_color_stop_rgba(0, *color, a)
        g.add_color_stop_rgba(1, *color, 0)
        self.c.set_source(g)
        self.c.arc(x, y, r, 0, math.tau)
        self.c.fill()

    def drop(self, x, y, s, color=BLOOD):
        def p(c):
            c.move_to(x, y - s)
            c.curve_to(x + s * 0.2, y - s * 0.4, x + s * 0.7, y, x + s * 0.7, y + s * 0.35)
            c.arc(x, y + s * 0.35, s * 0.7, 0, math.pi)
            c.curve_to(x - s * 0.7, y, x - s * 0.2, y - s * 0.4, x, y - s)
            c.close_path()
        self.ink(p, color, 5)

    def flame(self, x, y, s):
        def outer(c):
            c.move_to(x, y - s)
            c.curve_to(x + s * 0.55, y - s * 0.3, x + s * 0.6, y + s * 0.35, x, y + s * 0.5)
            c.curve_to(x - s * 0.6, y + s * 0.35, x - s * 0.5, y - s * 0.2, x, y - s)
            c.close_path()
        self.glow(x, y, s * 1.4, FLAME, 0.5)
        self.ink(outer, FLAME, 5)
        def inner(c):
            c.move_to(x, y - s * 0.35)
            c.curve_to(x + s * 0.3, y, x + s * 0.25, y + s * 0.35, x, y + s * 0.4)
            c.curve_to(x - s * 0.25, y + s * 0.35, x - s * 0.3, y, x, y - s * 0.35)
            c.close_path()
        self.ink(inner, (1.0, 0.93, 0.6), 0)

    def save(self, name):
        os.makedirs(OUT, exist_ok=True)
        self.surf.write_to_png(os.path.join(OUT, name + ".png"))


def bell_path(cx, top, w, h):
    def p(c):
        c.move_to(cx - w * 0.22, top)
        c.curve_to(cx - w * 0.3, top + h * 0.35, cx - w * 0.38, top + h * 0.7, cx - w * 0.55, top + h)
        c.line_to(cx + w * 0.55, top + h)
        c.curve_to(cx + w * 0.38, top + h * 0.7, cx + w * 0.3, top + h * 0.35, cx + w * 0.22, top)
        c.curve_to(cx + w * 0.1, top - h * 0.12, cx - w * 0.1, top - h * 0.12, cx - w * 0.22, top)
        c.close_path()
    return p


# --- Relics ------------------------------------------------------------------

def whetstone(i):
    i.poly([(30, 82), (58, 34), (100, 30), (98, 52), (70, 96), (34, 98)], STONE)
    i.line([(44, 80), (84, 44)], shade(STONE, 1.35), 3, False)
    i.drop(88, 86, 16)


def candle(i):
    i.rrect(46, 54, 36, 56, 6, IVORY)
    i.poly([(46, 62), (54, 70), (60, 62), (68, 74), (76, 62), (82, 66), (82, 56), (46, 56)], shade(IVORY, 1.1), 0)
    i.line([(64, 54), (64, 44)], DARK, 3, False)
    i.flame(64, 32, 16)


def spurs(i):
    i.line([(18, 92), (40, 70), (64, 64)], IRON, 8)
    cx, cy = 80, 56
    pts = []
    for k in range(16):
        a = k * math.tau / 16
        r = 30 if k % 2 == 0 else 12
        pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
    i.poly(pts, BRONZE, 6)
    i.circle(cx, cy, 6, DARK, 0)


def dice(i):
    for (x, y, rot) in [(22, 44, -0.25), (60, 50, 0.2)]:
        c = i.c
        c.save()
        c.translate(x + 23, y + 23)
        c.rotate(rot)
        c.translate(-23, -23)
        i.rrect(0, 0, 46, 46, 9, BONE)
        pips = [(23, 23)] if rot < 0 else [(12, 12), (23, 23), (34, 34)]
        if rot < 0:
            pips = [(12, 12), (34, 12), (12, 34), (34, 34), (23, 23)]
        for px, py in pips:
            c.arc(px, py, 4.5, 0, math.tau)
            c.set_source_rgb(*DARK)
            c.fill()
        c.restore()


def chain(i):
    for k, (x, y, rot) in enumerate([(36, 40, 0.8), (64, 64, -0.8), (92, 88, 0.8)]):
        c = i.c
        c.save()
        c.translate(x, y)
        c.rotate(rot)
        c.scale(1.0, 0.6)
        for col, w in [(DARK, 16), (IRON if k != 1 else shade(IRON, 1.2), 8)]:
            c.arc(0, 0, 20, 0, math.tau)
            c.set_source_rgb(*col)
            c.set_line_width(w)
            c.stroke()
        c.restore()
    i.drop(40, 100, 9)


def handbell(i):
    i.rrect(58, 14, 12, 30, 4, WOOD)
    i.ink(bell_path(64, 44, 62, 56), BRONZE)
    i.circle(64, 104, 8, BRONZE, 5)
    for k in (-1, 1):
        i.line([(64 + k * 44, 56), (64 + k * 52, 50)], IVORY, 3, False)
        i.line([(64 + k * 46, 72), (64 + k * 56, 72)], IVORY, 3, False)


def flask(i):
    i.rrect(54, 18, 20, 16, 3, WOOD)
    i.rrect(56, 32, 16, 16, 2, shade(STEEL, 0.9))
    i.circle(64, 78, 32, (0.75, 0.85, 0.85))
    def liquid(c):
        c.arc(64, 78, 28, math.radians(10), math.radians(170))
        c.close_path()
    i.ink(liquid, RED, 0)
    i.line([(48, 66), (54, 60)], (1, 1, 1), 4, False)


def cockerel(i):
    i.glow(84, 40, 34, GOLD, 0.55)
    i.circle(84, 40, 16, GOLD, 5)
    def feather(c):
        c.move_to(24, 108)
        c.curve_to(30, 70, 56, 40, 88, 24)
        c.curve_to(84, 56, 62, 86, 24, 108)
        c.close_path()
    i.ink(feather, RED)
    i.line([(22, 112), (80, 34)], DARK, 3, False)


def tally(i):
    i.rrect(18, 52, 92, 24, 6, WOOD)
    for k in range(5):
        x = 32 + k * 14
        i.line([(x, 56), (x, 72)], DARK, 4, False)
    i.line([(28, 74), (92, 54)], DARK, 4, False)


def censer(i):
    i.line([(64, 10), (64, 26)], IRON, 4)
    i.line([(40, 50), (64, 26), (88, 50)], IRON, 3)
    def pot(c):
        c.move_to(36, 54)
        c.line_to(92, 54)
        c.curve_to(92, 84, 80, 96, 64, 96)
        c.curve_to(48, 96, 36, 84, 36, 54)
        c.close_path()
    i.ink(pot, BRONZE)
    i.rrect(52, 94, 24, 10, 3, BRONZE, 5)
    for k, (x, y, r) in enumerate([(98, 44, 12), (106, 26, 10), (90, 20, 8)]):
        i.c.arc(x, y, r, 0, math.tau)
        i.c.set_source_rgba(*GREEN, 0.75)
        i.c.fill()
    for x in (48, 64, 80):
        i.circle(x, 72, 4, DARK, 0)


def banner(i):
    i.line([(34, 16), (34, 114)], WOOD, 7)
    i.circle(34, 14, 6, GOLD, 4)
    i.poly([(38, 22), (104, 22), (92, 46), (104, 70), (38, 70)], RED)
    i.poly([(56, 34), (72, 34), (72, 30), (78, 30), (78, 34), (86, 34), (86, 40), (78, 40), (78, 58), (72, 58), (72, 40), (56, 40)], GOLD, 0)


def ballista(i):
    i.line([(22, 106), (96, 32)], WOOD, 9)
    i.poly([(88, 24), (110, 18), (104, 40)], IRON)
    for k in (0, 1):
        o = k * 10
        i.poly([(24 + o, 92 - o), (14 + o, 92 - o), (24 + o, 104 - o)], RED, 4)
        i.poly([(36 + o, 104 - o), (36 + o, 114 - o), (24 + o, 104 - o)], RED, 4)


def falcon(i):
    def bird(c):
        c.move_to(64, 30)
        c.curve_to(48, 40, 28, 40, 12, 30)
        c.curve_to(24, 50, 40, 60, 56, 62)
        c.line_to(52, 92)
        c.line_to(64, 104)
        c.line_to(76, 92)
        c.line_to(72, 62)
        c.curve_to(88, 60, 104, 50, 116, 30)
        c.curve_to(100, 40, 80, 40, 64, 30)
        c.close_path()
    i.ink(bird, (0.5, 0.36, 0.22))
    i.circle(64, 26, 9, (0.5, 0.36, 0.22), 5)
    i.poly([(60, 30), (68, 30), (64, 38)], GOLD, 3)


def mail(i):
    def shield(c):
        c.move_to(24, 22)
        c.line_to(104, 22)
        c.line_to(104, 58)
        c.curve_to(104, 86, 84, 102, 64, 112)
        c.curve_to(44, 102, 24, 86, 24, 58)
        c.close_path()
    i.ink(shield, IRON)
    c = i.c
    c.save()
    shield(c)
    c.clip()
    for y in range(28, 112, 10):
        for x in range(26, 104, 10):
            c.arc(x + (5 if (y // 10) % 2 else 0), y, 4.2, 0, math.tau)
            c.set_source_rgb(*shade(IRON, 0.55))
            c.set_line_width(1.6)
            c.stroke()
    c.restore()
    i.poly([(58, 30), (70, 30), (70, 52), (92, 52), (92, 62), (70, 62), (70, 98), (58, 98), (58, 62), (36, 62), (36, 52), (58, 52)], RED, 4)


def hourglass(i):
    i.rrect(26, 14, 76, 12, 4, WOOD)
    i.rrect(26, 102, 76, 12, 4, WOOD)
    i.poly([(36, 26), (92, 26), (68, 64), (92, 102), (36, 102), (60, 64)], (0.8, 0.9, 0.95))
    i.poly([(46, 34), (82, 34), (64, 58)], GOLD, 0)
    i.poly([(64, 78), (84, 98), (44, 98)], GOLD, 0)
    i.line([(30, 26), (30, 102)], WOOD, 5)
    i.line([(98, 26), (98, 102)], WOOD, 5)


def martyr(i):
    i.glow(64, 64, 56, GOLD, 0.35)
    i.poly([(28, 60), (100, 60), (100, 104), (28, 104)], GOLD)
    i.poly([(24, 60), (64, 36), (104, 60)], GOLD)
    i.poly([(58, 12), (70, 12), (70, 22), (80, 22), (80, 32), (70, 32), (70, 44), (58, 44), (58, 32), (48, 32), (48, 22), (58, 22)], IVORY, 5)
    i.circle(64, 82, 10, RED, 4)


def crown(i):
    c = i.c
    pts = []
    for k in range(28):
        a = k * math.tau / 28
        r = 40 if k % 2 == 0 else 28
        pts.append((64 + math.cos(a) * r, 64 + math.sin(a) * r * 0.62))
    i.poly(pts, (0.35, 0.25, 0.12), 5)
    c.save()
    c.scale(1.0, 0.62)
    c.arc(64, 64 / 0.62, 24, 0, math.tau)
    c.restore()
    c.set_operator(cairo.OPERATOR_CLEAR)
    c.fill()
    c.set_operator(cairo.OPERATOR_OVER)
    for x, y in [(44, 96), (70, 104), (90, 94)]:
        i.drop(x, y, 9)


def drowned_bell(i):
    i.glow(64, 60, 56, BLUE, 0.4)
    i.ink(bell_path(64, 24, 70, 64), (0.4, 0.55, 0.6))
    i.circle(64, 92, 8, (0.4, 0.55, 0.6), 5)
    for y in (100, 112):
        i.line([(14, y), (30, y - 6), (46, y), (62, y - 6), (78, y), (94, y - 6), (112, y)], WATER, 5)


def sword(i):
    i.poly([(12, 112), (30, 82), (58, 76), (84, 80), (112, 112)], STONE)
    i.glow(64, 40, 36, BLUE, 0.45)
    i.poly([(58, 84), (58, 30), (64, 20), (70, 30), (70, 84)], STEEL, 5)
    i.rrect(42, 30, 44, 8, 3, GOLD, 5)
    i.rrect(60, 8, 8, 22, 3, WOOD, 4)
    i.circle(64, 8, 5, GOLD, 3)


def black_death(i):
    def mask(c):
        c.move_to(30, 30)
        c.curve_to(40, 14, 72, 14, 80, 36)
        c.curve_to(96, 52, 108, 76, 114, 104)
        c.curve_to(92, 90, 78, 82, 64, 80)
        c.curve_to(44, 90, 28, 72, 26, 54)
        c.close_path()
    i.ink(mask, (0.18, 0.15, 0.12))
    i.circle(48, 44, 10, (0.85, 0.75, 0.4), 5)
    i.line([(30, 30), (26, 20)], (0.18, 0.15, 0.12), 6)


def maiden(i):
    def coffin(c):
        c.move_to(64, 10)
        c.line_to(92, 26)
        c.line_to(96, 66)
        c.line_to(82, 116)
        c.line_to(46, 116)
        c.line_to(32, 66)
        c.line_to(36, 26)
        c.close_path()
    i.ink(coffin, IRON)
    i.circle(64, 36, 12, shade(IRON, 0.8), 4)
    for y in (64, 82, 100):
        for x in (52, 64, 76):
            i.poly([(x - 4, y), (x + 4, y), (x, y + 8)], STEEL, 3)
    i.drop(64, 52, 7)


def hood(i):
    def h(c):
        c.move_to(64, 10)
        c.curve_to(96, 14, 108, 60, 104, 116)
        c.line_to(24, 116)
        c.curve_to(20, 60, 32, 14, 64, 10)
        c.close_path()
    i.ink(h, (0.16, 0.12, 0.12))
    for x in (48, 80):
        i.poly([(x - 10, 54), (x + 10, 54), (x + 6, 64), (x - 6, 64)], (0.95, 0.25, 0.2), 3)


def sundial(i):
    i.circle(64, 70, 46, STONE)
    for k in range(12):
        a = math.pi + k * math.pi / 11
        i.line([(64 + math.cos(a) * 30, 70 + math.sin(a) * 30), (64 + math.cos(a) * 40, 70 + math.sin(a) * 40)], DARK, 3, False)
    i.poly([(64, 70), (64, 22), (92, 70)], BRONZE, 5)
    i.poly([(64, 72), (30, 96), (36, 100), (64, 76)], (0.15, 0.1, 0.25), 0)


def indulgence(i):
    i.rrect(30, 20, 68, 88, 6, IVORY)
    for y in range(36, 92, 10):
        i.line([(40, y), (88, y)], (0.55, 0.45, 0.35), 2, False)
    i.rrect(24, 14, 80, 14, 7, shade(IVORY, 0.9))
    i.rrect(24, 100, 80, 14, 7, shade(IVORY, 0.9))
    i.circle(84, 96, 14, RED, 5)
    i.line([(80, 108), (76, 122)], RED, 5)
    i.line([(88, 108), (92, 122)], RED, 5)


def bracer(i):
    def cuff(c):
        c.move_to(30, 40)
        c.curve_to(52, 30, 80, 30, 100, 42)
        c.line_to(94, 96)
        c.curve_to(76, 86, 54, 86, 36, 94)
        c.close_path()
    i.ink(cuff, (0.5, 0.32, 0.18))
    for y in (52, 66, 80):
        i.line([(38, y + 4), (94, y - 2)], (0.32, 0.2, 0.1), 3, False)
    for x in (48, 64, 80):
        i.circle(x, 60, 4, BRONZE, 3)
    for k, x in enumerate((96, 106)):
        i.line([(x, 104), (x + 12, 18)], WOOD, 4)
        i.poly([(x + 12, 10), (x + 17, 22), (x + 8, 21)], IRON, 3)
        i.poly([(x - 2, 104), (x + 6, 110), (x + 1, 96)], RED, 3)


def rosary(i):
    pts = []
    for k in range(14):
        a = math.pi * 0.5 + k * math.tau / 14
        pts.append((64 + math.cos(a) * 36, 50 + math.sin(a) * 30))
    i.c.set_source_rgb(*DARK)
    i.c.set_line_width(4)
    i.c.move_to(*pts[0])
    for p_ in pts[1:] + [pts[0]]:
        i.c.line_to(*p_)
    i.c.stroke()
    for k, (x, y) in enumerate(pts):
        i.circle(x, y, 6 if k % 5 else 8, (0.35, 0.2, 0.12) if k % 5 else BONE, 3)
    i.line([(64, 80), (64, 96)], DARK, 3, False)
    i.poly([(60, 94), (68, 94), (68, 102), (76, 102), (76, 110), (68, 110), (68, 124), (60, 124), (60, 110), (52, 110), (52, 102), (60, 102)], BONE, 4)


# --- Abilities and health -----------------------------------------------------

def kunai_blade(i, x, y, rot):
    c = i.c
    c.save()
    c.translate(x, y)
    c.rotate(rot)
    i.poly([(0, -52), (10, -14), (0, -6), (-10, -14)], (0.1, 0.06, 0.16), 5)
    i.line([(0, -46), (0, -12)], VIOLET, 3, False)
    i.rrect(-4, -6, 8, 30, 2, (0.2, 0.15, 0.25), 4)
    c.arc(0, 32, 8, 0, math.tau)
    c.set_source_rgb(*DARK)
    c.set_line_width(7)
    c.stroke()
    c.arc(0, 32, 8, 0, math.tau)
    c.set_source_rgb(*VIOLET)
    c.set_line_width(3)
    c.stroke()
    c.restore()


def ab_kunai(i):
    i.glow(64, 64, 58, VIOLET, 0.45)
    kunai_blade(i, 50, 70, -0.45)
    kunai_blade(i, 80, 70, 0.45)
    kunai_blade(i, 64, 66, 0.0)


def ab_tether(i):
    i.glow(64, 64, 58, VIOLET, 0.4)
    for k in range(4):
        x, y = 22 + k * 15, 104 - k * 15
        c = i.c
        c.save()
        c.translate(x, y)
        c.rotate(-0.8 + (k % 2) * 1.57)
        c.scale(1.0, 0.55)
        for col, w in [(DARK, 12), (VIOLET_HI, 5)]:
            c.arc(0, 0, 10, 0, math.tau)
            c.set_source_rgb(*col)
            c.set_line_width(w)
            c.stroke()
        c.restore()
    i.poly([(82, 46), (110, 16), (98, 52)], (0.12, 0.08, 0.18), 5)
    i.circle(84, 46, 10, VIOLET, 5)
    for a in (0.0, 2.1, 4.2):
        i.line([(84, 46), (84 + math.cos(a) * 22, 46 + math.sin(a) * 22)], VIOLET_HI, 2, False)


def ab_magnetize(i):
    i.glow(64, 64, 62, VIOLET, 0.6)
    for k in range(4):
        a = k * math.tau / 4 + 0.3
        c = i.c
        c.save()
        c.translate(64, 64)
        c.rotate(a)
        def blade(cc):
            cc.move_to(20, -6)
            cc.curve_to(40, -18, 54, -6, 56, 12)
            cc.curve_to(44, 0, 32, -2, 20, 6)
            cc.close_path()
        i.ink(blade, (0.12, 0.07, 0.2), 5, grad=False)
        c.move_to(24, -2)
        c.curve_to(40, -12, 50, -4, 53, 8)
        c.set_source_rgb(*VIOLET_HI)
        c.set_line_width(2.5)
        c.stroke()
        c.restore()
    i.circle(64, 64, 16, (0.05, 0.02, 0.09), 6)
    i.c.arc(64, 64, 16, 0, math.tau)
    i.c.set_source_rgb(*VIOLET)
    i.c.set_line_width(3)
    i.c.stroke()


def ab_magnet_shot(i):
    i.glow(76, 64, 56, VIOLET, 0.45)
    for (x, y, r, ln) in [(80, 32, 14, 46), (96, 64, 16, 60), (80, 96, 14, 46)]:
        for o, col, w in ((-0.5, VIOLET_HI, 3), (0.0, VIOLET, 5), (0.5, VIOLET, 3)):
            yy = y + o * r
            i.line([(x - r - ln * (1.0 - abs(o) * 0.6), yy), (x - r * 0.6, yy)], col, w, False)
        i.circle(x, y, r, (0.1, 0.06, 0.16), 6)
        i.c.arc(x, y, r - 4, 0, math.tau)
        i.c.set_source_rgb(*VIOLET)
        i.c.set_line_width(3)
        i.c.stroke()
        i.c.arc(x - r * 0.35, y - r * 0.35, r * 0.25, 0, math.tau)
        i.c.set_source_rgb(*VIOLET_HI)
        i.c.fill()


def heart(i):
    def h(c):
        c.move_to(64, 108)
        c.curve_to(26, 82, 14, 60, 18, 42)
        c.curve_to(22, 22, 50, 16, 64, 38)
        c.curve_to(78, 16, 106, 22, 110, 42)
        c.curve_to(114, 60, 102, 82, 64, 108)
        c.close_path()
    i.ink(h, (0.85, 0.12, 0.15))
    i.line([(34, 40), (42, 32)], (1, 0.7, 0.7), 5, False)


ICONS = {
    "relic_whetstone": whetstone, "relic_candle": candle, "relic_spurs": spurs, "relic_dice": dice,
    "relic_chain": chain, "relic_handbell": handbell, "relic_flask": flask, "relic_cockerel": cockerel,
    "relic_tally": tally, "relic_censer": censer, "relic_banner": banner, "relic_ballista": ballista,
    "relic_falcon": falcon, "relic_mail": mail, "relic_hourglass": hourglass, "relic_martyr": martyr,
    "relic_crown": crown, "relic_drowned_bell": drowned_bell, "relic_sword": sword,
    "relic_black_death": black_death, "relic_maiden": maiden, "relic_hood": hood,
    "relic_sundial": sundial, "relic_bracer": bracer, "relic_rosary": rosary, "relic_indulgence": indulgence,
    "ability_kunai": ab_kunai, "ability_tether": ab_tether, "ability_magnetize": ab_magnetize, "ability_magnet_shot": ab_magnet_shot,
    "heart": heart,
}

if __name__ == "__main__":
    only = sys.argv[1:]
    for name, fn in ICONS.items():
        if only and name not in only:
            continue
        ic = Icon()
        fn(ic)
        ic.save(name)
    print("drew", len(ICONS), "icons into", os.path.normpath(OUT))
