#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# How straight are the boundary curves of ace_strategy.sage?  Each boundary
# is a curve x = r(y), a root of a polynomial p(x, y) of high degree (up to
# 19 in x and 25 in y), but over the rectangle x in [-10, 10], y in [2, 6]
# most of them are close to straight lines.  For every chart cell and every
# change of play in it, this takes the boundary's exact x at the sample y0
# of each y-cell of the saved solution, fits a straight line x = a + b y by
# least squares, and prints how far the curve strays from it (and from a
# quadratic fit), in units of the Hi-Lo count x.  In ace_strategy.svg one
# pixel of a chart square is 20/58 = 0.34 of x.
#
# Piecewise fits (--piecewise):
#    by polynomial   one line (or parabola) for each y-range over which the
#                    boundary stays a root of the same polynomial p(x, y);
#                    the curve may kink or even jump where p changes
#    free pieces     the fewest pieces, breakpoints anywhere, such that each
#                    piece's least-squares line (or parabola) is within the
#                    tolerance; found greedily left to right, which is
#                    optimal since a piece of a good piece is good.  Pieces
#                    needn't join (some boundaries jump).
#
# Only the boundaries of the game without surrender are measured, over y in
# --yrange.
#
# The boundary points are cached in --cache, so a rerun needn't load the
# solution.

import os
import sys
import argparse
import numpy as np

load(os.path.join(os.path.dirname(os.path.abspath(sys.argv[0])), 'ace_exact_core.sage'))

parser = argparse.ArgumentParser(description='Measure how far the ace_strategy.sage boundaries are from straight lines')
parser.add_argument('--rule', choices=['S17', 'H17'], default='S17', help='dealer stands (S17) or hits (H17) soft 17')
parser.add_argument('--solution', help='solution files, comma-separated (default: every ace_strategy_<rule>*.sobj)')
parser.add_argument('--yrange', default='2,6', help='ace density range measured (default 2,6)')
parser.add_argument('--min-points', type=int, default=10, help='skip boundary runs with fewer sample points (default 10)')
parser.add_argument('--cache', help='cache of the boundary points (default ace_curvature_<rule>.pts.sobj)')
parser.add_argument('--piecewise', action='store_true', help='also fit piecewise linear and piecewise quadratic')
parser.add_argument('--tol', default='0.05,0.1,0.34', help='tolerances for the free-piece counts (default 0.05,0.1,0.34)')
args = parser.parse_args(sys.argv[1:])
args.cache = args.cache or 'ace_curvature_%s.pts.sobj' % args.rule

PIXEL = 20.0 / 58
TOLS = [float(t) for t in args.tol.split(',')]

if os.path.exists(args.cache):
    (names, series_all) = load(args.cache)
else:
    (ylo, yhi) = [QQ(v) for v in args.yrange.split(',')]
    sol = load_solution(args.solution.split(',') if args.solution else solution_files(args.rule), ev_ys=[])
    cells = [c for c in sol['cells'] if ylo <= c['L'] and c['U'] <= yhi]
    names = sol['ROW_NAMES']
    series_all = []
    for (i, name) in enumerate(names):
        for (j, up) in enumerate(UPS):
            series = {}
            for c in cells:
                (brs, vals) = without_surrender(c['cells'][i][j])
                for (k, (p, x0)) in enumerate(brs):
                    key = (vals[k], vals[k + 1])
                    series.setdefault(key, []).append((float(c['y0']), float(x0), p.degree(x), p.degree(y), str(p)))
            for (key, pts) in series.items():
                series_all.append(('%s vs %s' % (name, up_name(up)), '%s|%s' % key, pts))
    save((names, series_all), args.cache)

def maxdev(ys, xs, deg):
    if len(ys) <= deg + 1:
        return 0.0
    return float(np.max(np.abs(np.polyval(np.polyfit(ys, xs, deg), ys) - xs)))

def free_pieces(ys, xs, deg, tol):
    # fewest consecutive runs each fit within tol, greedy
    (n, i, count) = (len(ys), 0, 0)
    while i < n:
        j = i + 1
        while j < n and maxdev(ys[i:j + 1], xs[i:j + 1], deg) <= tol:
            j += 1
        count += 1
        i = j
    return count

rows = []
for (cell, ch, pts) in series_all:
    ys = np.array([q[0] for q in pts])
    if len(ys) < args.min_points or len(set(ys)) != len(ys):
        continue
    xs = np.array([q[1] for q in pts])
    polys = [q[4] for q in pts]
    runs = []          # index ranges with the same polynomial
    for (k, pp) in enumerate(polys):
        if runs and polys[runs[-1][1] - 1] == pp:
            runs[-1][1] = k + 1
        else:
            runs.append([k, k + 1])
    jump = float(np.max(np.abs(np.diff(xs)))) if len(xs) > 1 else 0.0
    row = dict(cell=cell, ch=ch, y1=ys.min(), y2=ys.max(), x1=xs.min(), x2=xs.max(),
               lin=maxdev(ys, xs, 1), quad=maxdev(ys, xs, 2), slope=np.polyfit(ys, xs, 1)[0],
               deg=max((q[2], q[3]) for q in pts), npoly=len(runs), jump=jump)
    if args.piecewise:
        row['plin'] = max(maxdev(ys[a:b], xs[a:b], 1) for (a, b) in runs)
        row['pquad'] = max(maxdev(ys[a:b], xs[a:b], 2) for (a, b) in runs)
        row['flin'] = [free_pieces(ys, xs, 1, t) for t in TOLS]
        row['fquad'] = [free_pieces(ys, xs, 2, t) for t in TOLS]
    rows.append(row)

rows.sort(key=lambda r: -r['lin'])
print('%d boundary curves.  max |curve - fit| in Hi-Lo count units (1 pixel in the SVG = %.2f)' % (len(rows), PIXEL))
print('jump = largest step in x between neighbouring y samples (0.02 apart)')
hdr = '%-16s %-6s %13s %15s %7s %7s %6s %7s %5s' % ('cell', 'change', 'y range', 'x range', 'line', 'quad',
                                                    'slope', 'max deg', 'jump')
if args.piecewise:
    hdr += ' %5s %7s %7s  %-12s %-12s' % ('polys', 'pw-lin', 'pw-quad', 'lin pieces', 'quad pieces')
print(hdr)
for r in rows:
    line = '%-16s %-6s %6.2f..%5.2f %+7.2f..%+6.2f %7.3f %7.3f %6.2f %7s %5.2f' % (
        r['cell'], r['ch'], r['y1'], r['y2'], r['x1'], r['x2'], r['lin'], r['quad'], r['slope'], '%d,%d' % r['deg'], r['jump'])
    if args.piecewise:
        line += ' %5d %7.3f %7.3f  %-12s %-12s' % (r['npoly'], r['plin'], r['pquad'],
                                                  '/'.join(map(str, r['flin'])), '/'.join(map(str, r['fquad'])))
    print(line)

def summary(key, label):
    devs = np.array([r[key] for r in rows])
    print('  %-34s' % label + ''.join('%8d' % int(np.sum(devs <= t)) for t in TOLS))

print()
print('curves (of %d) within each tolerance:' % len(rows))
print('  %-34s' % '' + ''.join('%8s' % ('<=%.2f' % t) for t in TOLS))
summary('lin', 'one line')
summary('quad', 'one parabola')
if args.piecewise:
    summary('plin', 'a line per polynomial')
    summary('pquad', 'a parabola per polynomial')
    print()
    print('free pieces needed, total over all curves, at tolerance:')
    print('  %-34s' % '' + ''.join('%8s' % ('<=%.2f' % t) for t in TOLS))
    for (key, label) in (('flin', 'linear pieces'), ('fquad', 'quadratic pieces')):
        print('  %-34s' % label + ''.join('%8d' % sum(r[key][k] for r in rows) for k in range(len(TOLS))))
    for (key, label) in (('flin', 'linear'), ('fquad', 'quadratic')):
        for (k, t) in enumerate(TOLS):
            hist = {}
            for r in rows:
                hist[r[key][k]] = hist.get(r[key][k], 0) + 1
            print('  %-9s tol %.2f: curves by piece count  %s' % (label, t, '  '.join('%d:%d' % kv for kv in sorted(hist.items()))))
