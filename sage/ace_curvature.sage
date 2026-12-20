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

import os
import sys
import argparse
import numpy as np

load(os.path.join(os.path.dirname(os.path.abspath(sys.argv[0])), 'ace_exact_core.sage'))

parser = argparse.ArgumentParser(description='Measure how far the ace_strategy.sage boundaries are from straight lines')
parser.add_argument('--solution', default='ace_strategy.sobj', help='solution file (default ace_strategy.sobj)')
parser.add_argument('--min-points', type=int, default=10, help='skip boundary runs with fewer sample points (default 10)')
args = parser.parse_args(sys.argv[1:])

sol = load(args.solution)
names = sol['ROW_NAMES']
cells = sol['cells']
PIXEL = 20.0 / 58

rows = []
for (i, name) in enumerate(names):
    for (j, up) in enumerate(UPS):
        series = {}
        for c in cells:
            (brs, vals) = c['cells'][i][j]
            for (k, (p, x0)) in enumerate(brs):
                key = (vals[k], vals[k + 1])
                series.setdefault(key, []).append((float(c['y0']), float(x0), p.degree(x), p.degree(y)))
        for (key, pts) in series.items():
            # one boundary per cell only (skip a transition that occurs twice in one cell)
            ys = np.array([q[0] for q in pts])
            if len(ys) < args.min_points or len(set(ys)) != len(ys):
                continue
            xs = np.array([q[1] for q in pts])
            lin = np.polyfit(ys, xs, 1)
            quad = np.polyfit(ys, xs, 2)
            r1 = np.max(np.abs(np.polyval(lin, ys) - xs))
            r2 = np.max(np.abs(np.polyval(quad, ys) - xs))
            dmax = max((q[2], q[3]) for q in pts)
            rows.append((r1, r2, '%s vs %s' % (name, up_name(up)), '%s|%s' % key, ys.min(), ys.max(),
                         xs.min(), xs.max(), lin[0], dmax))

rows.sort(reverse=True)
print('%d boundary curves.  max |curve - line| in Hi-Lo count units (1 pixel in the SVG = %.2f)' % (len(rows), PIXEL))
print('%-16s %-6s %13s %15s %9s %9s %7s %8s' % ('cell', 'change', 'y range', 'x range', 'line dev', 'quad dev',
                                              'slope', 'max deg'))
for (r1, r2, cell, ch, y1, y2, x1, x2, b, d) in rows:
    print('%-16s %-6s %6.2f..%5.2f %+7.2f..%+6.2f %9.3f %9.3f %7.2f %8s' % (cell, ch, y1, y2, x1, x2, r1, r2, b, '%d,%d' % d))
devs = np.array([r[0] for r in rows])
print()
for t in (0.05, 0.1, PIXEL, 1.0):
    print('curves within %.2f of a straight line: %d of %d' % (t, int(np.sum(devs <= t)), len(rows)))
