#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# Draw the solution saved by ace_strategy.sage as an SVG: one square for
# each cell of the strategy chart (hand by dealer up card), each square the
# (x, y) rectangle of Hi-Lo true count x (across) by ace density y (aces per
# deck remaining, up), clipped to the view --xrange by --yrange,
# colored by the best play.  The colors are the strategy chart's in
# www/style.css.  A larger square shows where the whole game has a positive
# expected value, and where it takes surrender, insurance or both.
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
parser.add_argument('--solution', help='solution files, comma-separated, joined (default: every ace_strategy_<rule>*.sobj)')
parser.add_argument('--out', help='SVG file to write (default ace_strategy_<rule>.svg)')
parser.add_argument('--samples', type=int, default=640,
                    help='points per boundary curve over the y-range shown (default 640)')
parser.add_argument('--xrange', default='-5,5', help='Hi-Lo true count range shown (default -5,5)')
parser.add_argument('--yrange', default='2,6', help='ace density range shown (default 2,6, with the full deck\'s 4 in the middle)')
parser.add_argument('--no-surrender', action='store_true',
                    help='draw the game without late surrender (default out file: ace_strategy_<rule>_nosurrender.svg)')
parser.add_argument('--jobs', type=int, default=os.cpu_count(), help='processes, 4 at most (default: all CPUs)')
parser.add_argument('--source', default='https://freesoft.org/blackjack', help='source URL, as a QR code and text at the foot')
args = parser.parse_args(sys.argv[1:])

files = args.solution.split(',') if args.solution else solution_files(args.rule)
args.out = args.out or 'ace_strategy_%s%s.svg' % (args.rule, '_nosurrender' if args.no_surrender else '')
# The traced curves are cached: loading the solutions takes many minutes, and
# a change of layout needs only the curves.
CACHE = 'ace_diagram_%s.cache.sobj' % args.rule
CACHE_KEY = ([(f, os.path.getsize(f), os.path.getmtime(f)) for f in files], args.samples, args.xrange, args.yrange, 'surrender')
cached = load(CACHE) if os.path.exists(CACHE) else None
if not (cached and cached['key'] == CACHE_KEY):
    cached = None

def solution_info(s):
    # all of a solution but the slices
    return dict({k: s[k] for k in s if k not in ('cells', 'Q')}, ncells=len(s['cells']))

if cached:
    sol = cached['sol']
else:
    # The slices of a whole solution take some 18 GB of memory, so the files
    # are traced one at a time in processes of their own (see trace_file),
    # after a first look for the y-ranges.  The names give those if they can:
    # ace_strategy_<rule>_y<from>-<to>.sobj; loading a file just to ask takes long.
    import re
    ranges = [re.search(r'_y(\d+)-(\d+)\.sobj$', f) for f in files]
    assert files and all(ranges), 'solution files must be named ..._y<from>-<to>.sobj'
    pieces = sorted((int(m.group(1)), int(m.group(2)), f) for (m, f) in zip(ranges, files))
    for (p, q) in zip(pieces, pieces[1:]):
        assert p[1] == q[0], 'the solution files leave a gap or overlap at y = %d' % p[1]
    sol = {'YMIN': QQ(pieces[0][0]), 'YMAX': QQ(pieces[-1][1]), 'h17': args.rule == 'H17', 'ROW_NAMES': ROW_NAMES}
H17 = sol.get('h17', False)        # solutions from before the option are S17
assert H17 == (args.rule == 'H17'), '%s is a %s solution' % (files, 'H17' if H17 else 'S17')
(YMIN, YMAX) = (sol['YMIN'], sol['YMAX'])
# the view: the part of the solved rectangle drawn; everything is clipped to it
(VX0, VX1) = [QQ(sage_eval(v)) for v in args.xrange.split(',')]
(VY0, VY1) = [QQ(sage_eval(v)) for v in args.yrange.split(',')]
assert XMIN <= VX0 < VX1 <= XMAX and YMIN <= VY0 < VY1 <= YMAX, 'view outside the solved rectangle'
names = sol['ROW_NAMES']

COLORS = {'H': '#5fae3e', 'S': '#e2302b', 'D': '#b48fc6', 'Ds': '#e879b0', 'P': '#f4e83a',
          # surrender: a dark shade of the play it replaces
          'Xh': '#2c5c1b', 'Xs': '#7d1210', 'Xp': '#9a8f0c',
          # who is ahead: the player always, or only with ...
          '+': '#2f9e5b', '-': '#5b6b78', '+ins': '#0f4f2a',
          '+either': '#0f4f2a', '+sur': '#e0b52c', '+both': '#c8601e'}
LEGEND = [('H', 'hit'), ('S', 'stand'), ('D', 'double, else hit'), ('Ds', 'double, else stand'), ('P', 'split')]
# beside the play each replaces
LEGEND_X = {} if args.no_surrender else {'H': ('Xh', 'surrender, else hit'), 'S': ('Xs', 'surrender, else stand'),
                                         'P': ('Xp', 'surrender, else split')}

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
    # follow the real root of p through (xa, ya) to y = yb; None if the root
    # stops being real (or merges with another) before yb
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
            if abs(h) < 1e-9:
                return None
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
            lost = False
            for i in part:
                # A boundary can end inside its y-cell: where a region opens
                # at a fold (two roots of p meet and turn complex), which the
                # sampled solution places at a cell edge.  Then the curve is
                # held at its last tracked point for the rest of the cell,
                # so the two edges of the region pinch together there; the
                # error is under one y sample.
                if not lost:
                    nx = np_track(p, py, px, ys[i])
                    if nx is None:
                        lost = True
                    else:
                        (px, py) = (nx, float(ys[i]))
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

def trace_regions(cells, get_packed):
    # get_packed(c): the packed PW of a square for the y-cell c of cells.  Returns a
    # list of (plays, L, U, ys, xs): consecutive cells with the same plays in
    # the same order are one group (the boundary curves are continuous across
    # cells, even where their polynomial changes), and xs[k][i] is the x of
    # the boundary between plays k and k + 1 at ys[i].
    groups = []
    for c in cells:
        if c['U'] <= VY0 or c['L'] >= VY1:
            continue
        packed = get_packed(c)
        sig = tuple(packed[1])
        if not (groups and groups[-1][0] == sig and groups[-1][2] == float(c['L'])):
            groups.append([sig, float(c['L']), float(c['U']), [], [[] for _ in sig[1:]]])
        g = groups[-1]
        g[2] = float(c['U'])
        if len(sig) > 1:
            cys = y_samples(c)
            g[3] += cys
            for (k, line) in enumerate(curve_points(packed, c['y0'], cys)):
                g[4][k] += line
    return groups

def ins_index(yv):
    # insurance pays when x is above this (see ace_strategy.sage)
    return 2 * yv - 16 / 3

def trace_insurance(cells, groups, parts):
    # groups: the sign of an overall EV, from trace_regions, and parts: what in
    # the solution adds up to that EV.  Insurance, taken
    # whenever it pays, adds (y/52) (1/2) (16 + 3x - 6y)/104 to the EV above
    # its index.  Where the index is below a break-even count, that moves the
    # break-even count down.  Returns bands, each a list of (y, x with
    # insurance, x without); a band ends in a point where the index meets the
    # break-even curve, since insurance is worth nothing there.
    R = RealField(300)
    def in_x(f, yv):
        # the coefficients in x of f(x, yv)
        f = parent(x)(f)
        cs = [R(0)] * (f.degree(x) + 1)
        for (e, cf) in f.dict().items():
            cs[e[0]] += R(cf) * yv^e[1]
        return cs
    def horner(cs, xv):
        v = R(0)
        for cf in reversed(cs):
            v = v * xv + cf
        return v
    def solve(c, yf, xb):
        yv = R(yf)
        brs = {part: [b[0] for b in curve_points(c[part], c['y0'], [yf])] for part in parts}
        q = in_x(Q, yv)           # the same Q in every solution
        polys = {}
        def ev(xv):
            total = 0
            for part in parts:
                i = sum(1 for b in brs[part] if b < xv)
                if (part, i) not in polys:
                    polys[part, i] = in_x(c[part][1][i], yv)
                total += horner(polys[part, i], xv)
            return total / horner(q, xv)
        # not quite 0 where a play changes inside a slice of a sampled solution;
        # 2e-5 is about 0.004 counts, a tenth of a pixel
        assert abs(ev(R(xb))) < 2e-5, 'the EV is not 0 at the break-even count'
        (lo, hi) = (R(max(ins_index(yf), float(XMIN))), R(xb))
        for _ in range(40):
            mid = (lo + hi) / 2
            if ev(mid) + yv / 104 * (16 + 3 * mid - 6 * yv) / 104 < 0:
                lo = mid
            else:
                hi = mid
        return float(hi)
    bands = []
    for (sig, L, U, ys, xs) in groups:
        for k in range(len(sig) - 1):
            if (sig[k], sig[k + 1]) != ('-', '+'):
                continue
            band = []
            prev = None              # (y, x without, how far it is above the index)
            for (yf, xb) in zip(ys, xs[k]):
                gap = xb - ins_index(yf)
                if gap > 0:
                    c = next(c for c in cells if c['L'] <= yf <= c['U'])
                    band.append((yf, solve(c, yf, xb), xb))
                elif prev and prev[2] > 0:
                    t = prev[2] / (prev[2] - gap)
                    (yt, xt) = (prev[0] + t * (yf - prev[0]), prev[1] + t * (xb - prev[1]))
                    band.append((yt, xt, xt))
                prev = (yf, xb, gap)
            if band:
                bands.append(band)
    return bands

def draw_insurance(panel, bands, svg, color):
    for band in bands:
        with_ins = [(panel.X(xi), panel.Y(yv)) for (yv, xi, xb) in band]
        without = [(panel.X(xb), panel.Y(yv)) for (yv, xi, xb) in band]
        polygon(svg, with_ins + without[::-1], panel, color)
        for line in (with_ins, without):
            for run in clip_polyline(line, panel):
                svg.append('<polyline points="%s" fill="none" stroke="#222" stroke-width="0.5" stroke-linecap="round" stroke-linejoin="round"/>'
                           % ' '.join('%.2f,%.2f' % pt for pt in run))

def draw_regions(panel, groups, svg, colors=COLORS):
    # colors: a play left out of it is not painted, only outlined
    # groups: from trace_regions.  In a partial solution, y-ranges not yet
    # solved are left hatched.
    if sol.get('partial'):
        svg.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="url(#unsolved)"/>'
                   % (panel.x0, panel.y0, panel.w, panel.h))
    (xlo, xhi) = (float(XMIN), float(XMAX))
    edges = []
    for (sig, L, U, ys, xs) in groups:
        if len(sig) == 1:
            if sig[0] not in colors:
                continue
            polygon(svg, [(panel.x0, panel.Y(L)), (panel.x0, panel.Y(U)), (panel.x0 + panel.w, panel.Y(U)),
                          (panel.x0 + panel.w, panel.Y(L))], panel, colors[sig[0]])
            continue
        bounds = [[xlo] * len(ys)] + xs + [[xhi] * len(ys)]
        for (k, v) in enumerate(sig):
            if v not in colors:
                continue
            (left, right) = (bounds[k], bounds[k + 1])
            pts = [(panel.X(left[0]), panel.Y(L))] + \
                  [(panel.X(left[i]), panel.Y(ys[i])) for i in range(len(ys))] + \
                  [(panel.X(left[-1]), panel.Y(U)), (panel.X(right[-1]), panel.Y(U))] + \
                  [(panel.X(right[i]), panel.Y(ys[i])) for i in reversed(range(len(ys)))] + \
                  [(panel.X(right[0]), panel.Y(L))]
            polygon(svg, pts, panel, colors[v], ' stroke="%s" stroke-width="0.25"' % colors[v])
        for line in xs:
            edges += clip_polyline([(panel.X(line[i]), panel.Y(ys[i])) for i in range(len(ys))], panel)
    # where a region opens or closes between two groups, its edge runs along
    # the slice edge: outline it wherever the plays below and above differ
    for (g, h) in zip(groups, groups[1:]):
        if g[2] != h[1]:
            continue
        (b1, b2) = ([xl[-1] for xl in g[4]], [xl[0] for xl in h[4]])
        cuts = sorted([xlo, xhi] + b1 + b2)
        for (x1, x2) in zip(cuts, cuts[1:]):
            mid = (x1 + x2) / 2
            if x2 > x1 and g[0][sum(1 for v in b1 if v < mid)] != h[0][sum(1 for v in b2 if v < mid)]:
                edges += clip_polyline([(panel.X(x1), panel.Y(g[2])), (panel.X(x2), panel.Y(g[2]))], panel)
    for e in edges:
        svg.append('<polyline points="%s" fill="none" stroke="#222" stroke-width="0.5" stroke-linecap="round" stroke-linejoin="round"/>'
                   % ' '.join('%.2f,%.2f' % pt for pt in e))
    guides(panel, svg)

def guides(panel, svg):
    # the axes x = 0 and y = 4, drawn as white dots: along x = 0 a dot at
    # each whole ace density strictly inside the square (3, 4 and 5), along y = 4
    # a dot at each integer Hi-Lo count; the same on every square whatever
    # its size.  Then the frame.
    r = max(0.6, panel.w / 160)
    pts = []
    if VX0 <= 0 <= VX1:
        pts += [(panel.X(0), panel.Y(v)) for v in srange(floor(VY0) + 1, ceil(VY1))]
    if VY0 <= 4 <= VY1:
        pts += [(panel.X(v), panel.Y(4)) for v in srange(ceil(VX0), floor(VX1) + 1) if v != 0]
    svg.append('<g fill="#fff">' + ''.join('<circle cx="%.1f" cy="%.1f" r="%.2g"/>' % (xv, yv, r)
                                           for (xv, yv) in pts) + '</g>')
    svg.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="none" stroke="#111" stroke-width="0.6"/>'
               % (panel.x0, panel.y0, panel.w, panel.h))

SQ = 58          # square size
GAP = 5
side_x = 24      # the side column, left of the squares
side_w = 330
LEFT = side_x + side_w + 91      # the squares; the row labels end 8 px before
TOP = 74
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
grid_r = LEFT + cols * (SQ + GAP) - GAP
width = grid_r + 24
height = yy + 30

svg = []
svg.append('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" '
           'font-family="Helvetica, Arial, sans-serif">' % (width, height, width, height))
svg.append('<style>.guide{stroke:#fff;stroke-width:0.6;stroke-dasharray:2,2;opacity:0.85}'
           ' text{fill:#111}</style>')
svg.append('<defs><pattern id="unsolved" width="6" height="6" patternUnits="userSpaceOnUse" '
           'patternTransform="rotate(45)"><rect width="6" height="6" fill="#ddd"/>'
           '<line x1="0" y1="0" x2="0" y2="6" stroke="#999" stroke-width="2"/></pattern></defs>')
svg.append('<rect width="100%" height="100%" fill="#ffffff"/>')
svg.append('<text x="%.1f" y="%d" font-size="20" font-weight="bold" text-anchor="middle">Blackjack strategy by Hi-Lo true count and ace density</text>'
           % ((LEFT + grid_r) / 2, TOP - 30))

for (j, up) in enumerate(UPS):
    svg.append('<text x="%.1f" y="%d" font-size="14" font-weight="bold" text-anchor="middle">%s</text>'
               % (LEFT + j * (SQ + GAP) + SQ / 2, TOP - 6, up_name(up)))
# the sign of the overall EV without and with surrender, and what adds up to it
EVS = {'ev_sign': ('ev',), 'ev_sur_sign': ('ev', 'sur_gain')}

def trace_file(piece):
    # everything drawn from one solution file: its regions (of the squares by
    # row, and of the EVs by name), its insurance bands and its solution_info
    (lo, hi, path) = piece
    s = load(path)
    cells = s['cells']
    assert 'ev_sur_sign' in cells[0], '%s is from before surrender was added: solve it again' % path
    assert (s['YMIN'], s['YMAX']) == (lo, hi) and s.get('h17', False) == H17 and s['ROW_NAMES'] == names, \
        '%s is not the solution its name says' % path
    regions = {i: [trace_regions(cells, lambda c: c['cells'][i][j]) for j in range(len(UPS))] for i in ORDER}
    for which in EVS:
        regions[which] = trace_regions(cells, lambda c: c[which])
    insurance = {which: trace_insurance(cells, regions[which], EVS[which]) for which in EVS}
    return (regions, insurance, solution_info(s))

def join_groups(parts):
    # the regions of one square from consecutive files, as trace_regions would
    # have made them from all the slices at once
    out = []
    for g in [g for part in parts for g in part]:
        if out and out[-1][0] == g[0] and out[-1][2] == g[1]:
            last = out[-1]
            out[-1] = [g[0], last[1], g[2], last[3] + g[3], [p + q for (p, q) in zip(last[4], g[4])]]
        else:
            out.append(g)
    return out

def join_bands(parts):
    # likewise for the insurance bands: a band that is still open at the end
    # of a file goes on in the next
    out = []
    for band in [band for part in parts for band in part]:
        if out and abs(out[-1][-1][0] - band[0][0]) < 1e-6 and abs(out[-1][-1][2] - band[0][2]) < 1e-2:
            out[-1] = out[-1] + band
        else:
            out.append(band)
    return out

if cached:
    regions = cached['regions']
    insurance = cached['insurance']
else:
    import multiprocessing
    parts = []
    todo = [p for p in pieces if p[1] > VY0 and p[0] < VY1]
    # each process holds one file, about 3 GB
    with multiprocessing.get_context('fork').Pool(min(args.jobs, 4), maxtasksperchild=int(1)) as pool:
        for (p, out) in zip(todo, pool.imap(trace_file, todo, chunksize=1)):
            parts.append(out)
            print('traced %s' % p[2], file=sys.stderr, flush=True)
    regions = {i: [join_groups([p[0][i][j] for p in parts]) for j in range(len(UPS))] for i in ORDER}
    for which in EVS:
        regions[which] = join_groups([p[0][which] for p in parts])
    insurance = {which: join_bands([p[1][which] for p in parts]) for which in EVS}
    sol['ncells'] = sum(p[2]['ncells'] for p in parts)
    sol['partial'] = any(p[2].get('partial') for p in parts)
    save({'key': CACHE_KEY, 'sol': sol, 'regions': regions, 'insurance': insurance}, CACHE)

def drop_surrender(groups):
    # the regions of a square without surrender: Xh is H, and so on, and the
    # boundaries between a play and itself go
    out = []
    for (sig, L, U, ys, xs) in groups:
        plain = [v[1:].upper() if v[0] == 'X' else v for v in sig]
        k = [k for k in range(len(xs)) if plain[k] != plain[k + 1]]
        out.append([tuple(plain[:1] + [plain[i + 1] for i in k]), L, U, ys, [xs[i] for i in k]])
    return out

for i in ORDER:
    svg.append('<text x="%d" y="%.1f" font-size="13" text-anchor="end">%s</text>' % (LEFT - 8, row_y[i] + SQ / 2 + 4, names[i]))
    for j in range(len(UPS)):
        draw_regions(Panel(LEFT + j * (SQ + GAP), row_y[i], SQ, SQ),
                     drop_surrender(regions[i][j]) if args.no_surrender else regions[i][j], svg)

# from the bottom of what is above a subtitle to the subtitle's baseline
# (a row of the legends is a 16 px box and 6 px of space)
HEAD_GAP = 34
# side, below the logo: the rules, legend, axes key, and the overall EV
sy = TOP + 44
notes = ['Infinite deck; dealer %s soft 17, peeks;' % ('hits' if H17 else 'stands on'),
         'double any two cards, double after split;',
         'unlimited splits, split aces one card;',
         'blackjack pays 3:2; %s surrender.' % ('no' if args.no_surrender else 'late')]
for line in notes:
    svg.append('<text x="%d" y="%d" font-size="12">%s</text>' % (side_x, sy, line))
    sy += 16
sy += HEAD_GAP - 16
svg.append('<text x="%d" y="%d" font-size="15" font-weight="bold">Plays</text>' % (side_x, sy))
sy += 12
def legend_box(xv, code):
    svg.append('<rect x="%d" y="%d" width="22" height="16" fill="%s" stroke="#111" stroke-width="0.5"/>'
               % (xv, sy, COLORS[code]))

for (code, desc) in LEGEND:
    for (xv, dx, entry) in ((side_x, 58, (code, desc)), (side_x + 176, 54, LEGEND_X.get(code))):
        if entry:
            legend_box(xv, entry[0])
            svg.append('<text x="%d" y="%d" font-size="13" font-weight="bold">%s</text>' % (xv + 30, sy + 12, entry[0]))
            svg.append('<text x="%d" y="%d" font-size="13">%s</text>' % (xv + dx, sy + 12, entry[1]))
    sy += 22

def side_legend(rows):
    # rows of one or two (color, words)
    global sy
    for row in rows:
        for (xv, (code, desc)) in zip((side_x, side_x + 176), row):
            legend_box(xv, code)
            svg.append('<text x="%d" y="%d" font-size="13">%s</text>' % (xv + 30, sy + 12, desc))
        sy += 22
sy += HEAD_GAP - 6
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
# Painted from the largest area to the smallest, each over the last: ahead with
# surrender and insurance, with surrender, with insurance, and without either.
# Each area holds the ones after it, except that nothing makes insurance alone
# move the break-even count less than surrender alone: checked here.
if args.no_surrender:
    draw_regions(big, regions['ev_sign'], svg)
    draw_insurance(big, insurance['ev_sign'], svg, COLORS['+ins'])
    EV_LEGEND = [[('+', 'player ahead'), ('-', 'house ahead')], [('+ins', 'player ahead with insurance')]]
else:
    def least_x(yv):
        # the break-even count with surrender alone (the one the player gets ahead at)
        for (sig, L, U, ys, xs) in regions['ev_sur_sign']:
            if L <= yv <= U:
                return min([np.interp(yv, ys, xs[k]) for k in range(len(xs)) if sig[k + 1] == '+'], default=float(XMIN))
    for band in insurance['ev_sign']:
        for (yv, xi, xb) in band:
            assert xi >= least_x(yv) - 1e-3, 'insurance alone does more than surrender alone at y = %s' % yv
    draw_regions(big, regions['ev_sur_sign'], svg, {'+': COLORS['+sur'], '-': COLORS['-']})
    draw_insurance(big, insurance['ev_sur_sign'], svg, COLORS['+both'])
    draw_regions(big, regions['ev_sign'], svg, {'+': COLORS['+']})
    draw_insurance(big, insurance['ev_sign'], svg, COLORS['+either'])
    EV_LEGEND = [[('+', 'player ahead'), ('-', 'house ahead')],
                 [('+either', 'player ahead with surrender or insurance')],
                 [('+sur', 'player ahead with surrender')],
                 [('+both', 'player ahead with surrender and insurance')]]
guides(big, svg)                 # again, over the insurance bands
axes(big)
sy = big.y0 + big.h + 50
if sol.get('partial'):
    svg.append('<rect x="%d" y="%d" width="22" height="16" fill="url(#unsolved)" stroke="#111" stroke-width="0.5"/>'
               % (side_x, sy))
    svg.append('<text x="%d" y="%d" font-size="13">not yet solved</text>' % (side_x + 30, sy + 12))
    sy += 22
side_legend(EV_LEGEND)

# insurance: take it when x > 2y - 16/3, a straight line (the insurance bet
# is decided by one card, so its EV is linear in the card odds).  Surrender
# leaves it where it is: late surrender is only on offer once the dealer has
# peeked, when the insurance bet is already settled
sy += HEAD_GAP - 6
ins = Panel(side_x + 40, sy + 22, 260, 260)
svg.append('<text x="%d" y="%d" font-size="15" font-weight="bold">Insurance (dealer shows an ace)</text>' % (side_x, sy))
yl = [float(YMIN), float(YMAX)]
xl = [2 * v - 16.0 / 3 for v in yl]
xr = max(float(XMAX), xl[1])
svg.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="%s"/>' % (ins.x0, ins.y0, ins.w, ins.h, COLORS['-']))
pts = [(ins.X(xl[0]), ins.Y(yl[0])), (ins.X(xl[1]), ins.Y(yl[1])), (ins.X(xr), ins.Y(yl[1])), (ins.X(xr), ins.Y(yl[0]))]
polygon(svg, pts, ins, COLORS['+'])
for run in clip_polyline([pts[0], pts[1]], ins):
    svg.append('<polyline points="%s" fill="none" stroke="#222" stroke-width="0.5"/>' % ' '.join('%.1f,%.1f' % pt for pt in run))
guides(ins, svg)
axes(ins)
sy = ins.y0 + ins.h + 50
side_legend([[('+', 'insure'), ('-', "don't insure")]])

# Ace density from the counts the trainer asks for: with D decks, after n
# cards of which a are aces, there are y = (4D - a) / (D - n/52) aces per deck
# remaining.  One chart each for 1 deck dealt to the last card and 6 and 8
# decks dealt to 75%.  Each reachable (n, a) is coloured by y on a diverging
# scale around 4 (red ace-poor, down to 0; blue ace-rich, up to 10 and more),
# with the lines of constant y = 0, 1, ..., 10: straight, a = 4D - y (D - n/52).
def div_color(yv):
    yv = min(10.0, max(0.0, float(yv)))
    (lo, mid, hi) = ((0xec, 0x46, 0x47), (0xef, 0xef, 0xef), (0x25, 0x7d, 0xe0))
    (a, b, t) = (lo, mid, yv / 4) if yv < 4 else (mid, hi, (yv - 4) / 6)
    return '#%02x%02x%02x' % tuple(int(round(a[k] + (b[k] - a[k]) * t)) for k in range(3))

def density_chart(svg, dp, D, nmax, xstep, ystep, label_n):
    # label_n: the n at which the lines are labelled, or None for the right
    # margin (where the shoe isn't dealt out, the lines leave well apart)
    DX = lambda n: dp.x0 + float(n) / nmax * dp.w
    DY = lambda a: dp.y0 + dp.h - (float(a) + 0.5) / (4 * D + 1) * dp.h
    (xr, ch) = (dp.x0 + dp.w, dp.h / (4 * D + 1))
    for a in range(4 * D + 1):
        # squares centred on n, runs of one colour drawn as one; each reaches
        # a little under the next so that no seams show
        runs = []
        for n in range(nmax + 1):
            if a <= n < 52 * D and 4 * D - a <= 52 * D - n:
                col = div_color((4 * D - a) / (D - n / 52))
                if runs and runs[-1][0] == col and runs[-1][2] == n - 1:
                    runs[-1][2] = n
                else:
                    runs.append([col, n, n])
        for (k, (col, n1, n2)) in enumerate(runs):
            x1 = max(dp.x0, DX(n1 - 0.5))
            x2 = min(xr, DX(n2 + 0.5) + (0.3 if k + 1 < len(runs) else 0))
            top = max(dp.y0, DY(a) - ch / 2 - 0.3)
            svg.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="%s"/>'
                       % (x1, top, x2 - x1, DY(a) + ch / 2 - top, col))
    for yv in range(11):
        aces = lambda n: 4 * D - yv * (D - n / 52)
        for run in clip_polyline([(DX(n), DY(aces(n))) for n in (0, nmax)], dp):
            svg.append('<polyline points="%s" fill="none" stroke="%s" stroke-width="%s"%s/>'
                       % (' '.join('%.2f,%.2f' % pt for pt in run), '#111' if yv == 4 else '#555',
                          '1.3' if yv == 4 else '0.6', '' if yv == 4 else ' stroke-dasharray="3,2"'))
        bold = ' font-weight="bold"' if yv == 4 else ''
        if label_n is None:
            svg.append('<text x="%.1f" y="%.1f" font-size="9"%s>%d</text>' % (xr + 5, DY(aces(nmax)) + 3.2, bold, yv))
        else:
            (lx, ly) = (DX(label_n), DY(aces(label_n)))
            svg.append('<rect x="%.1f" y="%.1f" width="13" height="9" rx="2" fill="#fff" stroke="none" opacity="0.9"/>'
                       % (lx - 6.5, ly - 4.5))
            svg.append('<text x="%.1f" y="%.1f" font-size="8" text-anchor="middle"%s>%d</text>' % (lx, ly + 2.9, bold, yv))
    svg.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="none" stroke="#111" stroke-width="0.6"/>'
               % (dp.x0, dp.y0, dp.w, dp.h))
    # a label at each step; if the right-hand end is a half step (234 cards is
    # 4 1/2 decks), smaller ones at the half steps too
    for n in range(0, nmax + 1, xstep // 2 if nmax % xstep else xstep):
        svg.append('<text x="%.1f" y="%.1f" font-size="%s" text-anchor="middle">%d</text>'
                   % (DX(n), dp.y0 + dp.h + 13, '11' if n % xstep == 0 else '8', n))
    for a in range(0, 4 * D + 1, ystep):
        svg.append('<text x="%.1f" y="%.1f" font-size="11" text-anchor="end">%d</text>' % (dp.x0 - 5, DY(a) + 4, a))
    svg.append('<text x="%.1f" y="%.1f" font-size="12" text-anchor="middle">cards seen</text>'
               % (dp.x0 + dp.w / 2, dp.y0 + dp.h + 28))
    svg.append('<text font-size="12" text-anchor="middle" transform="translate(%.1f %.1f) rotate(-90)">aces seen</text>'
               % (dp.x0 - 26, dp.y0 + dp.h / 2))

sy += HEAD_GAP - 6
svg.append('<text x="%d" y="%d" font-size="15" font-weight="bold">Ace density (aces per deck remaining)</text>' % (side_x, sy))
sy += 22
# first a table of the even density, cards seen over aces seen: 4 aces per deck
# is an ace every 13 cards, up to 6 decks.  Centred on the charts below; it is
# wider than they are, and just fits between the page edge and the row labels
svg.append('<text x="%d" y="%d" font-size="13" font-weight="bold">Even ace density (4 aces/deck)</text>' % (side_x, sy))
EVEN_N = 24
EVEN_W = 15                  # px per column
even_x = side_x + 40 + 260 / 2 - EVEN_N * EVEN_W / 2
for (dy, step) in [(16, 13), (30, 1)]:
    for k in range(1, EVEN_N + 1):
        svg.append('<text x="%.1f" y="%d" font-size="7.4" text-anchor="middle">%d</text>'
                   % (even_x + (k - 0.5) * EVEN_W, sy + dy, k * step))
svg.append('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="#999" stroke-width="0.5"/>'
           % (even_x, sy + 19.5, even_x + EVEN_N * EVEN_W, sy + 19.5))
sy += 52
for (D, nmax, xstep, ystep, label_n, title) in [(1, 52, 13, 1, 36, '1 deck, full penetration'),
                                                (6, 234, 52, 4, None, '6 decks, 75% penetration'),
                                                (8, 312, 52, 4, None, '8 decks, 75% penetration')]:
    svg.append('<text x="%d" y="%d" font-size="13" font-weight="bold">%s</text>' % (side_x, sy, title))
    dp = Panel(side_x + 40, sy + 9, 260, 192)
    density_chart(svg, dp, D, nmax, xstep, ystep, label_n)
    sy = dp.y0 + dp.h + 52
# colour key
sy -= 8
NB = 100
for k in range(NB):
    svg.append('<rect x="%.2f" y="%d" width="%.2f" height="10" fill="%s"/>'
               % (dp.x0 + k * dp.w / NB, sy, dp.w / NB + (0.3 if k + 1 < NB else 0), div_color(10 * (k + 0.5) / NB)))
svg.append('<rect x="%.2f" y="%d" width="%.2f" height="10" fill="none" stroke="#111" stroke-width="0.5"/>' % (dp.x0, sy, dp.w))
for v in range(0, 11, 2):
    svg.append('<text x="%.1f" y="%d" font-size="11" text-anchor="middle">%s</text>'
               % (dp.x0 + v / 10 * dp.w, sy + 22, '10+' if v == 10 else v))
svg.append('<text x="%.1f" y="%d" font-size="12" text-anchor="middle">ace density: red ace-poor, blue ace-rich</text>'
           % (dp.x0 + dp.w / 2, sy + 37))
sy += 42

# at the head of the side column the freesoft.org logo, its text baseline (and
# so the right tip of the scrub) level with the top of the first row of
# squares; at the foot "For More Information", a QR code for the source URL and the URL under it, its
# baseline level with the bottom of the last row
import base64
import subprocess
import tempfile
LOCKUP = os.path.expanduser('~/project/skills/freesoft-logo/lockup.py')
with tempfile.TemporaryDirectory() as tmpdir:
    # 520 px type: about 10 pixels per px of the SVG, 960 dpi in the PDF
    logo_png = os.path.join(tmpdir, 'logo.png')
    said = subprocess.run(['/usr/bin/python3', LOCKUP, logo_png, '--size', '520'],
                          check=True, capture_output=True, text=True).stdout
    logo_base = int(said.rsplit('baseline y=', 1)[1])       # px below the top of the PNG
    with open(logo_png, 'rb') as fh:
        logo = fh.read()
(logo_pw, logo_ph) = (int.from_bytes(logo[k:k + 4], 'big') for k in (16, 20))   # from the PNG header
logo_w = 300                 # the width of a side chart with its labels
logo_h = logo_w * logo_ph / logo_pw
logo_y = TOP - logo_w * logo_base / logo_pw
svg.append('<image x="%d" y="%.2f" width="%d" height="%.2f" href="data:image/png;base64,%s"/>'
           % (side_x, logo_y, logo_w, logo_h, base64.b64encode(logo).decode()))
qr = [line[::2] for line in subprocess.run(['qrencode', '-t', 'ASCII', '-m', '0', '-l', 'M', args.source],
                                           capture_output=True, text=True, check=True).stdout.splitlines()]
MOD = 4                      # px per module
QUIET = 4                    # modules of white margin, as the QR spec asks
qsize = (len(qr) + 2 * QUIET) * MOD
# centred under the logo
qx = side_x + (logo_w - qsize) // 2
qy = yy - GAP - 15 - qsize
svg.append('<rect x="%d" y="%d" width="%d" height="%d" fill="#fff"/>' % (qx, qy, qsize, qsize))
svg.append('<path fill="#000" d="%s"/>' % ''.join(
    'M%d %dh%dv%dh-%dz' % (qx + (QUIET + c) * MOD, qy + (QUIET + r) * MOD, MOD, MOD, MOD)
    for (r, row) in enumerate(qr) for (c, ch) in enumerate(row) if ch == '#'))
svg.append('<text x="%.1f" y="%d" font-size="12" font-family="Liberation Mono, Courier New, monospace" text-anchor="middle">%s</text>'
           % (qx + qsize / 2, qy + qsize + 15, args.source))
# its title, like the other subtitles; sy is 5 px below the last line of text
QR_TITLE = qy - 12
assert QR_TITLE - (sy - 5) >= HEAD_GAP - 2, 'no room for the QR code: %.1f px' % (QR_TITLE - sy + 5)
svg.append('<text x="%d" y="%d" font-size="15" font-weight="bold">For More Information</text>' % (side_x, QR_TITLE))
svg.append('</svg>')

with open(args.out, 'w') as fh:
    fh.write('\n'.join(svg) + '\n')
print('wrote %s (%d cells of the y-range)' % (args.out, sol['ncells']), file=sys.stderr)
