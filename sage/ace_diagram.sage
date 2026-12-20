#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# Draw the solution saved by ace_strategy.sage as an SVG: one square for
# each cell of the strategy chart (hand by dealer up card), each square the
# (x, y) rectangle of Hi-Lo true count x (across) by ace density y (aces per
# deck remaining, up), clipped to the view --xrange by --yrange,
# colored by the best play.  The colors are the strategy chart's in
# www/style.css.  A larger square shows where the whole game has a positive
# expected value.
#
# The regions are drawn from the exact solution: each boundary is a curve
# x = r(y), a root of a polynomial p(x, y), followed numerically within each
# y-cell of the solution from the point where the solution was computed.

import os
import sys
import argparse

load(os.path.join(os.path.dirname(os.path.abspath(sys.argv[0])), 'ace_exact_core.sage'))

parser = argparse.ArgumentParser(description='Draw the ace_strategy.sage solution as an SVG')
parser.add_argument('--rule', choices=['S17', 'H17'], default='S17', help='dealer stands (S17) or hits (H17) soft 17')
parser.add_argument('--solution', help='solution file (default ace_strategy_<rule>.sobj)')
parser.add_argument('--out', help='SVG file to write (default ace_strategy_<rule>.svg)')
parser.add_argument('--samples', type=int, default=640,
                    help='points per boundary curve over the y-range shown (default 640)')
parser.add_argument('--xrange', default='-5,5', help='Hi-Lo true count range shown (default -5,5)')
parser.add_argument('--yrange', default='3,5', help='ace density range shown (default 3,5)')
parser.add_argument('--source', default='https://freesoft.org/blackjack', help='source URL printed at the foot')
args = parser.parse_args(sys.argv[1:])

args.solution = args.solution or 'ace_strategy_%s.sobj' % args.rule
args.out = args.out or 'ace_strategy_%s.svg' % args.rule
sol = load(args.solution)
H17 = sol.get('h17', False)        # solutions from before the option are S17
assert H17 == (args.rule == 'H17'), '%s is a %s solution' % (args.solution, 'H17' if H17 else 'S17')
(YMIN, YMAX) = (sol['YMIN'], sol['YMAX'])
# the view: the part of the solved rectangle drawn; everything is clipped to it
(VX0, VX1) = [QQ(sage_eval(v)) for v in args.xrange.split(',')]
(VY0, VY1) = [QQ(sage_eval(v)) for v in args.yrange.split(',')]
assert XMIN <= VX0 < VX1 <= XMAX and YMIN <= VY0 < VY1 <= YMAX, 'view outside the solved rectangle'
names = sol['ROW_NAMES']
cells = sol['cells']

COLORS = {'H': '#5fae3e', 'S': '#e2302b', 'D': '#b48fc6', 'Ds': '#e879b0', 'P': '#f4e83a',
          '+': '#2f9e5b', '-': '#5b6b78'}
LEGEND = [('H', 'hit'), ('S', 'stand'), ('D', 'double, else hit'), ('Ds', 'double, else stand'), ('P', 'split')]

# Drawing only needs the curves to a fraction of a pixel, so they are
# followed in double precision with numpy.  x is scaled by 1/10, which puts
# the roots that matter in [-1, 1] and keeps the companion-matrix root
# finding well conditioned.
import numpy as np

_NP = {}

def np_poly(p):
    # coefficients of p(10 u, y) as an array C[i, j] of u^i y^j
    C = _NP.get(p)
    if C is None:
        (m, n) = (p.degree(x), p.degree(y))
        C = np.zeros((m + 1, n + 1))
        for (e, cf) in p.dict().items():
            C[e[0], e[1]] = float(cf * 10^e[0])
        _NP[p] = C
    return C

def np_roots(p, yv):
    C = np_poly(p)
    coeffs = np.polynomial.polynomial.polyval(yv, C.T)     # c_i(y), i = 0..m
    coeffs = coeffs / np.max(np.abs(coeffs))
    return 10 * np.roots(coeffs[::-1])

def np_track(p, ya, xa, yb):
    # follow the real root of p through (xa, ya) to y = yb
    (yv, xv) = (float(ya), float(xa))
    yb = float(yb)
    h = (yb - yv) / 4
    while yv != yb:
        yn = yv + h
        if (h > 0 and yn > yb) or (h < 0 and yn < yb):
            yn = yb
        rs = np_roots(p, yn)
        dist = np.abs(rs - xv)
        order = np.argsort(dist)
        d1 = dist[order[0]]
        d2 = dist[order[1]] if len(rs) > 1 else 1e30
        if d1 < d2 / 4 and abs(rs[order[0]].imag) < 1e-6:
            (yv, xv) = (yn, rs[order[0]].real)
            h *= 1.5
        else:
            h /= 2
            assert abs(h) > 1e-12, 'lost track of a curve near y = %s' % yv
    return xv

def curve_points(packed, y0, ys):
    # the x of each break of packed at each y in ys (ys sorted), followed
    # outward from y0
    brs = packed[0]
    out = [[None] * len(ys) for _ in brs]
    for (k, (p, x0)) in enumerate(brs):
        below = [i for (i, yy) in enumerate(ys) if yy < y0]
        above = [i for (i, yy) in enumerate(ys) if yy >= y0]
        for part in (list(reversed(below)), above):
            (py, px) = (float(y0), float(x0))
            for i in part:
                px = np_track(p, py, px, ys[i])
                py = float(ys[i])
                out[k][i] = px
    return out

def y_samples(c):
    # sample y values across the cell, just inside its ends (curves may meet
    # at the ends)
    (L, U) = (float(c['L']), float(c['U']))
    n = max(2, int(ceil(args.samples * (U - L) / float(VY1 - VY0))) + 1)
    eps = (U - L) * 1e-9
    return [L + eps + (U - L - 2 * eps) * i / (n - 1) for i in range(n)]

# Everything is clipped to its panel here, in the geometry, rather than with
# an SVG clipPath: ImageMagick's own SVG renderer (convert x.svg x.gif)
# ignores clipPath and would draw the whole solved rectangle.

def clip_polygon(pts, panel):
    # Sutherland-Hodgman against the panel's square (pixel coordinates)
    (x0, y0, x1, y1) = (panel.x0, panel.y0, panel.x0 + panel.w, panel.y0 + panel.h)
    edges = [(lambda p: p[0] >= x0, lambda p, q: (x0, p[1] + (q[1] - p[1]) * (x0 - p[0]) / (q[0] - p[0]))),
             (lambda p: p[0] <= x1, lambda p, q: (x1, p[1] + (q[1] - p[1]) * (x1 - p[0]) / (q[0] - p[0]))),
             (lambda p: p[1] >= y0, lambda p, q: (p[0] + (q[0] - p[0]) * (y0 - p[1]) / (q[1] - p[1]), y0)),
             (lambda p: p[1] <= y1, lambda p, q: (p[0] + (q[0] - p[0]) * (y1 - p[1]) / (q[1] - p[1]), y1))]
    for (inside, cut) in edges:
        out = []
        for (i, q) in enumerate(pts):
            p = pts[i - 1]
            if inside(q):
                if not inside(p):
                    out.append(cut(p, q))
                out.append(q)
            elif inside(p):
                out.append(cut(p, q))
        pts = out
        if not pts:
            break
    return pts

def clip_polyline(pts, panel):
    # the runs of a polyline inside the panel's square (Liang-Barsky per segment)
    (x0, y0, x1, y1) = (panel.x0, panel.y0, panel.x0 + panel.w, panel.y0 + panel.h)
    runs = []
    cur = []
    for (p, q) in zip(pts, pts[1:]):
        (dx, dy) = (q[0] - p[0], q[1] - p[1])
        (t0, t1) = (0.0, 1.0)
        ok = True
        for (pp, qq) in ((-dx, p[0] - x0), (dx, x1 - p[0]), (-dy, p[1] - y0), (dy, y1 - p[1])):
            if pp == 0:
                if qq < 0:
                    ok = False
                    break
            else:
                r = qq / pp
                if pp < 0:
                    t0 = max(t0, r)
                else:
                    t1 = min(t1, r)
        if not ok or t0 > t1:
            if len(cur) > 1:
                runs.append(cur)
            cur = []
            continue
        a = (p[0] + t0 * dx, p[1] + t0 * dy)
        b = (p[0] + t1 * dx, p[1] + t1 * dy)
        if not cur or t0 > 0:
            if len(cur) > 1:
                runs.append(cur)
            cur = [a]
        cur.append(b)
        if t1 < 1:
            runs.append(cur)
            cur = []
    if len(cur) > 1:
        runs.append(cur)
    return runs

def polygon(svg, pts, panel, fill, extra=''):
    pts = clip_polygon(pts, panel)
    if len(pts) >= 3:
        svg.append('<polygon points="%s" fill="%s"%s/>' % (' '.join('%.1f,%.1f' % pt for pt in pts), fill, extra))

class Panel:
    def __init__(self, x0, y0, w, h):
        (self.x0, self.y0, self.w, self.h) = (x0, y0, w, h)
    def X(self, xv):
        return self.x0 + (float(xv) - float(VX0)) / float(VX1 - VX0) * self.w
    def Y(self, yv):
        return self.y0 + self.h - (float(yv) - float(VY0)) / float(VY1 - VY0) * self.h

def draw_regions(panel, get_packed, svg):
    # get_packed(c): the packed PW of this panel for the y-cell c.  In a
    # partial solution, y-ranges not yet solved are left hatched.
    # Consecutive cells with the same plays in the same order are one region
    # each (the boundary curves are continuous across cells, even where
    # their polynomial changes), so they are drawn as one polygon per play.
    if sol.get('partial'):
        svg.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="url(#unsolved)"/>'
                   % (panel.x0, panel.y0, panel.w, panel.h))
    groups = []
    for c in cells:
        if c['U'] <= VY0 or c['L'] >= VY1:
            continue
        packed = get_packed(c)
        sig = tuple(packed[1])
        if groups and groups[-1][0] == sig and float(groups[-1][1][-1][0]['U']) == float(c['L']):
            groups[-1][1].append((c, packed))
        else:
            groups.append((sig, [(c, packed)]))
    edges = []
    for (sig, members) in groups:
        (L, U) = (members[0][0]['L'], members[-1][0]['U'])
        if len(sig) == 1:
            polygon(svg, [(panel.x0, panel.Y(L)), (panel.x0, panel.Y(U)), (panel.x0 + panel.w, panel.Y(U)),
                          (panel.x0 + panel.w, panel.Y(L))], panel, COLORS[sig[0]])
            continue
        ys = []
        xs = [[] for _ in sig[1:]]
        for (c, packed) in members:
            cys = y_samples(c)
            cxs = curve_points(packed, c['y0'], cys)
            ys += cys
            for k in range(len(xs)):
                xs[k] += cxs[k]
        bounds = [[float(XMIN)] * len(ys)] + xs + [[float(XMAX)] * len(ys)]
        for (k, v) in enumerate(sig):
            left = bounds[k]
            right = bounds[k + 1]
            pts = [(panel.X(left[0]), panel.Y(L))] + \
                  [(panel.X(left[i]), panel.Y(ys[i])) for i in range(len(ys))] + \
                  [(panel.X(left[-1]), panel.Y(U)), (panel.X(right[-1]), panel.Y(U))] + \
                  [(panel.X(right[i]), panel.Y(ys[i])) for i in reversed(range(len(ys)))] + \
                  [(panel.X(right[0]), panel.Y(L))]
            polygon(svg, pts, panel, COLORS[v], ' stroke="%s" stroke-width="0.25"' % COLORS[v])
        for line in xs:
            edges += clip_polyline([(panel.X(line[i]), panel.Y(ys[i])) for i in range(len(ys))], panel)
    for e in edges:
        svg.append('<polyline points="%s" fill="none" stroke="#222" stroke-width="0.5"/>'
                   % ' '.join('%.1f,%.1f' % pt for pt in e))
    guides(panel, svg)

def guides(panel, svg):
    # the axes x = 0 and y = 4, drawn as white dots: along x = 0 a dot at
    # each 0.2 of ace density, along y = 4 a dot at each integer Hi-Lo count;
    # the same on every square whatever its size.  Then the frame.
    r = max(0.6, panel.w / 160)
    pts = []
    if VX0 <= 0 <= VX1:
        pts += [(panel.X(0), panel.Y(v / 5)) for v in srange(ceil(5 * VY0), floor(5 * VY1) + 1)]
    if VY0 <= 4 <= VY1:
        pts += [(panel.X(v), panel.Y(4)) for v in srange(ceil(VX0), floor(VX1) + 1) if v != 0 or not VX0 <= 0 <= VX1]
    svg.append('<g fill="#fff">' + ''.join('<circle cx="%.1f" cy="%.1f" r="%.2g"/>' % (xv, yv, r)
                                           for (xv, yv) in pts) + '</g>')
    svg.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="none" stroke="#111" stroke-width="0.6"/>'
               % (panel.x0, panel.y0, panel.w, panel.h))

SQ = 58          # square size
GAP = 5
LEFT = 74
TOP = 56
SECTION_GAP = 22
cols = len(UPS)
# rows top to bottom: hard and soft totals as in the solution, then the
# pairs low to high (the solution lists them A,A, 10,10, ..., 2,2)
NPRE = len(HARD_HANDS) + len(SOFT_HANDS)
ORDER = list(range(NPRE)) + list(reversed(range(NPRE, len(names))))
row_y = [None] * len(names)
yy = TOP
for (r, i) in enumerate(ORDER):
    if r in (len(HARD_HANDS), NPRE):
        yy += SECTION_GAP
    row_y[i] = yy
    yy += SQ + GAP
grid_w = LEFT + cols * (SQ + GAP)
side_x = grid_w + 40
side_w = 330
width = side_x + side_w + 20
height = yy + 30

svg = []
svg.append('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" '
           'font-family="Helvetica, Arial, sans-serif">' % (width, height, width, height))
svg.append('<style>.guide{stroke:#fff;stroke-width:0.6;stroke-dasharray:2,2;opacity:0.85}'
           ' text{fill:#111}</style>')
svg.append('<defs><pattern id="unsolved" width="6" height="6" patternUnits="userSpaceOnUse" '
           'patternTransform="rotate(45)"><rect width="6" height="6" fill="#ddd"/>'
           '<line x1="0" y1="0" x2="0" y2="6" stroke="#999" stroke-width="2"/></pattern></defs>')
svg.append('<rect width="100%" height="100%" fill="#fafaf7"/>')
svg.append('<text x="%.1f" y="26" font-size="20" font-weight="bold" text-anchor="middle">Blackjack strategy by Hi-Lo true count and ace density</text>' % (width / 2))

for (j, up) in enumerate(UPS):
    svg.append('<text x="%.1f" y="%d" font-size="14" font-weight="bold" text-anchor="middle">%s</text>'
               % (LEFT + j * (SQ + GAP) + SQ / 2, TOP - 6, up_name(up)))
for i in ORDER:
    name = names[i]
    svg.append('<text x="%d" y="%.1f" font-size="13" text-anchor="end">%s</text>' % (LEFT - 8, row_y[i] + SQ / 2 + 4, name))
    for (j, up) in enumerate(UPS):
        panel = Panel(LEFT + j * (SQ + GAP), row_y[i], SQ, SQ)
        draw_regions(panel, lambda c, i=i, j=j: c['cells'][i][j], svg)
    print('row %s done' % name, file=sys.stderr, flush=True)

# side: legend, axes key, and the overall EV
sy = TOP
svg.append('<text x="%d" y="%d" font-size="15" font-weight="bold">Plays</text>' % (side_x, sy))
sy += 12
for (code, desc) in LEGEND:
    svg.append('<rect x="%d" y="%d" width="22" height="16" fill="%s" stroke="#111" stroke-width="0.5"/>'
               % (side_x, sy, COLORS[code]))
    svg.append('<text x="%d" y="%d" font-size="13" font-weight="bold">%s</text>' % (side_x + 30, sy + 12, code))
    svg.append('<text x="%d" y="%d" font-size="13">%s</text>' % (side_x + 58, sy + 12, desc))
    sy += 22
sy += 18
def axes(panel):
    # tick labels and axis titles under and left of a side panel
    svg.append('<text x="%.1f" y="%.1f" font-size="12" text-anchor="middle">Hi-Lo true count</text>'
               % (panel.x0 + panel.w / 2, panel.y0 + panel.h + 30))
    for xv in sorted(set([VX0, 0, VX1])):
        if VX0 <= xv <= VX1:
            svg.append('<text x="%.1f" y="%.1f" font-size="11" text-anchor="middle">%s</text>'
                       % (panel.X(xv), panel.y0 + panel.h + 14, '0' if xv == 0 else '%+g' % float(xv)))
    for yv in srange(ceil(VY0), floor(VY1) + 1):
        svg.append('<text x="%.1f" y="%.1f" font-size="11" text-anchor="end">%s</text>' % (panel.x0 - 5, panel.Y(yv) + 4, yv))
    svg.append('<text font-size="12" text-anchor="middle" transform="translate(%.1f %.1f) rotate(-90)">ace density (aces per deck remaining)</text>'
               % (panel.x0 - 26, panel.y0 + panel.h / 2))

big = Panel(side_x + 40, sy + 22, 260, 260)
svg.append('<text x="%d" y="%d" font-size="15" font-weight="bold">Overall EV of the game</text>' % (side_x, sy))
draw_regions(big, lambda c: c['ev_sign'], svg)
axes(big)
sy = big.y0 + big.h + 50
if sol.get('partial'):
    svg.append('<rect x="%d" y="%d" width="22" height="16" fill="url(#unsolved)" stroke="#111" stroke-width="0.5"/>'
               % (side_x, sy))
    svg.append('<text x="%d" y="%d" font-size="13">not yet solved</text>' % (side_x + 30, sy + 12))
    sy += 22
for (code, desc) in [('+', 'player ahead'), ('-', 'house ahead')]:
    svg.append('<rect x="%d" y="%d" width="22" height="16" fill="%s" stroke="#111" stroke-width="0.5"/>'
               % (side_x, sy, COLORS[code]))
    svg.append('<text x="%d" y="%d" font-size="13">%s</text>' % (side_x + 30, sy + 12, desc))
    sy += 22

# insurance: take it when x > 2y - 16/3, a straight line (the insurance bet
# is decided by one card, so its EV is linear in the card odds)
sy += 26
ins = Panel(side_x + 40, sy + 22, 260, 260)
svg.append('<text x="%d" y="%d" font-size="15" font-weight="bold">Insurance (dealer shows an ace)</text>' % (side_x, sy))
yl = [float(YMIN), float(YMAX)]
xl = [2 * v - 16.0 / 3 for v in yl]
svg.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="%s"/>' % (ins.x0, ins.y0, ins.w, ins.h, COLORS['-']))
pts = [(ins.X(xl[0]), ins.Y(yl[0])), (ins.X(xl[1]), ins.Y(yl[1])), (ins.X(XMAX), ins.Y(yl[1])), (ins.X(XMAX), ins.Y(yl[0]))]
polygon(svg, pts, ins, COLORS['+'])
for run in clip_polyline([pts[0], pts[1]], ins):
    svg.append('<polyline points="%s" fill="none" stroke="#222" stroke-width="0.5"/>' % ' '.join('%.1f,%.1f' % pt for pt in run))
guides(ins, svg)
axes(ins)
sy = ins.y0 + ins.h + 50
for (code, desc) in [('+', 'insure'), ('-', "don't insure")]:
    svg.append('<rect x="%d" y="%d" width="22" height="16" fill="%s" stroke="#111" stroke-width="0.5"/>'
               % (side_x, sy, COLORS[code]))
    svg.append('<text x="%d" y="%d" font-size="13">%s</text>' % (side_x + 30, sy + 12, desc.replace('>', '&gt;')))
    sy += 22
sy += 14
notes = ['Infinite deck; dealer %s soft 17, peeks;' % ('hits' if H17 else 'stands on'),
         'double any two cards, double after split;',
         'unlimited splits, split aces one card (re-split',
         'aces allowed); blackjack pays 3:2; no surrender.']
for line in notes:
    svg.append('<text x="%d" y="%d" font-size="12">%s</text>' % (side_x, sy, line))
    sy += 16

# at the foot of the side column: a QR code for the source URL, and the URL
import subprocess
qr = [line[::2] for line in subprocess.run(['qrencode', '-t', 'ASCII', '-m', '0', '-l', 'M', args.source],
                                           capture_output=True, text=True, check=True).stdout.splitlines()]
MOD = 4                      # px per module
QUIET = 4                    # modules of white margin, as the QR spec asks
qsize = (len(qr) + 2 * QUIET) * MOD
qx = side_x
qy = height - 34 - qsize
svg.append('<rect x="%d" y="%d" width="%d" height="%d" fill="#fff"/>' % (qx, qy, qsize, qsize))
svg.append('<path fill="#000" d="%s"/>' % ''.join(
    'M%d %dh%dv%dh-%dz' % (qx + (QUIET + c) * MOD, qy + (QUIET + r) * MOD, MOD, MOD, MOD)
    for (r, row) in enumerate(qr) for (c, ch) in enumerate(row) if ch == '#'))
svg.append('<text x="%d" y="%d" font-size="12">Source: %s</text>' % (side_x, height - 14, args.source))
assert sy < qy, 'side column runs into the QR code'
svg.append('</svg>')

with open(args.out, 'w') as fh:
    fh.write('\n'.join(svg) + '\n')
print('wrote %s (%d cells of the y-range)' % (args.out, len(cells)), file=sys.stderr)
