#!/usr/bin/env python3
"""Generate the 16 Zempest tube shapes (shapes.inc) and a preview image."""
import math
from PIL import Image, ImageDraw

CX, CY = 128, 104
NL = 16
FAR = 0.22                      # scale of far end of the tube
ND = 32                         # depth steps


def poly_resample(verts, closed):
    """Keep vertices, spread 16 lanes over edges in proportion to length."""
    pts = verts + ([verts[0]] if closed else [])
    edges = [(pts[i], pts[i + 1]) for i in range(len(pts) - 1)]
    lens = [math.dist(a, b) for a, b in edges]
    tot = sum(lens)
    raw = [NL * l / tot for l in lens]
    n = [max(1, round(r)) for r in raw]
    while sum(n) > NL:
        j = max(range(len(n)), key=lambda k: (n[k] - raw[k]) if n[k] > 1 else -9)
        n[j] -= 1
    while sum(n) < NL:
        j = max(range(len(n)), key=lambda k: raw[k] - n[k])
        n[j] += 1
    out = []
    for (a, b), k in zip(edges, n):
        for s in range(k):
            t = s / k
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    out.append(pts[-1])
    return out


def curve_resample(fn, closed, n=2000):
    """Sample a parametric curve fn(t), t in [0,1], at 16 equal arc lengths."""
    dense = [fn(i / n) for i in range(n + 1)]
    cum = [0]
    for i in range(1, len(dense)):
        cum.append(cum[-1] + math.dist(dense[i - 1], dense[i]))
    tot = cum[-1]
    out = []
    j = 0
    for k in range(NL + 1):
        target = tot * k / NL
        while j < len(cum) - 2 and cum[j + 1] < target:
            j += 1
        seg = cum[j + 1] - cum[j] or 1
        t = (target - cum[j]) / seg
        a, b = dense[j], dense[j + 1]
        out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    if closed:
        out[-1] = out[0]
    return out


def fit(pts, x0=14, x1=242, y0=18, y1=188):
    """Scale/translate points to fill box keeping aspect."""
    xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
    sx = (x1 - x0) / (max(xs) - min(xs) or 1)
    sy = (y1 - y0) / (max(ys) - min(ys) or 1)
    s = min(sx, sy)
    mx = (max(xs) + min(xs)) / 2; my = (max(ys) + min(ys)) / 2
    return [((p[0] - mx) * s + (x0 + x1) / 2, (p[1] - my) * s + (y0 + y1) / 2) for p in pts]


shapes = []   # (name, points[17], closed, vanishing point)

def add(name, pts, closed, v=(CX, 96)):
    shapes.append((name, pts, closed, v))

# 1 circle
add("CIRCLE", curve_resample(lambda t: (CX + 104 * math.cos(2 * math.pi * t + math.pi / 2),
                                        CY + 84 * math.sin(2 * math.pi * t + math.pi / 2)), True), True)
# 2 square
add("SQUARE", poly_resample([(40, 20), (216, 20), (216, 188), (40, 188)], True), True)
# 3 plus
w, ax, ay = 30, 104, 84
add("PLUS", poly_resample([(CX - w, CY - ay), (CX + w, CY - ay), (CX + w, CY - w), (CX + ax, CY - w),
                           (CX + ax, CY + w), (CX + w, CY + w), (CX + w, CY + ay), (CX - w, CY + ay),
                           (CX - w, CY + w), (CX - ax, CY + w), (CX - ax, CY - w), (CX - w, CY - w)], True), True)
# 4 bow tie
add("BOWTIE", poly_resample([(20, 22), (128, 74), (236, 22), (236, 186), (128, 134), (20, 186)], True), True)
# 5 stylised cross (four pointed star)
add("CROSS", poly_resample([(128, 18), (152, 80), (236, 104), (152, 128), (128, 190), (104, 128),
                            (20, 104), (104, 80)], True), True)
# 6 triangle
add("TRIANGLE", poly_resample([(128, 18), (238, 188), (18, 188)], True), True, (CX, 120))
# 7 clover
add("CLOVER", fit(curve_resample(lambda t: (
    (0.62 + 0.38 * math.cos(4 * 2 * math.pi * t)) * math.cos(2 * math.pi * t + math.pi / 4) * 100,
    (0.62 + 0.38 * math.cos(4 * 2 * math.pi * t)) * math.sin(2 * math.pi * t + math.pi / 4) * 100), True,)), True)
# 8 V
add("V", poly_resample([(14, 24), (128, 188), (242, 24)], False), False, (CX, 50))
# 9 steps
add("STEPS", poly_resample([(12, 70), (68, 70), (68, 108), (124, 108), (124, 146), (180, 146),
                            (180, 184), (244, 184)], False), False, (CX + 8, 96))
# 10 U
def ufn(t):
    # left side down, semicircle, right side up
    L1, R, L2 = 100, 100, 100
    tot = L1 + math.pi * R + L2
    s = t * tot
    if s < L1:
        return (28, 24 + s)
    s -= L1
    if s < math.pi * R:
        a = math.pi - s / R
        return (128 + R * math.cos(a), 124 + 64 / 100 * R * math.sin(a))
    s -= math.pi * R
    return (228, 124 - s)
add("U", curve_resample(ufn, False), False, (CX, 46))
# 11 flat
add("FLAT", poly_resample([(12, 180), (244, 180)], False), False, (CX, 30))
# 12 heart
def heart(t):
    a = 2 * math.pi * t
    x = 16 * math.sin(a) ** 3
    y = -(13 * math.cos(a) - 5 * math.cos(2 * a) - 2 * math.cos(3 * a) - math.cos(4 * a))
    return (x, y)
add("HEART", fit(curve_resample(heart, True)), True, (CX, 90))
# 13 star (8 points)
add("STAR", fit([((1.0 if k % 2 == 0 else 0.52) * math.cos(-math.pi / 2 + k * math.pi / 8) * 100,
                  (1.0 if k % 2 == 0 else 0.52) * math.sin(-math.pi / 2 + k * math.pi / 8) * 100)
                 for k in range(17)]), True)
# 14 W
add("W", poly_resample([(12, 30), (70, 188), (128, 90), (186, 188), (244, 30)], False), False, (CX, 40))
# 15 sawtooth / broken V
add("BROKENV", poly_resample([(12, 60), (64, 186), (104, 110), (152, 110), (192, 186), (244, 60)], False),
    False, (CX, 44))
# 16 infinity
def lem(t):
    a = 2 * math.pi * t + math.pi / 2
    d = 1 + math.sin(a) ** 2
    return (math.cos(a) / d, math.sin(a) * math.cos(a) / d * 1.6)
add("INFINITY", fit(curve_resample(lem, True), y0=40, y1=170), True, (CX, 100))


def orient(pts, closed):
    """Lane index increases left->right along the bottom (player start)."""
    mids = [((pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2) for i in range(NL)]
    if closed:
        lane = max(range(NL), key=lambda i: (mids[i][1], -abs(mids[i][0] - CX)))
        if pts[lane + 1][0] < pts[lane][0]:
            pts = pts[::-1]
    else:
        if pts[-1][0] < pts[0][0]:
            pts = pts[::-1]
    mids = [((pts[i][0] + pts[i + 1][0]) / 2, (pts[i][1] + pts[i + 1][1]) / 2) for i in range(NL)]
    start = max(range(NL), key=lambda i: (round(mids[i][1] / 6), -abs(mids[i][0] - CX)))
    return pts, start


scales = [1 / (1 + (1 / FAR - 1) * d / (ND - 1)) for d in range(ND)]

out = ["; generated by gen_shapes.py - 16 tube shapes",
       "; per shape: closed flag, vanishing x, vanishing y, start lane, 17 x/y rim points",
       "SHAPES:"]
img = Image.new("RGB", (4 * 264, 4 * 200), "black")
dr = ImageDraw.Draw(img)
def shrink(p):
    # leave room outside the rim for the player's claw
    return (128 + (p[0] - 128) * 0.95, 104 + (p[1] - 104) * 0.86)

for n, (name, pts, closed, v) in enumerate(shapes):
    pts = [shrink(p) for p in pts]
    v = tuple(round(c) for c in shrink(v))
    pts = [(round(p[0]), round(p[1])) for p in pts]
    assert len(pts) == 17, name
    pts, start = orient(pts, closed)
    for p in pts:
        assert 14 <= p[0] <= 242 and 26 <= p[1] <= 179, (name, p)
    flat = ",".join(f"{x},{y}" for x, y in pts)
    out.append(f"; {n + 1:2d} {name}")
    out.append(f"        DB {1 if closed else 0},{v[0]},{v[1]},{start}")
    out.append(f"        DB {flat}")
    ox, oy = (n % 4) * 264 + 4, (n // 4) * 200 + 4
    def proj(p, d):
        s = scales[d]
        return (ox + v[0] + (p[0] - v[0]) * s, oy + v[1] + (p[1] - v[1]) * s)
    for d in (0, ND - 1):
        dr.line([proj(p, d) for p in pts], fill=(80, 120, 255))
    for p in pts:
        dr.line([proj(p, 0), proj(p, ND - 1)], fill=(80, 120, 255))
    m0 = proj(((pts[start][0] + pts[start + 1][0]) / 2, (pts[start][1] + pts[start + 1][1]) / 2), 0)
    dr.ellipse([m0[0] - 3, m0[1] - 3, m0[0] + 3, m0[1] + 3], fill="yellow")
    dr.text((ox + 2, oy + 2), name, fill="white")

out.append("; perspective scale for depth 0..31 (x/256)")
out.append("DSCALE: DB " + ",".join(str(min(255, round(s * 256))) for s in scales))
open("shapes.inc", "w").write("\n".join(out) + "\n")
img.save("shots/shapes_preview.png")
print("ok")
