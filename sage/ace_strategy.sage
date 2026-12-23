#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# Sage script to compute the optimal blackjack strategy when the player
# tracks two counts: the Hi-Lo (plus-minus) true count x, and a separate
# true count of aces y, in aces per deck remaining (4 in a full deck).
# Exact in both x and y.
#
# The same rules and assumptions as count_strategy.sage:
#    - infinite spliting of pairs.  www/game.js caps a round at 4 hands; that
#      cap is deliberately not modelled
#    - split aces get only one card on each hand, but if that card is another
#      ace, you may re-split (the same rule as www/game.js)
#    - dealer stands on soft 17 (S17), or hits it with --h17 (H17); every
#      output file is named for the rule, e.g. ace_strategy_H17.sobj
#    - double after split, dealer peeks for blackjack, blackjack pays 3:2
#    - late surrender: after the peek the first two cards may be given up for
#      half the bet, but not after a split.  The chart code is X with the best
#      other play after it (Xh, Xs, Xp), and the EV is found both with and
#      without surrender, so one solution serves for both games; --no-surrender
#      leaves surrender out of the report
#    - infinite deck: every card is drawn with the probabilities in next_card(),
#      which stay the same for the whole round
#
# The count model.  As in count_strategy.sage, a deck of the remaining cards
# holds 20 + x/2 high cards (T, J, Q, K, A) and 20 - x/2 low cards (2-6),
# with the 12 neutral cards (7-9) undisturbed.  Of the high cards, y are
# aces, so 20 + x/2 - y are tens, spread evenly over the 4 ten ranks:
#
#    each low rank (2-6):         (4 - x/10) / 52
#    each neutral rank (7-9):      4 / 52
#    each ten rank (T-K):         (5 + x/8 - y/4) / 52
#    ace:                          y / 52
#
# With y = 4 + x/10 (the aces holding their share of the high cards) this is
# count_strategy.sage; at x = 0, y = 4 it is the full deck and
# basic_strategy.sage.  At y = 4 and x > 0 the deck is ace-poor for its
# count: the extra high cards are all tens.
#
# The EVs are exact piecewise rational functions of x and y, and the plays
# divide the (x, y) rectangle into regions bounded by algebraic curves (not
# straight lines: the card odds are linear, but an EV multiplies them along
# every sequence of draws, so the boundary polynomials reach degree 19 in x
# and 25 in y).  ace_exact_core.sage does the computation at one sample y0
# at a time: see the explanation there.
#
# Two ways to cover [YMIN, YMAX]:
#
#    default     the certified decomposition: each run's cell (L, U) is
#                found from the discriminants, edge roots and resultants of
#                everything the run met, and the rest of the range is solved
#                by further runs, in parallel, checkpointed (--resume).
#                Exact, but slow: the breaks of the intermediate EVs (hit
#                on hard 5 against a 10, say) cross each other very often,
#                so the cells are narrow, around 0.002 to 0.006 in y, and
#                each needs a run (about 100 s) and new resultants.  Meant
#                for a long run on a big machine.
#    --samples N runs at N evenly spaced y and takes each solution to hold
#                over its 1/N of the range: every boundary curve is still
#                exact, but a change of structure is placed at a slice edge.
#                N = 200 takes about an hour on 8 threads.
#
# The solution is saved (--save) for ace_diagram.sage to draw, and printed:
#
#    - the strategy chart at x = 0, y = 4
#    - for every chart cell whose play changes: the count index x at each
#      integer y, and the y-ranges over which each boundary curve holds
#    - the overall EV on a grid of (x, y), and the break-even count x at
#      those y
#    - insurance: the odds that the dealer's hole card is a ten under an
#      ace, the EV of the insurance bet, its count index x = 2y - 16/3 (a
#      straight line: insurance is decided by one card, so its EV is linear
#      in the card odds), and the overall EV and break-even count when
#      insurance is taken whenever it pays.  Insurance doesn't change the
#      playing strategy: the plays are only made when the dealer doesn't
#      have blackjack, and then the insurance bet is already lost.
#      Surrender doesn't change insurance either: it is late, so it too is
#      only on offer once the insurance bet is lost.  What does move is
#      where insurance, surrender, or both put the player ahead.

import os
import sys
import time
import argparse
import multiprocessing

parser = argparse.ArgumentParser(description='Blackjack strategy and EV, exact in the Hi-Lo true count x '
                                             'and the ace true count y (aces per deck remaining)')
parser.add_argument('--ymin', default='2', help='least ace count y (default 2)')
parser.add_argument('--ymax', default='6', help='greatest ace count y (default 6)')
parser.add_argument('--jobs', type=int, default=os.cpu_count(), help='processes (default: all CPUs)')
parser.add_argument('--h17', action='store_true', help='the dealer hits soft 17 (default: stands, S17)')
parser.add_argument('--save', help='file for the solution (default ace_strategy_S17.sobj, or _H17 with --h17)')
parser.add_argument('--state',
                    help='checkpoint file, written after each batch of runs (default ace_strategy_S17.state.sobj, or _H17)')
parser.add_argument('--resume', action='store_true', help='carry on from the checkpoint file')
parser.add_argument('--report-only', action='store_true',
                    help='print the report from the saved solution: the --save file if given, else every '
                         'ace_strategy_<rule>*.sobj, joined; its y-range replaces --ymin and --ymax')
parser.add_argument('--no-report', action='store_true', help='solve and save only')
parser.add_argument('--samples', type=int, metavar='N',
                    help='instead of the certified decomposition, solve exactly at N evenly spaced y and take each '
                         'solution to hold over its 1/N of the y-range (see "Sampled mode" below)')
parser.add_argument('--no-surrender', action='store_true',
                    help='report the game without late surrender (the solution holds both)')
parser.add_argument('--partial', action='store_true',
                    help='print the report from the cells finished so far (in the checkpoint file), and save them '
                         'as a partial solution for ace_diagram.sage; y-ranges not yet solved show as ?')
args = parser.parse_args(sys.argv[1:])
H17 = args.h17                     # read by ace_exact_core.sage as it loads
RULE = 'H17' if H17 else 'S17'
SAVE_GIVEN = args.save is not None
args.save = args.save or 'ace_strategy_%s.sobj' % RULE
args.state = args.state or 'ace_strategy_%s.state.sobj' % RULE

load(os.path.join(os.path.dirname(os.path.abspath(sys.argv[0])), 'ace_exact_core.sage'))

YMIN = QQ(args.ymin)
YMAX = QQ(args.ymax)
for yy in (YMIN, YMAX):
    assert 0 <= yy and 40 + XMIN - 2 * yy > 0, 'y = %s makes some card odds negative for x in [%s, %s]' % (yy, XMIN, XMAX)

def save_atomic(obj, path):
    # save to a temporary file and rename it into place, so an interrupted
    # save (they take minutes for a big state) never leaves a broken file
    tmp = path[:-len('.sobj')] + '.tmp.sobj' if path.endswith('.sobj') else path + '.tmp.sobj'
    save(obj, tmp)
    os.replace(tmp, path if path.endswith('.sobj') else path + '.sobj')

def log(*a):
    print(time.strftime('%H:%M:%S'), *a, file=sys.stderr, flush=True)

# ---------------------------------------------------------------------------
# Workers

def sample_in(a, b):
    return ybetween(a, b)

def w_solve(interval):
    (a, b) = interval
    y0 = sample_in(a, b)
    out = solve_at(y0)
    out['interval'] = interval
    return out

def w_single(f):
    return (f, single_criticals(f))

def w_pair(key):
    return (key, pair_criticals(key))

# ---------------------------------------------------------------------------
# Certifying a run: the cell around y0 where it holds

def certify(r, SC, PC):
    (ylo, yhi) = r['interval']
    y0 = r['y0']
    (L, U) = (ylo, yhi)
    why = {'L': 'end', 'U': 'end'}
    tmin = set(r['touch_min'])
    tmax = set(r['touch_max'])

    def consider(z, reason):
        nonlocal L, U
        if ylt(L, z) and ylt(z, y0):
            (L, why['L']) = (z, reason)
        elif ylt(y0, z) and ylt(z, U):
            (U, why['U']) = (z, reason)

    for f in r['singles']:
        for (kind, z, rel) in SC[f] or []:
            if (kind == 'disc' and rel) or (kind == 'xmin' and f in tmin) or (kind == 'xmax' and f in tmax):
                consider(z, kind)
    for g in r['ypolys']:
        for z in roots_in_range(as_ry(g)):
            consider(z, 'ypoly')

    return (L, U, why, candidates(r, SC, PC, L, U))

def candidates(r, SC, PC, L, U):
    # the resultant roots in (L, U) where a pair of the run might cross,
    # each with the pairs that give it, nearest to y0 first on each side.
    # One root is often shared by many pairs: they are grouped by object so
    # each is placed once.
    y0 = r['y0']
    groups = {}
    for (p, x0, f) in r['pairs']:
        if SC[f] is None:
            continue
        for z in PC[pair_key(p, f)]:
            groups.setdefault(id(z), (z, []))[1].append((p, x0, f))
    below = []
    above = []
    for (z, prs) in groups.values():
        if ylt(L, z) and ylt(z, y0):
            below.append((z, prs))
        elif ylt(y0, z) and ylt(z, U):
            above.append((z, prs))
    k = ylt_key()
    below.sort(key=lambda e: k(e[0]), reverse=True)
    above.sort(key=lambda e: k(e[0]))
    return (below, above)

def w_verify(job):
    # the nearest crossing below and above y0 that really happens
    (y0, L, U, why, below, above) = job
    checked = 0
    for (z, prs) in below:
        if not ylt(L, z):
            break
        checked += 1
        if any(meets_section(p, y0, x0, f, z) for (p, x0, f) in prs):
            (L, why['L']) = (z, 'cross')
            break
    for (z, prs) in above:
        if not ylt(z, U):
            break
        checked += 1
        if any(meets_section(p, y0, x0, f, z) for (p, x0, f) in prs):
            (U, why['U']) = (z, 'cross')
            break
    return (L, U, why, checked)

# ---------------------------------------------------------------------------
# Solving

def solve_all():
    if args.resume and os.path.exists(args.state):
        state = load(args.state)
        log('resuming: %d cells done, %d intervals pending' % (len(state['cells']), len(state['pending'])))
    else:
        n = max(1, args.jobs)
        ends = [YMIN + (YMAX - YMIN) * i / n for i in range(n + 1)]
        state = {'cells': [], 'pending': list(zip(ends, ends[1:])), 'SC': {}, 'PC': {}}
    (SC, PC) = (state['SC'], state['PC'])
    # caches from before critical values were Crits
    for f in SC:
        if SC[f]:
            SC[f] = [(k, from_aa(z) if not isinstance(z, Crit) else z, rel) for (k, z, rel) in SC[f]]
    for key in PC:
        PC[key] = [from_aa(z) if not isinstance(z, Crit) else z for z in PC[key]]
    ctx = multiprocessing.get_context('fork')
    batch = 0
    with ctx.Pool(args.jobs) as pool:
        while state['pending']:
            batch += 1
            todo = state['pending']
            if state.get('results'):
                # runs done before an interruption, not yet certified
                results = state['results']
                log('batch %d: %d runs from the checkpoint' % (batch, len(results)))
            else:
                t0 = time.time()
                results = pool.map(w_solve, todo, chunksize=1)
                log('batch %d: %d runs in %.0fs (run times %s)' % (batch, len(todo), time.time() - t0,
                    ', '.join('%.0f+%.0f' % r['time'] for r in results)))
                state['results'] = results
                save_atomic(state, args.state)

            t0 = time.time()
            need_s = set(f for r in results for f in r['singles'] if f not in SC)
            t1 = time.time()
            for (i, (f, c)) in enumerate(pool.imap_unordered(w_single, sorted(need_s, key=lambda f: -f.degree()), chunksize=4)):
                SC[f] = c
                if time.time() - t1 > 600:
                    log('    %d of %d polynomials' % (i + 1, len(need_s)))
                    save_atomic(state, args.state)
                    t1 = time.time()
            # a pair with a polynomial that has no zero in the box can't cross
            need_p = set(pair_key(p, f) for r in results for (p, x0, f) in r['pairs']
                         if SC[f] is not None) - set(PC)
            t1 = time.time()
            for (i, (k, c)) in enumerate(pool.imap_unordered(w_pair, sorted(need_p, key=lambda k: -(k[0].degree() + k[1].degree())), chunksize=8)):
                PC[k] = c
                if time.time() - t1 > 600:
                    log('    %d of %d pairs' % (i + 1, len(need_p)))
                    save_atomic(state, args.state)
                    t1 = time.time()
            log('  criticals for %d new polynomials and %d new pairs in %.0fs' % (len(need_s), len(need_p), time.time() - t0))

            save_atomic(state, args.state)
            t0 = time.time()
            jobs = []
            for r in results:
                (L, U, why, (below, above)) = certify(r, SC, PC)
                jobs.append((r['y0'], L, U, why, below, above))
            verified = pool.map(w_verify, jobs, chunksize=1)
            log('  crossings verified in %.0fs' % (time.time() - t0))
            pending = []
            for (r, (L, U, why, checked)) in zip(results, verified):
                (ylo, yhi) = r['interval']
                log('  y0 = %.6f: cell (%.6f, %.6f) [%s, %s], %d crossings checked'
                    % (float(r['y0']), float(L), float(U), why['L'], why['U'], checked))
                cell = dict(r)
                for k in ('singles', 'pairs', 'touch_min', 'touch_max', 'ypolys', 'interval'):
                    del cell[k]
                cell['L'] = L
                cell['U'] = U
                cell['why'] = why
                state['cells'].append(cell)
                if ylt(ylo, L):
                    pending.append((ylo, L))
                if ylt(U, yhi):
                    pending.append((U, yhi))
            state['pending'] = pending
            state['results'] = None
            save_atomic(state, args.state)
            done = sum(float(c['U']) - float(c['L']) for c in state['cells'])
            log('  %d cells, %.4f of %.4f of the y-range done, %d intervals pending'
                % (len(state['cells']), done, float(YMAX - YMIN), len(pending)))
    cells = sorted(state['cells'], key=lambda c: ylt_key()(c['L']))
    for (c1, c2) in zip(cells, cells[1:]):
        assert yeq(c1['U'], c2['L']), \
            'gap or overlap between cells at %s, %s' % (c1['U'], c2['L'])
    assert cells[0]['L'] == YMIN and cells[-1]['U'] == YMAX
    solution = {'YMIN': YMIN, 'YMAX': YMAX, 'XMIN': XMIN, 'XMAX': XMAX, 'Q': Q,
                'h17': H17, 'ROW_NAMES': ROW_NAMES, 'UPS': UPS, 'cells': cells}
    save_atomic(solution, args.save)
    log('saved %d cells to %s' % (len(cells), args.save))
    return solution

# ---------------------------------------------------------------------------
# Sampled mode (--samples N).  The certified decomposition is slow: the
# crossings of every pair of breaks of every intermediate EV cut the y-range
# into very many cells, each needing a run and resultants.  Sampled mode
# runs the same exact computation at N values of y, the centre of each of
# N equal slices of [YMIN, YMAX], and takes each run's solution to hold
# over its slice.  Every boundary is still an exact algebraic curve, every
# play and EV exact at the samples; what is assumed is that nothing about
# the solution changes and changes back within one slice, and where a
# boundary curve switches from one polynomial to another, the switch is
# placed at the edge of a slice rather than at the exact crossing.

def w_solve_slice(interval):
    (a, b) = interval
    out = solve_at(ybetween(a, b))
    for k in ('singles', 'pairs', 'touch_min', 'touch_max', 'ypolys'):
        del out[k]
    (out['L'], out['U']) = (a, b)
    out['why'] = {'L': 'slice', 'U': 'slice'}
    return out

def solve_sampled(n):
    path = args.state.replace('.sobj', '') + '.sampled.sobj'
    done = load(path) if args.resume and os.path.exists(path) else []
    have = set((c['L'], c['U']) for c in done)
    ends = [YMIN + (YMAX - YMIN) * i / n for i in range(n + 1)]
    todo = [iv for iv in zip(ends, ends[1:]) if iv not in have]
    log('sampled mode: %d slices, %d to do' % (n, len(todo)))
    t0 = time.time()
    t_save = time.time()
    with multiprocessing.get_context('fork').Pool(args.jobs) as pool:
        for (i, c) in enumerate(pool.imap_unordered(w_solve_slice, todo, chunksize=1)):
            done.append(c)
            if time.time() - t_save > 600:
                save_atomic(done, path)
                t_save = time.time()
                log('  %d of %d slices, %.0fs' % (i + 1, len(todo), time.time() - t0))
    save_atomic(done, path)
    cells = sorted(done, key=lambda c: c['L'])
    solution = {'YMIN': YMIN, 'YMAX': YMAX, 'XMIN': XMIN, 'XMAX': XMAX, 'Q': Q, 'sampled': n,
                'h17': H17, 'ROW_NAMES': ROW_NAMES, 'UPS': UPS, 'cells': cells}
    save_atomic(solution, args.save)
    os.remove(path)            # the checkpoint: the same cells, now saved in the solution
    log('saved %d slices to %s in %.0fs' % (len(cells), args.save, time.time() - t0))
    return solution

# ---------------------------------------------------------------------------
# Reading the solution

def cell_at(solution, y1):
    # the cell holding y1, or None in a partial solution that lacks it
    for c in solution['cells']:
        if not ylt(y1, c['L']) and not ylt(c['U'], y1):
            return c
    return None

def track_or_hold(p, y0, x0, y1):
    # 300-bit tracking for a curve the double-precision tracker lost.  A
    # boundary can end inside its slice, at a fold where two roots meet and
    # turn complex (7,7 vs 8 at y ~ 0.4416 under H17); then its x is held at
    # the last point reached, as in ace_diagram.sage.
    (yv, xv, target) = (RF(y0), RF(x0), RF(yrf(y1)))
    h = (target - yv) / 16
    while yv != target:
        yn = yv + h
        if (h > 0 and yn > target) or (h < 0 and yn < target):
            yn = target
        rs = sorted(x_roots(p, yn), key=lambda z: abs(z - CF(xv)))
        d1 = abs(rs[0] - CF(xv))
        d2 = abs(rs[1] - CF(xv)) if len(rs) > 1 else RF(1e30)
        if d1 < d2 / 4:
            (yv, xv) = (yn, rs[0].real())
            h *= 1.5
        else:
            h /= 2
            if abs(h) < RF(1e-9):
                break
    return xv

def breaks_at(packed, y0, y1):
    # the x of each break of a packed PW at y = y1
    # double precision is plenty for printing; 300 bits if that loses track
    out = []
    for (p, x0) in packed[0]:
        xv = np_track(p, y0, x0, float(y1))
        out.append(RF(xv) if xv is not None else track_or_hold(p, y0, x0, y1))
    return out

def play_pieces(packed, y0, y1):
    # [(play, x_from, x_to)] at y = y1
    xs = [RF(XMIN)] + breaks_at(packed, y0, y1) + [RF(XMAX)]
    return [(v, xs[i], xs[i + 1]) for (i, v) in enumerate(packed[1])]

EV_BREAKS = {}         # (y0 of the slice, part, y) -> its breaks there, in order

def ev_at(solution, x1, y1, surrender):
    c = cell_at(solution, y1)
    if c is None:
        return None
    total = 0
    for part in ('ev', 'sur_gain') if surrender else ('ev',):
        key = (c['y0'], part, y1)
        if key not in EV_BREAKS:
            EV_BREAKS[key] = breaks_at(c[part], c['y0'], y1)
        xs = EV_BREAKS[key]
        total += c[part][1][sum(1 for xb in xs if xb < x1)](x1, y1)
    return total / solution['Q'](x1, y1)

# the games the EVs are printed for: (with surrender?, words for the headings)
GAMES = [(False, '')] if args.no_surrender else [(True, ' with surrender'), (False, ' without surrender')]

def break_evens(solution, surrender, yy):
    # the counts where the overall EV changes sign, with the sign after each
    c = cell_at(solution, yy)
    if c is None:
        return None
    pcs = play_pieces(c['ev_sur_sign' if surrender else 'ev_sign'], c['y0'], yy)
    return [(p1[2], p2[0]) for (p1, p2) in zip(pcs, pcs[1:])]

def report(solution):
    names = solution['ROW_NAMES']
    cells = solution['cells']
    YS = [QQ(v) for v in srange(ceil(YMIN), floor(YMAX) + 1)]
    COLW = int(14)

    assert solution.get('h17', False) == H17, 'the solution is for the other soft-17 rule (--h17)'
    if args.no_surrender:
        cells = [dict(c, cells=[[without_surrender(p) for p in row] for row in c['cells']]) for c in cells]
        solution = dict(solution, cells=cells)
    print('Dealer %s soft 17 (%s), %s surrender.' % ('hits' if H17 else 'stands on', RULE,
                                                    'no' if args.no_surrender else 'late'))
    print('Hi-Lo true count x in [%s, %s], ace true count y (aces per deck remaining) in [%s, %s]'
          % (XMIN, XMAX, YMIN, YMAX))
    if solution.get('sampled'):
        widths = sorted(set(c['U'] - c['L'] for c in cells))
        print('SAMPLED: solved exactly at %d values of y, each taken to hold over its slice of the y-range (%s wide).'
              % (len(cells), ' or '.join('%g' % float(w) for w in widths)))
    else:
        print('The y-range divides into %d cells, over each of which every EV is one exact piecewise rational function.'
              % len(cells))
    gaps = []
    edge = YMIN
    for c in cells:
        if ylt(edge, c['L']):
            gaps.append((edge, c['L']))
        edge = c['U']
    if ylt(edge, YMAX):
        gaps.append((edge, YMAX))
    if gaps:
        print('PARTIAL SOLUTION: not yet solved for y in %s'
              % ', '.join('(%.4f, %.4f)' % (float(a), float(b)) for (a, b) in gaps))

    def changes(i, j):
        first = None
        for c in cells:
            (brs, vals) = c['cells'][i][j]
            if brs:
                return True
            if first is None:
                first = vals[0]
            elif vals[0] != first:
                return True
        return False

    y_ref = QQ(4) if YMIN <= 4 <= YMAX else YS[len(YS) // 2]
    c_ref = cell_at(solution, y_ref)
    if c_ref is None:
        c_ref = min(cells, key=lambda c: abs(c['y0'] - y_ref))
        y_ref = c_ref['y0']
    print()
    print('Strategy at x = 0, y = %s (* = the play changes somewhere in the (x, y) rectangle)' % y_ref)
    if not args.no_surrender:
        print('Xh, Xs, Xp = surrender, else hit, stand, split')
    print('%-9s' % '' + ''.join('%6s' % up_name(up) for up in UPS))
    for (i, name) in enumerate(names):
        line = '%-9s' % name
        for (j, up) in enumerate(UPS):
            play = [v for (v, a, b) in play_pieces(c_ref['cells'][i][j], c_ref['y0'], y_ref) if a <= 0 <= b][0]
            line += '%6s' % (play + ('*' if changes(i, j) else ''))
        print(line)

    # Count indexes at the integer y, from the exact curves
    print()
    print('Count indexes: the true count x where the play changes (left play below, right play above), at each y')
    print('%-24s' % '' + ''.join('%*s' % (COLW, 'y=%s' % yy) for yy in YS))
    for (i, name) in enumerate(names):
        for (j, up) in enumerate(UPS):
            if not changes(i, j):
                continue
            per_y = {}
            for yy in YS:
                c = cell_at(solution, yy)
                per_y[yy] = [('?', RF(XMIN), RF(XMAX))] if c is None else play_pieces(c['cells'][i][j], c['y0'], yy)
            label = '  %-8s vs %-2s' % (name, up_name(up))
            firsts = set(pcs[0][0] for pcs in per_y.values())
            if len(firsts) > 1:
                print('%-18s%6s' % (label, 'x=%d' % XMIN) + ''.join('%*s' % (COLW, per_y[yy][0][0]) for yy in YS))
                label = ''
            transitions = []
            for yy in YS:
                pcs = per_y[yy]
                for (a, b) in zip(pcs, pcs[1:]):
                    if (a[0], b[0]) not in transitions:
                        transitions.append((a[0], b[0]))
            for (a, b) in transitions:
                line = '%-18s%6s' % (label, '%s|%s' % (a, b))
                label = ''
                for yy in YS:
                    pcs = per_y[yy]
                    xs = [p1[2] for (p1, p2) in zip(pcs, pcs[1:]) if (p1[0], p2[0]) == (a, b)]
                    line += '%*s' % (COLW, ','.join('%+.2f' % float(xb) for xb in xs))
                print(line)

    # Boundary curves: for each chart cell, the y-ranges over which the
    # plays and the polynomials of the curves between them stay the same
    print()
    print('Boundary curves: for each chart cell whose play changes, the y-ranges over which it keeps the same')
    print('plays and the same boundary polynomials; each boundary is a curve x = r(y), a root of a polynomial')
    print('p(x, y) (degrees in x and y given), shown by its x at the ends of the range.')
    for (i, name) in enumerate(names):
        for (j, up) in enumerate(UPS):
            if not changes(i, j):
                continue
            print('  %s vs %s' % (name, up_name(up)))
            runs = []
            for c in cells:
                (brs, vals) = c['cells'][i][j]
                sig = (tuple(p for (p, x0) in brs), tuple(vals))
                if runs and runs[-1][0] == sig and yeq(runs[-1][2]['U'], c['L']):
                    runs[-1][2] = c
                else:
                    runs.append([sig, c, c])
            for (sig, c1, c2) in runs:
                (polys, vals) = sig
                desc = vals[0]
                if polys:
                    lo_x = breaks_at(c1['cells'][i][j], c1['y0'], c1['L'])
                    hi_x = breaks_at(c2['cells'][i][j], c2['y0'], c2['U'])
                    for (k, p) in enumerate(polys):
                        desc += '  < [deg %d,%d: %+.3f..%+.3f] <  %s' % (p.degree(x), p.degree(y), float(lo_x[k]),
                                                                       float(hi_x[k]), vals[k + 1])
                print('      y in (%.4f, %.4f)  %s' % (float(c1['L']), float(c2['U']), desc))

    for (surrender, words) in GAMES:
        print()
        print('Overall expected value of the game%s, %% of the initial bet' % words)
        ev_table(solution, YS, COLW, lambda x1, yy: ev_at(solution, x1, yy, surrender),
                 lambda yy: break_evens(solution, surrender, yy))

def ev_table(solution, YS, COLW, ev, evens):
    print('%-10s' % '' + ''.join('%*s' % (COLW, 'y=%s' % yy) for yy in YS))
    for x1 in range(XMIN, XMAX + 1):
        evs = [ev(QQ(x1), yy) for yy in YS]
        print('  x = %+3d ' % x1 + ''.join('%*s' % (COLW, '?' if e is None else '%+.4f%%' % float(100 * e))
                                           for e in evs))
    line = 'break even'
    for yy in YS:
        xs = evens(yy)
        line += '%*s' % (COLW, '?') if xs is None else \
                ' %*s' % (int(COLW - 1), ','.join('x=%+.2f' % float(xb) for (xb, sign) in xs) or 'none')
    print(line)

# ---------------------------------------------------------------------------
# Insurance.  With an ace up the dealer offers insurance, a side bet of half
# the main bet that pays 2:1 if the hole card is a ten.  In the infinite-deck
# model the hole card is drawn with the odds of next_card(), so
#
#    P(ten)        = 4 * (40 + x - 2y)/416 = (40 + x - 2y)/104
#    EV(insurance) = 3 P(ten) - 1          = (16 + 3x - 6y)/104   per unit insured
#
# and insurance pays when x > 2y - 16/3 (at y = 4, x > 8/3: the familiar
# Hi-Lo insurance index of +3).  Even money on a player blackjack is the same
# bet, and the same decision.  Taken (for half the bet) whenever it pays, it
# adds (y/52) * (1/2) * max(0, EV(insurance)) to the overall EV.

P_TEN = (40 + x - 2 * y) / 104
EV_INS = 3 * P_TEN - 1
INS_GAIN = (y / 52) * (1 / 2) * EV_INS     # where EV_INS > 0

def ins_index(yy):
    return 2 * yy - QQ(16) / 3

def ev_with_ins(solution, x1, y1, surrender):
    e = ev_at(solution, x1, y1, surrender)
    if e is None:
        return None
    return e + max(0, INS_GAIN(x=x1, y=y1))

def insurance_report(solution):
    YS = [QQ(v) for v in srange(ceil(YMIN), floor(YMAX) + 1)]
    COLW = int(14)
    print()
    print('Insurance (dealer shows an ace; a side bet of half the main bet, paying 2:1 on a ten in the hole)')
    print('    P(ten in the hole) = (40 + x - 2y)/104,  EV of insurance = (16 + 3x - 6y)/104 per unit insured')
    print('    take insurance (and even money) when x > 2y - 16/3: a straight line in (x, y)')
    print()
    print('P(ten in the hole) / EV of the insurance bet, %')
    print('%-10s' % '' + ''.join('%*s' % (COLW, 'y=%s' % yy) for yy in YS))
    for x1 in range(XMIN, XMAX + 1, 2):
        print('  x = %+3d ' % x1 + ''.join('%*s' % (COLW, '%.1f/%+.1f' % (float(100 * P_TEN(x=x1, y=yy)),
                                                                       float(100 * EV_INS(x=x1, y=yy))))
                                           for yy in YS))
    print('index     ' + ''.join('%*s' % (COLW, 'x>%+.2f' % float(ins_index(yy))) for yy in YS))

    # break even: insurance adds nothing below its index, so a break-even
    # count below the index stays; one above it moves down, found by
    # bisection between the index and the old break-even count.  (Only a
    # count where the player gets ahead can move; the player falls behind
    # again as x rises only at low x and high y, below the index.)
    def evens_with_ins(surrender, yy):
        xs = break_evens(solution, surrender, yy)
        if xs is None:
            return None
        out = []
        for (xb, sign) in xs:
            if xb > ins_index(yy):
                assert sign == '+'
                # bisect ev_with_ins on (index, xb)
                (lo, hi) = (RF(ins_index(yy)), RF(xb))
                for _ in range(50):
                    mid = (lo + hi) / 2
                    if ev_with_ins(solution, mid, yy, surrender) < 0:
                        lo = mid
                    else:
                        hi = mid
                xb = hi
            out.append((xb, sign))
        return out

    evens = {}
    for (surrender, words) in GAMES:
        print()
        print('Overall expected value of the game%s and insurance taken whenever it pays, %% of the initial bet'
              % (words or ' with no surrender'))
        evens[surrender] = {yy: evens_with_ins(surrender, yy) for yy in YS}
        ev_table(solution, YS, COLW, lambda x1, yy: ev_with_ins(solution, x1, yy, surrender), evens[surrender].get)

    if not args.no_surrender:
        print()
        print('Break-even counts together: what surrender and insurance do to the betting decision')
        print('%-24s' % '' + ''.join('%*s' % (COLW, 'y=%s' % yy) for yy in YS))
        for (words, f) in [('neither', lambda yy: break_evens(solution, False, yy)),
                           ('insurance', lambda yy: evens[False][yy]),
                           ('surrender', lambda yy: break_evens(solution, True, yy)),
                           ('surrender and insurance', lambda yy: evens[True][yy])]:
            print('%-24s' % words + ''.join('%*s' % (COLW, '?' if f(yy) is None else
                                                     ','.join('%+.2f' % float(xb) for (xb, sign) in f(yy)) or 'none')
                                            for yy in YS))

if __name__ == '__main__':
    if args.partial:
        state = load(args.state)
        solution = {'YMIN': YMIN, 'YMAX': YMAX, 'XMIN': XMIN, 'XMAX': XMAX, 'Q': Q, 'partial': True,
                    'h17': H17, 'ROW_NAMES': ROW_NAMES, 'UPS': UPS, 'cells': sorted(state['cells'], key=lambda c: ylt_key()(c['L']))}
        save_atomic(solution, args.save)
    elif args.report_only:
        solution = load_solution([args.save] if SAVE_GIVEN else solution_files(RULE), ev_ys=range(101))   # the report's y are whole
        (YMIN, YMAX) = (solution['YMIN'], solution['YMAX'])
    elif args.samples:
        solution = solve_sampled(args.samples)
    else:
        solution = solve_all()
    if not args.no_report:
        report(solution)
        insurance_report(solution)
