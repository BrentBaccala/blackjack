#!/usr/bin/env python3
# Ace density (aces per deck remaining) as a function of the two counts the
# trainer quizzes: cards seen (the total count) and aces seen (the ace count).
#
# With D decks, after n cards of which a are aces,
#
#     aces per deck remaining  y = (4D - a) / ((52D - n) / 52)
#
# One panel per deck count (1, 2, 4, 6, 8).  Each square is one (n, a) the
# shoe can actually reach, coloured on a diverging scale around 4 (a normal
# deck): blue = ace-rich, red = ace-poor, clamped at 2 and 6 (the range
# ace_strategy.sage solves).  The lines of constant y are straight: a =
# 4D - y (D - n/52), all through the end of the shoe (52D, 4D); they are
# drawn every 0.5 from y = 5 down to 0 (y = 0: every ace seen, the top row).  The
# last quarter deck is left off: y swings wildly as the cards run out.
#
# usage: ace_density_chart.py [out-basename]   (writes .svg, .pdf, .png)

import sys
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.colors import LinearSegmentedColormap, TwoSlopeNorm

base = sys.argv[1] if len(sys.argv) > 1 else 'ace_density'
DECKS = [1, 2, 4, 6, 8]
LINES = [5.0 - 0.5 * k for k in range(11)]      # 5, 4.5, ..., 0
# the dataviz default diverging pair: blue <-> red through a neutral gray
CMAP = LinearSegmentedColormap.from_list('div', ['#257de0', '#efefef', '#ec4647'][::-1])
NORM = TwoSlopeNorm(vmin=2, vcenter=4, vmax=6)
INK, MUTED = '#111111', '#666666'

plt.rcParams.update({'font.family': 'DejaVu Sans', 'font.size': 10, 'axes.edgecolor': MUTED,
                     'axes.labelcolor': INK, 'xtick.color': MUTED, 'ytick.color': MUTED})
fig, axes = plt.subplots(len(DECKS), 1, figsize=(8.5, 14), gridspec_kw={'hspace': 0.5})
fig.subplots_adjust(top=0.92, bottom=0.12, left=0.13, right=0.96)

for (ax, D) in zip(axes, DECKS):
    nmax = 52 * D - 13                       # stop a quarter deck from the end
    n = np.arange(nmax + 1)
    a = np.arange(4 * D + 1)
    N, A = np.meshgrid(n, a)
    Y = (4 * D - A) / ((52 * D - N) / 52)
    # reachable: aces seen <= cards seen, and aces left <= cards left
    ok = (A <= N) & (4 * D - A <= 52 * D - N)
    Y = np.ma.masked_where(~ok, np.clip(Y, 2, 6))
    mesh = ax.pcolormesh(np.arange(nmax + 2) - 0.5, np.arange(4 * D + 2) - 0.5, Y,
                         cmap=CMAP, norm=NORM, shading='flat', edgecolors='none', rasterized=False)
    for y in LINES:
        xs = np.array([0, nmax + 0.5])
        ys = 4 * D - y * (D - xs / 52)
        ax.plot(xs, ys, color=INK if y == 4 else MUTED, lw=1.6 if y == 4 else 0.9,
                ls='-' if y == 4 else (0, (4, 3)))
        # label inline, a third of the way across, where the lines are well apart
        xl = 0.3 * nmax
        yl = 4 * D - y * (D - xl / 52)
        if 0 <= yl <= 4 * D:
            ax.text(xl, yl, '%g' % y, va='center', ha='center', fontsize=8.5,
                    color=INK if y == 4 else MUTED, fontweight='bold' if y == 4 else 'normal',
                    bbox=dict(boxstyle='round,pad=0.15', fc='white', ec='none', alpha=0.9))
    ax.set_xlim(-0.5, nmax + 0.5)
    ax.set_ylim(-0.5, 4 * D + 0.5)
    ax.set_title('%d deck%s' % (D, '' if D == 1 else 's'), loc='left', fontsize=12, fontweight='bold', color=INK)
    ax.set_xlabel('cards seen (total count)')
    ax.set_ylabel('aces seen\n(ace count)')
    step = {1: 1, 2: 2, 4: 4, 6: 4, 8: 8}[D]
    ax.set_yticks(range(0, 4 * D + 1, step))
    ax.set_xticks(range(0, nmax + 1, 13 if D <= 2 else 52))
    for s in ('top', 'right'):
        ax.spines[s].set_visible(False)

cax = fig.add_axes([0.13, 0.055, 0.83, 0.012])
cb = fig.colorbar(mesh, cax=cax, orientation='horizontal',
                  ticks=[2, 2.5, 3, 3.5, 4, 4.5, 5, 5.5, 6])
cb.set_label('aces per deck remaining (ace density); blue = ace-rich, red = ace-poor\n'
             'dashed lines every 0.5 from 5 down to 0, 4 solid', color=INK)
cb.outline.set_edgecolor(MUTED)
fig.suptitle('Aces per deck remaining, from cards seen and aces seen', fontsize=15, fontweight='bold',
             color=INK, y=0.975)
fig.text(0.5, 0.947, 'Each square is a reachable (cards seen, aces seen); the last quarter deck is not shown.',
         ha='center', fontsize=10, color=MUTED)
for ext in ('svg', 'pdf', 'png'):
    fig.savefig('%s.%s' % (base, ext), dpi=200, facecolor='white')
print('\n'.join('%s.%s' % (base, ext) for ext in ('svg', 'pdf', 'png')))
