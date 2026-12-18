#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# Sage script to compute the optimal blackjack strategy when the player
# tracks two counts: the Hi-Lo (plus-minus) true count x, and a separate
# true count of aces y, in aces per deck remaining (4 in a full deck).
#
# This is count_strategy.sage with the card odds depending on y as well as
# x.  The same rules and assumptions apply:
#    - infinite spliting of pairs.  www/game.js caps a round at 4 hands; that
#      cap is deliberately not modelled
#    - split aces get only one card on each hand, but if that card is another
#      ace, you may re-split (the same rule as www/game.js)
#    - double after split, dealer peeks for blackjack, blackjack pays 3:2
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
# The EVs are worked out as in count_strategy.sage: exact rational functions
# of x on intervals of [XMIN, XMAX], with breakpoints (exact real algebraic
# numbers) where the best play somewhere in the hand changes.  That is done
# separately for each ace count y in a grid (--y), each y in its own
# process, so the strategy is given as the count indexes in x at each y.

from bisect import bisect_right
from fractions import Fraction
import multiprocessing
import os
import sys
import argparse

parser = argparse.ArgumentParser(description='Blackjack strategy and EV as functions of the Hi-Lo true count x '
                                             'and the ace true count y (aces per deck remaining)')
parser.add_argument('--y', default='2,3,4,5,6', metavar='Y1,Y2,...',
                    help='the ace counts y to solve for, comma separated; fractions or decimals allowed '
                         '(default 2,3,4,5,6)')
parser.add_argument('--jobs', type=int, default=os.cpu_count(),
                    help='processes to run in parallel, one y each (default: all CPUs)')
args = parser.parse_args(sys.argv[1:])

def parse_rational(s):
    f = Fraction(s.strip())
    return QQ(f.numerator) / QQ(f.denominator)

YS = sorted(set(parse_rational(s) for s in args.y.split(',')))

R.<x> = QQ[]
K = R.fraction_field()
x = K(x)

XMIN = QQ(-10)
XMAX = QQ(10)

# Every card's odds must stay positive over the whole range of x.
for y0 in YS:
    assert 0 < y0 and 40 + XMIN - 2 * y0 > 0 and 40 - XMAX > 0, 'y = %s is out of range for x in [%s, %s]' % (y0, XMIN, XMAX)

Y = None      # the ace count being solved for; set by solve()

def rank_odds(card):
    if 2 <= card <= 6:
        return (40 - x) / 520
    if 7 <= card <= 9:
        return K(40 / 520)
    if card == 1:
        return K(Y / 52)
    return (40 + x - 2 * Y) / 416   # each of T, J, Q, K

def next_card():
    return [(n, rank_odds(n)) for n in range(1,10)] + [(10, 4 * rank_odds(10))]

# ---------------------------------------------------------------------------
# Piecewise functions of x on [XMIN, XMAX], as in count_strategy.sage
#
# PW(breaks, values): values[i] holds on the interval between breaks[i-1]
# and breaks[i] (XMIN and XMAX at the ends).  Breaks are strictly increasing
# elements of AA or QQ.  Values are elements of K (EVs) or strings (plays).
# Which value holds exactly at a break doesn't matter: the two sides are
# equal there (EVs) or tie (plays).

class PW:
    def __init__(self, breaks, values):
        self.breaks = breaks
        self.values = values

    def at(self, x0):
        return self.values[bisect_right(self.breaks, x0)]

    def value_from(self, lo):
        # the value on the interval starting at lo (XMIN or a break)
        return self.values[0] if lo == XMIN else self.values[bisect_right(self.breaks, lo)]

    def simplified(self):
        breaks = []
        values = [self.values[0]]
        for (b, v) in zip(self.breaks, self.values[1:]):
            if v != values[-1]:
                breaks.append(b)
                values.append(v)
        return PW(breaks, values)

    def __add__(self, other):
        return combine(lambda f, g: f + g, self, other)

    def __mul__(self, scalar):
        return PW(self.breaks, [f * scalar for f in self.values]).simplified()

def as_pw(v):
    return v if isinstance(v, PW) else PW([], [K(v) if not isinstance(v, str) else v])

def merged_breaks(pws):
    breaks = []
    for b in sorted(b for p in pws for b in p.breaks):
        if not breaks or b != breaks[-1]:
            breaks.append(b)
    return breaks

def combine(fn, *pws):
    pws = [as_pw(p) for p in pws]
    breaks = merged_breaks(pws)
    values = [fn(*[p.value_from(lo) for p in pws]) for lo in [XMIN] + breaks]
    return PW(breaks, values).simplified()

RIF256 = RealIntervalField(256)

def rational_between(lo, hi):
    return QQ((RIF256(lo).upper() + RIF256(hi).lower()) / 2)

# ya where a >= b, yb where a < b
def choose(a, b, ya, yb):
    (a, b, ya, yb) = [as_pw(p) for p in (a, b, ya, yb)]
    ends = [XMIN] + merged_breaks([a, b, ya, yb]) + [XMAX]
    breaks = []
    values = []
    for (lo, hi) in zip(ends, ends[1:]):
        d = a.value_from(lo) - b.value_from(lo)
        cuts = []
        if d != 0:
            cuts = sorted(r for r in d.numerator().roots(AA, multiplicities=False) if lo < r < hi)
        sub = [lo] + cuts + [hi]
        for (s_lo, s_hi) in zip(sub, sub[1:]):
            if values:
                breaks.append(s_lo)
            pick = ya if d(rational_between(s_lo, s_hi)) >= 0 else yb
            values.append(pick.value_from(s_lo))
    return PW(breaks, values).simplified()

def pw_max(a, b):
    return choose(a, b, a, b)

# ---------------------------------------------------------------------------
# Dealer odds, given no dealer blackjack (see basic_strategy.sage).  No
# choices are made here, so these are plain rational functions of x.

BUST = -1
BLACKJACK = -2

FINAL_TOTALS = [BUST] + list(range(17,22))

def best_total(total, soft):
    return total + 10 if soft and total + 10 <= 21 else total

@cached_function
def dealer_final_odds(total, soft, h17):
    if total > 21:
        return {BUST: K(1)}
    best = best_total(total, soft)
    is_soft = best != total
    if best > 17 or (best == 17 and not (h17 and is_soft)):
        return {best: K(1)}
    result = {}
    for (card, odds) in next_card():
        for (final_total, p) in dealer_final_odds(total + card, soft or card == 1, h17).items():
            result[final_total] = result.get(final_total, 0) + odds * p
    return result

def is_blackjack(c1, c2):
    return sorted([c1, c2]) == [1, 10]

def dealer_blackjack_odds(dealer_up_card):
    return sum((odds for (card, odds) in next_card() if is_blackjack(dealer_up_card, card)), K(0))

def compute_dealer_odds(dealer_up_card, h17=False):
    dealer_odds = {final_total: K(0) for final_total in FINAL_TOTALS}
    no_blackjack = 1 - dealer_blackjack_odds(dealer_up_card)
    for (dealer_down_card, odds) in next_card():
        if is_blackjack(dealer_up_card, dealer_down_card):
            continue
        odds = odds / no_blackjack
        soft = dealer_up_card == 1 or dealer_down_card == 1
        for (final_total, p) in dealer_final_odds(dealer_up_card + dealer_down_card, soft, h17).items():
            dealer_odds[final_total] += odds * p
    assert sum(dealer_odds.values()) == 1
    return dealer_odds

# ---------------------------------------------------------------------------
# Player EVs, given no dealer blackjack.  Standing and doubling involve no
# later choices, so they're rational functions; hitting and splitting are
# piecewise.  stand_ev_table is filled in by solve() for each y.

stand_ev_table = None

def stand_ev(player_total, odds):
    ev = K(0)
    for (final_total, p) in odds.items():
        if final_total == BUST or final_total < player_total:
            ev += p
        elif final_total > player_total:
            ev -= p
    return ev

def stand_pw(total, soft, up):
    return as_pw(stand_ev_table[up][best_total(total, soft)])

@cached_function
def hit_or_stand_ev(total, soft, up):
    if total > 21:
        return as_pw(-1)
    return pw_max(stand_pw(total, soft, up), hit_ev(total, soft, up))

@cached_function
def hit_ev(total, soft, up):
    ev = as_pw(0)
    for (card, odds) in next_card():
        ev = ev + hit_or_stand_ev(total + card, soft or card == 1, up) * odds
    return ev

@cached_function
def double_ev(total, soft, up):
    ev = K(0)
    for (card, odds) in next_card():
        if total + card > 21:
            ev -= odds
        else:
            ev += odds * stand_ev_table[up][best_total(total + card, soft or card == 1)]
    return as_pw(2 * ev)

@cached_function
def best_ev(total, soft, up):
    # best of stand, hit and double, for a two-card hand
    return pw_max(pw_max(stand_pw(total, soft, up), hit_ev(total, soft, up)), double_ev(total, soft, up))

# Splitting, as in basic_strategy.sage: E = S + q max(2 E, V), where q is
# the odds of drawing the pair's own rank.  2 q < 1 for every x and y in
# range, so the solution is still unique.

def split_hand_ev(c, d, up):
    if c == 1:
        return stand_pw(c + d, True, up)      # split aces: one card only
    return best_ev(c + d, c == 1 or d == 1, up)

@cached_function
def split_ev(c, up):
    q = rank_odds(c)
    S = as_pw(0)
    for (d, odds) in next_card():
        if d == c:
            odds -= q
        S = S + split_hand_ev(c, d, up) * odds
    V = split_hand_ev(c, c, up)
    resplit = S * (1 / (1 - 2 * q))
    no_resplit = S + V * q
    return choose(resplit * 2, V, resplit, no_resplit) * 2

# ---------------------------------------------------------------------------
# Strategy chart, with codes as in www/strategy.js: H, S, D (double, else
# hit), Ds (double, else stand), P (split)

HARD_HANDS = [(t, False) for t in range(5,21)]
SOFT_HANDS = [(t - 10, True) for t in range(13,21)]
UPS = list(range(2,11)) + [1]

def hand_name(hand):
    (total, soft) = hand
    return ('soft ' if soft else 'hard ') + str(best_total(total, soft))

def pair_name(c):
    return 'A,A' if c == 1 else '%d,%d' % (c, c)

def up_name(up):
    return 'A' if up == 1 else str(up)

def strategy_code(hand, up):
    (total, soft) = hand
    stand = stand_pw(total, soft, up)
    hit = hit_ev(total, soft, up)
    hit_or_stand = choose(hit, stand, 'H', 'S')
    double = choose(hit, stand, 'D', 'Ds')
    return choose(double_ev(total, soft, up), pw_max(hit, stand), double, hit_or_stand)

def pair_code(c, up):
    hand = (2 * c, c == 1)
    return choose(split_ev(c, up), best_ev(hand[0], hand[1], up), 'P', strategy_code(hand, up))

ROW_NAMES = [hand_name(hand) for hand in HARD_HANDS + SOFT_HANDS] + [pair_name(c) for c in [1] + list(range(10,1,-1))]

# ---------------------------------------------------------------------------
# Overall expected value of the game, in units of the initial bet (see
# basic_strategy.sage).  The player's cards are dealt by rank, so a pair
# of tens is two of the same rank.

@cached_function
def hand_ev(c1, c2, pair, up):
    if is_blackjack(c1, c2):
        return as_pw(3/2)
    ev = best_ev(c1 + c2, c1 == 1 or c2 == 1, up)
    if pair:
        ev = pw_max(ev, split_ev(c1, up))
    return ev

def game_ev():
    ev = as_pw(0)
    cards = next_card()
    for (up, up_odds) in cards:
        bj = dealer_blackjack_odds(up)
        for (c1, p1) in cards:
            for (c2, p2) in cards:
                both = up_odds * p1 * p2
                # a pair is two cards of the same rank
                pair = (4 if c1 == 10 else 1) * up_odds * rank_odds(c1)^2 if c1 == c2 else K(0)
                if bj != 0:
                    ev = ev + as_pw(both * bj * (0 if is_blackjack(c1, c2) else -1))
                if pair != 0:
                    ev = ev + hand_ev(c1, c2, True, up) * (pair * (1 - bj))
                if both != pair:
                    ev = ev + hand_ev(c1, c2, False, up) * ((both - pair) * (1 - bj))
    return ev

# ---------------------------------------------------------------------------
# Solving for one ace count y.  The results go back to the parent process
# as plain floats and strings.

CACHED = [dealer_final_odds, hit_or_stand_ev, hit_ev, double_ev, best_ev, split_ev, hand_ev]

def pw_floats(pw):
    return ([float(b) for b in pw.breaks], list(pw.values))

def solve(y0):
    global Y, stand_ev_table
    Y = y0
    for f in CACHED:
        f.clear_cache()
    assert sum(odds for (card, odds) in next_card()) == 1

    dealer_odds = {up: compute_dealer_odds(up) for up in range(1,11)}
    stand_ev_table = {up: {t: stand_ev(t, dealer_odds[up]) for t in range(4,22)} for up in range(1,11)}

    cells = [{up: strategy_code(hand, up) for up in UPS} for hand in HARD_HANDS + SOFT_HANDS] + \
            [{up: pair_code(c, up) for up in UPS} for c in [1] + list(range(10,1,-1))]

    overall_ev = game_ev()
    even = [r for (lo, hi, f) in zip([XMIN] + overall_ev.breaks, overall_ev.breaks + [XMAX], overall_ev.values)
            for r in f.numerator().roots(AA, multiplicities=False) if lo <= r <= hi]

    return {
        'cells': [{up: pw_floats(row[up]) for up in UPS} for row in cells],
        'ev': {x0: float(overall_ev.at(x0)(x0)) for x0 in range(XMIN, XMAX + 1)},
        'even': [float(r) for r in even],
    }

# ---------------------------------------------------------------------------
# Solve every y, in parallel, then print.

if __name__ == '__main__':
    jobs = max(1, min(args.jobs, len(YS)))
    print('Solving for y = %s with %d process%s ...' % (', '.join(str(y0) for y0 in YS), jobs, '' if jobs == 1 else 'es'),
          file=sys.stderr)
    if jobs == 1:
        results = [solve(y0) for y0 in YS]
    else:
        with multiprocessing.get_context('fork').Pool(jobs) as pool:
            results = pool.map(solve, YS, chunksize=1)
    by_y = dict(zip(YS, results))

    def play_at(cell, x0):
        (breaks, values) = cell
        return values[bisect_right(breaks, x0)]

    def y_name(y0):
        return 'y=%s' % (y0 if y0 in ZZ else '%.2f' % float(y0))

    print('Hi-Lo true count x, from %s to %s; ace true count y (aces per deck remaining) = %s'
          % (XMIN, XMAX, ', '.join(str(y0) for y0 in YS)))

    # The chart at x = 0 for the ace count nearest the full deck's 4.
    y_ref = min(YS, key=lambda y0: abs(y0 - 4))
    print()
    print('Strategy at x = 0, y = %s (* = the play changes somewhere in range, at any y)' % y_ref)
    print('%-9s' % '' + ''.join('%6s' % up_name(up) for up in UPS))
    for (i, name) in enumerate(ROW_NAMES):
        line = '%-9s' % name
        for up in UPS:
            changes = any(by_y[y0]['cells'][i][up][0] for y0 in YS) or \
                      len(set(play_at(by_y[y0]['cells'][i][up], 0) for y0 in YS)) > 1
            line += '%6s' % (play_at(by_y[y_ref]['cells'][i][up], 0) + ('*' if changes else ''))
        print(line)

    # Count indexes: for each cell, each change of play (left|right as x
    # rises) gets a row with the x where it happens at each y.  A blank
    # means that change doesn't happen for x in range at that y.  The play
    # below the first index at each y is listed too, so that cells whose
    # play at XMIN depends on y are visible.
    COLW = int(14)      # a Python int, for %*s
    print()
    print('Count indexes: the true count x where the play changes (left play below, right play above), at each y')
    print('%-24s' % '' + ''.join('%*s' % (COLW, y_name(y0)) for y0 in YS))
    for (i, name) in enumerate(ROW_NAMES):
        for up in UPS:
            per_y = {y0: by_y[y0]['cells'][i][up] for y0 in YS}
            if not any(breaks for (breaks, values) in per_y.values()) and \
               len(set(values[0] for (breaks, values) in per_y.values())) == 1:
                continue
            label = '  %-8s vs %-2s' % (name, up_name(up))
            if len(set(values[0] for (breaks, values) in per_y.values())) > 1:
                print('%-18s%6s' % (label, 'x=%d' % XMIN) +
                      ''.join('%*s' % (COLW, per_y[y0][1][0]) for y0 in YS))
                label = ''
            transitions = []
            for y0 in YS:
                (breaks, values) = per_y[y0]
                for (a, b) in zip(values, values[1:]):
                    if (a, b) not in transitions:
                        transitions.append((a, b))
            for (a, b) in transitions:
                line = '%-18s%6s' % (label, '%s|%s' % (a, b))
                label = ''
                for y0 in YS:
                    (breaks, values) = per_y[y0]
                    xs = [bk for (bk, v0, v1) in zip(breaks, values, values[1:]) if (v0, v1) == (a, b)]
                    line += '%*s' % (COLW, ','.join('%+.2f' % xb for xb in xs))
                print(line)

    print()
    print('Overall expected value of the game, % of the initial bet')
    print('%-10s' % '' + ''.join('%*s' % (COLW, y_name(y0)) for y0 in YS))
    for x0 in range(XMIN, XMAX + 1):
        print('  x = %+3d ' % x0 + ''.join('%*s' % (COLW, '%+.4f%%' % (100 * by_y[y0]['ev'][x0])) for y0 in YS))
    print('break even' + ''.join('%*s' % (COLW, ','.join('x=%+.2f' % r for r in by_y[y0]['even']) or 'none') for y0 in YS))
