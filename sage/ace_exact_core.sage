# -*- mode: python -*-
#
# Core of ace_strategy.sage: the blackjack EVs as exact piecewise rational
# functions of the Hi-Lo true count x and the ace true count y.
#
# Loaded (not run) by ace_strategy.sage.  See that file for the card model.
#
# How the plane is divided.  The EVs are rational functions in
# K = QQ(x, y).  Choosing the best play compares two of them, and the
# boundary between the choices is a curve d(x, y) = 0, generally of high
# degree, not a line.  The pieces are kept as a cylindrical decomposition
# with y outermost: the y-range is cut into intervals, and over each
# interval every function is a PW in x whose breaks are sections, "the
# k-th real root in x of the irreducible polynomial p(x, y)", which are
# continuous functions of y that never meet over the interval.
#
# solve_at(y0) runs the computation exactly as in count_strategy.sage, but
# at one rational sample y0: the EVs are kept as polynomials in x and y
# (see the scaling note at NOBJ), and every decision (the sign of a
# difference d on a piece, the order of two breaks) is made by evaluating at
# y0.  Those decisions are the same for every y until one of these happens:
#
#    - two roots of a boundary polynomial f merge inside the window: a root
#      of the discriminant of f in x (single_criticals keeps only those
#      whose double root is real and in [XMIN, XMAX])
#    - a root of f enters or leaves [XMIN, XMAX] through a piece that
#      reaches the window's edge: a root of f(XMIN, y) or f(XMAX, y)
#    - a factor of d that depends only on y changes sign
#    - a break meets a root of a boundary polynomial or another break: a
#      root y1 of the resultant in x of their polynomials (pair_criticals)
#
# The first three are exact.  A resultant root only matters if the break
# really meets the other curve there: meets_section follows the break to
# y1 in double precision and confirms the meeting at 300 bits; a root where
# they are clearly apart is dropped.  Keeping a spurious one only costs an
# extra cell.  Polynomials with no zero in the box [XMIN, XMAX] x [YMIN,
# YMAX] at all, which is most of them, are found by a Bernstein-basis test
# (no_common_zero) and skip all of this.
#
# solve_at returns what the run met; ace_strategy.sage turns that into the
# interval (L, U) around y0, bounded by the nearest such y values, where the
# run holds exactly: one cell of the decomposition.  The critical y values
# are Crit objects, exact real algebraic numbers kept as a polynomial and an
# isolating interval.

from bisect import bisect_right
import time

R.<x,y> = QQ[]
K = R.fraction_field()
Rt.<t> = QQ[]
Ry.<s> = QQ[]

XMIN = QQ(-10)
XMAX = QQ(10)

Kx = K(x)
Ky = K(y)

def rank_odds(card):
    if 2 <= card <= 6:
        return (40 - Kx) / 520
    if 7 <= card <= 9:
        return K(40 / 520)
    if card == 1:
        return Ky / 52
    return (40 + Kx - 2 * Ky) / 416   # each of T, J, Q, K

CARDS = [(n, rank_odds(n)) for n in range(1,10)] + [(10, 4 * rank_odds(10))]
assert sum(odds for (card, odds) in CARDS) == 1

def next_card():
    return CARDS

# ---------------------------------------------------------------------------
# Run state: the sample y0, and what the run has met.

Y0 = None
ROOTS = {}         # polynomial id -> real roots in (XMIN, XMAX) of p(x, Y0), in AA, in order
SINGLES = set()    # ids of the boundary polynomials f (degree > 0 in x)
YPOLYS = set()     # ids of factors of differences that depend only on y
PAIRS = set()      # ((pid, k), fid): the section (pid, k) may cross a root of f
TOUCH_MIN = set()  # ids of boundary polynomials used on a piece that starts at XMIN
TOUCH_MAX = set()  # ... that ends at XMAX
STATS = {'choose': 0, 'factor_s': 0.0, 'roots_s': 0.0}

# Polynomials are interned: a set or dict keyed on a large polynomial
# rehashes all its terms on every lookup, so the run's bookkeeping uses
# small integer ids instead.  The ids are private to one process.
POLYS = []
POLY_ID = {}

def intern(f):
    i = POLY_ID.get(f)
    if i is None:
        i = len(POLYS)
        POLYS.append(f)
        POLY_ID[f] = i
    return i

def start_run(y0):
    global Y0
    Y0 = QQ(y0)
    ROOTS.clear()
    SINGLES.clear()
    YPOLYS.clear()
    PAIRS.clear()
    TOUCH_MIN.clear()
    TOUCH_MAX.clear()
    STATS['choose'] = 0
    for f in CACHED:
        f.clear_cache()

from sage.rings.polynomial.real_roots import real_roots

def real_roots_at(pid):
    # the real roots of p(x, Y0) strictly inside the window, in order; only
    # those can ever be breaks
    rs = ROOTS.get(pid)
    if rs is None:
        t0 = time.time()
        p = POLYS[pid]
        u = Rt(p(t, Y0))
        assert u.degree() == p.degree(x), 'leading coefficient of a boundary vanishes at the sample y'
        rs = []
        for ((a, b), m) in real_roots(u, bounds=(XMIN, XMAX), retval='rational'):
            assert m == 1, 'double root of a boundary at the sample y'
            r = AA(a) if a == b else AA.polynomial_root(u, RIF(a, b))
            if XMIN < r < XMAX:
                rs.append(r)
        rs.sort()
        ROOTS[pid] = rs
        STATS['roots_s'] += time.time() - t0
    return rs

class Sec:
    # the k-th real root in the window, in x, of polynomial pid; r is its
    # value at Y0 and iv an interval around r, for quick comparisons
    __slots__ = ('pid', 'k', 'r', 'iv')
    def __init__(self, pid, k, r):
        self.pid = pid
        self.k = k
        self.r = r
        self.iv = RIF(r)
    def key(self):
        return (self.pid, self.k)
    @property
    def p(self):
        return POLYS[self.pid]
    def __repr__(self):
        return 'Sec(#%d, %d, %.4f)' % (self.pid, self.k, float(self.r))

def iv_of(v):
    return v.iv if isinstance(v, Sec) else RIF(v)

def less(a, b):
    # a < b for Secs or rationals, by interval when that settles it
    (ia, ib) = (iv_of(a), iv_of(b))
    if ia.upper() < ib.lower():
        return True
    if ia.lower() > ib.upper():
        return False
    return (a.r if isinstance(a, Sec) else a) < (b.r if isinstance(b, Sec) else b)

def sort_secs(secs):
    out = sorted(secs, key=lambda b: b.iv.center())
    if all(a.iv.upper() < b.iv.lower() for (a, b) in zip(out, out[1:])):
        return out
    return sorted(secs, key=lambda b: b.r)

def normalized(f):
    return f * (1 / f.lc())

FACTORS = {}

def boundary_factors(n):
    # the ids of the irreducible factors of n
    fs = FACTORS.get(n)
    if fs is None:
        t0 = time.time()
        fs = [intern(normalized(f)) for (f, e) in n.factor() if f.degree() > 0]
        FACTORS[n] = fs
        STATS['factor_s'] += time.time() - t0
    return fs

# ---------------------------------------------------------------------------
# Piecewise functions of x over the current y-cell.
#
# PW(breaks, values): breaks are Secs in increasing order at Y0; values[i]
# holds between breaks[i-1] and breaks[i] (XMIN and XMAX at the ends).

class PW:
    def __init__(self, breaks, values):
        self.breaks = breaks
        self.values = values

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
    if isinstance(v, PW):
        return v
    if isinstance(v, str) or v.parent() is R or v.parent() is K:
        return PW([], [v])
    return PW([], [R(v)])

def to_R(v):
    # an element of K whose denominator is a constant, as an element of R
    if v.parent() is R:
        return v
    v = K(v)
    assert v.denominator().degree() == 0, 'expected a polynomial, got %s' % v
    return v.numerator() * (1 / QQ(v.denominator()))

def pw_to_R(pw):
    return PW(pw.breaks, [to_R(v) for v in pw.values])

def numerator_of(d):
    return d if d.parent() is R else d.numerator()

def merged(pws):
    # the union of the breaks of pws, in order, and for each pw the index of
    # its value on each piece of the union
    secs = {}
    for p in pws:
        for b in p.breaks:
            secs.setdefault(b.key(), b)
    order = sort_secs(secs.values()) if len(secs) > 1 else list(secs.values())
    for (a, b) in zip(order, order[1:]):
        if a.pid != b.pid:
            PAIRS.add((a.key(), b.pid))
    idx = []
    for p in pws:
        keys = set(b.key() for b in p.breaks)
        i = 0
        col = [0]
        for b in order:
            if b.key() in keys:
                i += 1
            col.append(i)
        idx.append(col)
    return (order, idx)

def combine(fn, *pws):
    pws = [as_pw(p) for p in pws]
    (order, idx) = merged(pws)
    values = [fn(*[p.values[col[i]] for (p, col) in zip(pws, idx)]) for i in range(len(order) + 1)]
    return PW(order, values).simplified()

RIF300 = RealIntervalField(300)

def rational_between(lo, hi):
    return QQ((RIF300(lo).upper() + RIF300(hi).lower()) / 2)

def simple_rational_between(lo, hi):
    # the simplest rational strictly between lo and hi (Secs or rationals):
    # evaluating a large polynomial there is far cheaper than at a 300-bit
    # midpoint
    (a, b) = (iv_of(lo).upper(), iv_of(hi).lower())
    if a < b:
        q = RIF(a, b).simplest_rational()
        if a < q < b:
            return q
    return rational_between(lo.r if isinstance(lo, Sec) else lo, hi.r if isinstance(hi, Sec) else hi)

def sign_at(d, x0):
    v = d(x0, Y0) if d.parent() is R else d.numerator()(x0, Y0) * d.denominator()(x0, Y0)
    assert v != 0
    return v > 0

# ya where a >= b, yb where a < b
def choose(a, b, ya, yb):
    STATS['choose'] += 1
    pws = [as_pw(p) for p in (a, b, ya, yb)]
    (order, idx) = merged(pws)
    ends = [None] + order + [None]
    breaks = []
    values = []
    for i in range(len(order) + 1):
        (lo, hi) = (ends[i], ends[i + 1])
        lo_b = XMIN if lo is None else lo
        hi_b = XMAX if hi is None else hi
        (A, B, YA, YB) = [p.values[col[i]] for (p, col) in zip(pws, idx)]
        d = A - B
        cuts = []
        if d != 0:
            for f in boundary_factors(numerator_of(d)):
                if POLYS[f].degree(x) == 0:
                    YPOLYS.add(f)
                    continue
                SINGLES.add(f)
                if lo is None:
                    TOUCH_MIN.add(f)
                if hi is None:
                    TOUCH_MAX.add(f)
                for sec in (lo, hi):
                    if sec is not None and sec.pid != f:
                        PAIRS.add((sec.key(), f))
                for (k, r) in enumerate(real_roots_at(f)):
                    c = Sec(f, k, r)
                    if less(lo_b, c) and less(c, hi_b):
                        cuts.append(c)
            cuts = sort_secs(cuts)
            for (c1, c2) in zip(cuts, cuts[1:]):
                if c1.pid != c2.pid:
                    PAIRS.add((c1.key(), c2.pid))
        sub = [lo_b] + cuts + [hi_b]
        for (j, (s_lo, s_hi)) in enumerate(zip(sub, sub[1:])):
            if j > 0:
                breaks.append(cuts[j - 1])
            elif values:
                breaks.append(lo)
            pick = YA if d == 0 or sign_at(d, simple_rational_between(s_lo, s_hi)) else YB
            values.append(pick)
    return PW(breaks, values).simplified()

def pw_max(a, b):
    return choose(a, b, a, b)

# ---------------------------------------------------------------------------
# Dealer odds, given no dealer blackjack.  No choices, so these are plain
# elements of K, computed once for the whole plane.

BUST = -1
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

def stand_ev(player_total, odds):
    ev = K(0)
    for (final_total, p) in odds.items():
        if final_total == BUST or final_total < player_total:
            ev += p
        elif final_total > player_total:
            ev -= p
    return ev

# The dealer's rule on soft 17.  The loading script sets H17 (True: the
# dealer hits soft 17) before load()ing this file; S17 if it doesn't.
H17 = bool(globals().get('H17', False))
DEALER_ODDS = {up: compute_dealer_odds(up, H17) for up in range(1,11)}
STAND_EV = {up: {t: stand_ev(t, DEALER_ODDS[up]) for t in range(4,22)} for up in range(1,11)}

# Scaling.  Every player EV below, for dealer up card `up`, is kept multiplied
# by NOBJ[up], the odds the dealer has no blackjack.  That is positive and
# the same for every EV with that up card, so it changes no comparison, and
# it makes them all polynomials (elements of R): the card odds have constant
# denominators, and NOBJ[up] is the only other one.  Arithmetic in R is far
# faster than in K, whose every addition takes a gcd in two variables.

NOBJ = {up: to_R(1 - dealer_blackjack_odds(up)) for up in range(1,11)}
STAND_N = {up: {t: to_R(STAND_EV[up][t] * NOBJ[up]) for t in range(4,22)} for up in range(1,11)}
CARDS_R = [(n, to_R(odds)) for (n, odds) in CARDS]

# ---------------------------------------------------------------------------
# Player EVs, as in count_strategy.sage.

def stand_pw(total, soft, up):
    return as_pw(STAND_N[up][best_total(total, soft)])

@cached_function
def hit_or_stand_ev(total, soft, up):
    if total > 21:
        return as_pw(-NOBJ[up])
    return pw_max(stand_pw(total, soft, up), hit_ev(total, soft, up))

@cached_function
def hit_ev(total, soft, up):
    ev = as_pw(R(0))
    for (card, odds) in CARDS_R:
        ev = ev + hit_or_stand_ev(total + card, soft or card == 1, up) * odds
    return ev

@cached_function
def double_ev(total, soft, up):
    ev = R(0)
    for (card, odds) in CARDS_R:
        if total + card > 21:
            ev -= odds * NOBJ[up]
        else:
            ev += odds * STAND_N[up][best_total(total + card, soft or card == 1)]
    return as_pw(2 * ev)

@cached_function
def best_ev(total, soft, up):
    return pw_max(pw_max(stand_pw(total, soft, up), hit_ev(total, soft, up)), double_ev(total, soft, up))

def split_hand_ev(c, d, up):
    if c == 1:
        return stand_pw(c + d, True, up)      # split aces: one card only
    return best_ev(c + d, c == 1 or d == 1, up)

@cached_function
def split_ev(c, up):
    q = to_R(rank_odds(c))
    S = as_pw(R(0))
    for (d, odds) in CARDS_R:
        if d == c:
            odds -= q
        S = S + split_hand_ev(c, d, up) * odds
    V = split_hand_ev(c, c, up)
    resplit = S * (1 / (1 - 2 * q))
    no_resplit = S + V * q
    return choose(resplit * 2, V, resplit, no_resplit) * 2

HARD_HANDS = [(tt, False) for tt in range(5,21)]
SOFT_HANDS = [(tt - 10, True) for tt in range(13,21)]
UPS = list(range(2,11)) + [1]
PAIR_CARDS = [1] + list(range(10,1,-1))

def hand_name(hand):
    (total, soft) = hand
    return ('soft ' if soft else 'hard ') + str(best_total(total, soft))

def pair_name(c):
    return 'A,A' if c == 1 else '%d,%d' % (c, c)

def up_name(up):
    return 'A' if up == 1 else str(up)

ROW_NAMES = [hand_name(h) for h in HARD_HANDS + SOFT_HANDS] + [pair_name(c) for c in PAIR_CARDS]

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

# Late surrender: once the dealer has peeked and has no blackjack, the first
# two cards may be given up for half the bet, -1/2 (times NOBJ[up] here).  It
# isn't allowed after a split, so it changes none of the EVs above, only the
# play of the first two cards, wherever the best of the rest is below -1/2.
#
# There the play is X with the best other play after it, for a game without
# surrender: Xh, Xs, Xp.  There is no Xd: a double is worth twice what hitting
# once and then standing is, and hitting is worth at least that, so where a
# double loses at all, hitting loses less.  Without the X, a chart is the one
# for no surrender (see without_surrender).

def surrender_code(code, ev, up):
    x_code = PW(code.breaks, ['X' + v.lower() for v in code.values])
    out = choose(ev, -NOBJ[up] / 2, code, x_code)
    assert all(v in ('H', 'S', 'D', 'Ds', 'P', 'Xh', 'Xs', 'Xp') for v in out.values), out.values
    return out

def hand_chart(hand, up):
    return surrender_code(strategy_code(hand, up), best_ev(hand[0], hand[1], up), up)

def pair_chart(c, up):
    return surrender_code(pair_code(c, up), pw_max(split_ev(c, up), best_ev(2 * c, c == 1, up)), up)

def without_surrender(packed):
    # a packed chart cell as it is with no surrender: the surrendered pieces
    # join the neighbours with the same play
    (breaks, values) = ([], [])
    for (b, v) in zip([None] + packed[0], packed[1]):
        v = v[1:].upper() if v[0] == 'X' else v
        if not values:
            values.append(v)
        elif v != values[-1]:
            breaks.append(b)
            values.append(v)
    return (breaks, values)

# A split brings in 1/(1 - 2q) for the pair's rank (see split_ev), which
# takes three different values: low cards, tens and aces (neutral cards
# give a constant).  hand_ev is kept multiplied by NOBJ[up] and by Q, their
# product, which is positive, so it is back in R.

Q = to_R(prod(1 - 2 * rank_odds(c) for c in [2, 10, 1]))

@cached_function
def hand_ev(c1, c2, pair, up):
    if is_blackjack(c1, c2):
        return as_pw(3/2 * NOBJ[up] * Q)
    ev = best_ev(c1 + c2, c1 == 1 or c2 == 1, up)
    if pair:
        ev = pw_max(ev, split_ev(c1, up))
    return pw_to_R(ev * Q)

def game_ev():
    # the overall EV multiplied by Q (hand_ev already carries 1 - bj = NOBJ).
    # A non-pair hand's EV depends only on its total and softness, so the
    # odds of the hands are summed first, as polynomials, and each distinct
    # hand EV is weighted once.
    #
    # Returned without surrender, and with it what surrender adds, the odds of
    # each hand times max(0, -1/2 - its EV), also multiplied by Q.
    ev = as_pw(R(0))
    gain = as_pw(R(0))
    cards = CARDS_R
    for (up, up_odds) in cards:
        bj = to_R(dealer_blackjack_odds(up))
        constant = R(0)
        weights = {}
        for (c1, p1) in cards:
            for (c2, p2) in cards:
                both = up_odds * p1 * p2
                pair = (4 if c1 == 10 else 1) * up_odds * to_R(rank_odds(c1))^2 if c1 == c2 else R(0)
                if bj != 0 and not is_blackjack(c1, c2):
                    constant -= both * bj * Q
                if pair != 0:
                    key = ('pair', c1)
                    weights[key] = weights.get(key, R(0)) + pair
                if both != pair:
                    key = ('bj',) if is_blackjack(c1, c2) else (c1 + c2, c1 == 1 or c2 == 1)
                    weights[key] = weights.get(key, R(0)) + (both - pair)
        ev = ev + as_pw(constant)
        for (key, w) in sorted(weights.items(), key=lambda kv: str(kv[0])):
            if key[0] == 'pair':
                hev = hand_ev(key[1], key[1], True, up)
            elif key[0] == 'bj':
                hev = hand_ev(1, 10, False, up)
            else:
                (total, soft) = key
                hev = hand_ev(1 if soft else 2, total - (1 if soft else 2), False, up)
            ev = ev + hev * w
            if key[0] != 'bj':
                half = -NOBJ[up] * Q / 2
                g = choose(hev, half, R(0), combine(lambda f: half - f, hev))
                if g.breaks or g.values[0] != 0:
                    gain = gain + g * w
    return (ev, gain)

CACHED = [hit_or_stand_ev, hit_ev, double_ev, best_ev, split_ev, hand_ev]

# ---------------------------------------------------------------------------
# Critical y values, over the whole range (YMIN, YMAX).  Each is kept as
# (kind, z, relevant) with z in AA:
#
#    disc     a root of the discriminant of f in x: relevant if the double
#             root it marks is real and in [XMIN, XMAX].  A merge outside
#             the window changes nothing a run computed.
#    xmin     a root of f(XMIN, y): relevant if f was used on a piece
#    xmax     starting at XMIN (ending at XMAX); otherwise a root of f
#             reaching the window's edge must cross the piece's end, a
#             section, first, which the pair check catches.
#
# A root of the leading coefficient (a root of f going to infinity) is left
# out for the same reason: it has to leave the window first.

from sage.rings.polynomial.real_roots import real_roots

YMIN = QQ(2)       # the caller may change these
YMAX = QQ(6)

class Crit:
    # A critical y value: the one root of the squarefree polynomial g (in Ry)
    # in [a, b], or the rational a if a == b.  Compared by its interval,
    # refined exactly by bisection when two overlap.  (Sage's AA numbers do
    # this too, but lose their cached intervals when pickled between
    # processes, and recomputing those for roots of the degree-500
    # discriminants and resultants was the bottleneck.)
    __slots__ = ('g', 'a', 'b')
    def __init__(self, g, a, b):
        (self.g, self.a, self.b) = (g, QQ(a), QQ(b))
        if self.a != self.b:
            if g(self.a) == 0:
                self.b = self.a
            elif g(self.b) == 0:
                self.a = self.b
    def refine(self):
        if self.a == self.b:
            return False
        m = (self.a + self.b) / 2
        gm = self.g(m)
        if gm == 0:
            self.a = self.b = m
        elif sgn(gm) == sgn(self.g(self.a)):
            self.a = m
        else:
            self.b = m
        return True
    def aa(self):
        return AA(self.a) if self.a == self.b else AA.polynomial_root(self.g, RIF(self.a, self.b))
    def rf(self):
        while self.b - self.a > QQ(2)^-310:
            self.refine()
        return RF((self.a + self.b) / 2)
    def __float__(self):
        return float((self.a + self.b) / 2)
    def __repr__(self):
        return 'Crit(%.12f)' % float(self)
    def __reduce__(self):
        return (Crit, (self.g, self.a, self.b))

def ybounds(u):
    return (u.a, u.b) if isinstance(u, Crit) else (u, u)

def same_crit(u, v):
    return isinstance(u, Crit) and isinstance(v, Crit) and (u.a, u.b) == (v.a, v.b) and u.g == v.g

def crit_eq(u, v):
    # exactly: are the Crits (or rational) u and v the same number?  For two
    # Crits: if gcd(g_u, g_v) has a root in the intersection of their
    # intervals, that root is the one root of g_u in u's interval and the one
    # root of g_v in v's, so u = v; and if u = v, it is such a root.
    if not isinstance(u, Crit):
        (u, v) = (v, u)
    if not isinstance(u, Crit):
        return u == v
    if not isinstance(v, Crit):
        if u.a <= v <= u.b and u.g(v) == 0:
            (u.a, u.b) = (v, v)
            return True
        return False
    (a, b) = (max(u.a, v.a), min(u.b, v.b))
    if a > b:
        return False
    h = u.g.gcd(v.g)
    if h.degree() <= 0:
        return False
    if a == b:
        return h(a) == 0
    return any(h(e) == 0 for e in (a, b)) or len(real_roots(h, bounds=(a, b), retval='rational')) > 0

def ylt(u, v):
    # u < v, for rationals and Crits, exactly
    if same_crit(u, v):
        return False
    checked_eq = False
    n = 0
    while True:
        ((ua, ub), (va, vb)) = (ybounds(u), ybounds(v))
        if ub < va:
            return True
        if ua > vb:
            return False
        if ua == ub and va == vb:
            return ua < va
        n += 1
        if n == 30 and not checked_eq:
            # overlapping still: equal numbers never separate
            checked_eq = True
            if crit_eq(u, v):
                return False
        # refine the wider one
        if isinstance(u, Crit) and (not isinstance(v, Crit) or ub - ua >= vb - va):
            u.refine()
        else:
            v.refine()

def yeq(u, v):
    return same_crit(u, v) or crit_eq(u, v)

def ylt_key():
    from functools import cmp_to_key
    return cmp_to_key(lambda u, v: -1 if ylt(u, v) else (1 if ylt(v, u) else 0))

def yrf(u):
    return u.rf() if isinstance(u, Crit) else RF(u)

def ybetween(lo, hi):
    # a rational strictly between lo and hi, preferring a large prime
    # denominator, so it is unlikely to be anything special
    while ybounds(lo)[1] >= ybounds(hi)[0]:
        for u in (lo, hi):
            if isinstance(u, Crit):
                u.refine()
    (a, b) = (ybounds(lo)[1], ybounds(hi)[0])
    q = QQ(round((a + b) / 2 * 7919)) / 7919
    return q if a < q < b else (a + b) / 2

def from_aa(z):
    # an AA root made by roots_in_range in an earlier version, as a Crit
    d = z._descr
    if not hasattr(d, '_interval'):
        q = QQ(z)
        return Crit(Ry([q.numerator(), -q.denominator()]) * -1, q, q)
    g = Ry(d._poly._poly)
    iv = d._interval
    return Crit(g.radical(), QQ(iv.lower()), QQ(iv.upper()))

def roots_in_range(g):
    # real roots of g in Ry strictly inside (YMIN, YMAX), as Crits.
    # Descartes' rule isolates just the roots in range, which is much
    # faster than isolating them all for the high-degree discriminants and
    # resultants.
    if g == 0 or g.degree() <= 0:
        return []
    g = g.radical()
    out = []
    for ((a, b), m) in real_roots(g, bounds=(YMIN, YMAX), retval='rational', max_diameter=QQ(2)^-40):
        z = Crit(g, a, b)
        if ylt(YMIN, z) and ylt(z, YMAX):
            out.append(z)
    return sorted(out, key=ylt_key())

def as_ry(g):
    # an element of R in y alone, as an element of Ry
    assert g.degree(x) <= 0
    return Ry([QQ(c) for c in g.polynomial(y).list()])

RF = RealField(300)
CF = ComplexField(300)
TINY = RF(10)^-40

def x_roots(f, yv):
    # all complex roots in x of f(x, yv), yv in RF
    u = f.polynomial(x)
    return PolynomialRing(RF, 'z')([RF(cf(yv)) for cf in u.list()]).roots(CF, multiplicities=False)

def in_window_real(z):
    return abs(z.imag()) < TINY and RF(XMIN) - TINY <= z.real() <= RF(XMAX) + TINY

# ---------------------------------------------------------------------------
# Excluding common zeros in the box [XMIN, XMAX] x [YMIN, YMAX], to skip
# discriminants and resultants that can't matter.  Over a box, a polynomial
# is written in the Bernstein basis; if its Bernstein coefficients all have
# one sign, so does the polynomial on the box.  The computation is exact
# (rational).  Boxes not settled are cut in four, up to a limit, after which
# the caller falls back to the exact discriminant or resultant.

_BERN_M = {}

def _bern_matrix(m):
    M = _BERN_M.get(m)
    if M is None:
        M = matrix(QQ, m + 1, m + 1, lambda k, i: binomial(k, i) / binomial(m, i) if i <= k else 0)
        _BERN_M[m] = M
    return M

def box_sign(f, a, b, c, d):
    # +1 or -1 if f has that sign everywhere on [a, b] x [c, d], else 0
    g = f(a + (b - a) * x, c + (d - c) * y)
    if g.is_constant():
        v = g.constant_coefficient()
        return 1 if v > 0 else -1 if v < 0 else 0
    (m, n) = (g.degree(x), g.degree(y))
    G = matrix(QQ, m + 1, n + 1)
    for (e, cf) in g.dict().items():
        G[e[0], e[1]] = cf
    B = _bern_matrix(m) * G * _bern_matrix(n).transpose()
    lo = min(B.list())
    hi = max(B.list())
    return 1 if lo > 0 else -1 if hi < 0 else 0

def no_common_zero(fs, max_boxes=300):
    # True if the polynomials fs certainly have no common zero in the box;
    # False if they have one, or it couldn't be settled
    stack = [(XMIN, XMAX, YMIN, YMAX)]
    n = 0
    while stack:
        bx = stack.pop()
        n += 1
        if n > max_boxes:
            return False
        if any(box_sign(f, *bx) != 0 for f in fs):
            continue
        if len(fs) == 1:
            # a sign change between corners means a zero: no point going on
            (a, b, c, d) = bx
            signs = set(sgn(fs[0](xx, yy)) for xx in (a, b) for yy in (c, d))
            if 1 in signs and -1 in signs:
                return False
        (a, b, c, d) = bx
        (mx, my) = ((a + b) / 2, (c + d) / 2)
        stack += [(a, mx, c, my), (mx, b, c, my), (a, mx, my, d), (mx, b, my, d)]
    return True

def single_criticals(f):
    # None if f has no zero in the box at all (then no root of f is ever in
    # the window, and f needs no further checks)
    if no_common_zero([f]):
        return None
    out = []
    if f.degree(x) >= 2 and not no_common_zero([f, f.derivative(x)], max_boxes=40):
        for z in roots_in_range(as_ry(f.discriminant(x))):
            rs = x_roots(f, z.rf())
            # a double root shows up as two roots within ~sqrt(precision)
            dbl = any(abs(a - b) < RF(10)^-60 and in_window_real((a + b) / 2)
                      for (i, a) in enumerate(rs) for b in rs[i+1:])
            near = any(abs(a - b) < RF(10)^-20 and in_window_real((a + b) / 2)
                       for (i, a) in enumerate(rs) for b in rs[i+1:])
            out.append(('disc', z, dbl or near))
    out += [('xmin', z, None) for z in roots_in_range(as_ry(f.subs(x=XMIN)))]
    out += [('xmax', z, None) for z in roots_in_range(as_ry(f.subs(x=XMAX)))]
    return out

def pair_key(p, f):
    return (p, f) if p < f else (f, p)

def pair_criticals(key):
    (p, f) = key
    # Two curves that really cross can't be excluded, and subdividing the box
    # around the crossing costs far more than the resultant (a second or two),
    # so only the whole box is tried.
    if no_common_zero([p, f], max_boxes=1):
        return []
    return roots_in_range(as_ry(p.resultant(f, x)))

# ---------------------------------------------------------------------------
# Following a section numerically.  Inside a cell a section is a real root
# that never meets another real root in the window, so it can be followed
# from y0 by small steps, taking the nearest root each time.

def track(p, y0, x0, y1, prec_field=RF):
    yv = prec_field(y0)
    xv = prec_field(x0)
    target = prec_field(y1)
    h = (target - yv) / 16
    while yv != target:
        yn = yv + h
        if (h > 0 and yn > target) or (h < 0 and yn < target):
            yn = target
        rs = sorted(x_roots(p, RF(yn)), key=lambda z: abs(z - CF(xv)))
        d1 = abs(rs[0] - CF(xv))
        d2 = abs(rs[1] - CF(xv)) if len(rs) > 1 else RF(1e30)
        if d1 < d2 / 4:
            (yv, xv) = (yn, rs[0].real())
            h *= 1.5
        else:
            h /= 2
            assert abs(h) > RF(10)^-30, 'lost track of a section of %s near y = %s' % (p, yv)
    return xv

import numpy as np

def np_x_roots(f, yv):
    # roots in x of f(x, yv) in double precision (x scaled by 1/10 for the
    # root finder, so the window's roots are in [-1, 1])
    u = f.polynomial(x)
    coeffs = np.array([float(cf(yv)) * 10.0^i for (i, cf) in enumerate(u.list())])
    coeffs = coeffs / np.max(np.abs(coeffs))
    return 10 * np.roots(coeffs[::-1])

def np_track(p, ya, xa, yb):
    # follow the real root of p through (xa, ya) to y = yb, in double
    # precision; None if it can't be followed unambiguously
    (yv, xv) = (float(ya), float(xa))
    yb = float(yb)
    h = (yb - yv) / 8
    while yv != yb:
        yn = yv + h
        if (h > 0 and yn > yb) or (h < 0 and yn < yb):
            yn = yb
        rs = np_x_roots(p, yn)
        dist = np.abs(rs - xv)
        order = np.argsort(dist)
        d1 = dist[order[0]]
        d2 = dist[order[1]] if len(rs) > 1 else 1e30
        if d1 < d2 / 4 and abs(rs[order[0]].imag) < 1e-6 * max(1.0, d2):
            (yv, xv) = (yn, rs[order[0]].real)
            h *= 1.5
        else:
            h /= 2
            if abs(h) < 1e-13:
                return None
    return xv

def meets_section(p, y0, x0, f, z):
    # Does the section of p through (x0, y0) itself meet a root of f at
    # y = z?  The section is followed to z in double precision, and the
    # meeting confirmed at 300 bits: a root of p and a root of f within
    # 1e-40 of each other, near where the section arrived.  If the section
    # can't be followed, fall back to meets() (any root of p).
    xs = np_track(p, y0, x0, z)
    if xs is None:
        return meets(p, y0, x0, f, z)
    zf = float(z)
    if not any(abs(r - xs) < 1e-4 for r in np_x_roots(f, zf)):
        return False
    zr = yrf(z)
    a = [r for r in x_roots(p, zr) if abs(r - CF(xs)) < 1e-4]
    b = [r for r in x_roots(f, zr) if abs(r - CF(xs)) < 1e-4]
    return any(abs(u - v) < TINY for u in a for v in b)

def meets(p, y0, x0, f, z):
    # Could the section of p through (x0, y0) meet a root of f at y = z, a
    # root of their resultant?  Conservatively: do p(x, z) and f(x, z) have
    # a common real root in the window at all (whichever root of p it is)?
    # A double-precision look first, then 300 bits for anything close.
    zf = float(z)
    a = [r for r in np_x_roots(p, zf) if abs(r.imag) < 1e-3 and float(XMIN) - 1e-3 <= r.real <= float(XMAX) + 1e-3]
    b = [r for r in np_x_roots(f, zf) if abs(r.imag) < 1e-3 and float(XMIN) - 1e-3 <= r.real <= float(XMAX) + 1e-3]
    if not any(abs(u - v) < 1e-3 for u in a for v in b):
        return False
    zr = yrf(z)
    a = [r for r in x_roots(p, zr) if in_window_real(r)]
    b = [r for r in x_roots(f, zr) if in_window_real(r)]
    return any(abs(u - v) < TINY for u in a for v in b)

# ---------------------------------------------------------------------------
# One run: solve at the sample y0, and report what the cell around it
# depends on.

def section_data(b):
    # a break, for the caller: its polynomial and its x at Y0
    return (POLYS[b.pid], RF(b.r))

def pack(pw):
    return ([section_data(b) for b in pw.breaks], list(pw.values))

def solve_at(y0):
    start_run(y0)
    t0 = time.time()
    cells = [[hand_chart(h, up) for up in UPS] for h in HARD_HANDS + SOFT_HANDS] + \
            [[pair_chart(c, up) for up in UPS] for c in PAIR_CARDS]
    t1 = time.time()
    (ev, gain) = game_ev()
    ev_sign = choose(ev, R(0), '+', '-')
    ev_sur_sign = choose(ev + gain, R(0), '+', '-')
    t2 = time.time()
    return {
        'y0': Y0,
        'cells': [[pack(pw) for pw in row] for row in cells],
        'ev': pack(ev),                # the overall EV times Q, without surrender
        'ev_sign': pack(ev_sign),
        'sur_gain': pack(gain),        # what surrender adds to it, times Q
        'ev_sur_sign': pack(ev_sur_sign),
        'singles': [POLYS[i] for i in SINGLES],
        'touch_min': [POLYS[i] for i in TOUCH_MIN],
        'touch_max': [POLYS[i] for i in TOUCH_MAX],
        'pairs': [(POLYS[sk[0]], RF(real_roots_at(sk[0])[sk[1]]), POLYS[f]) for (sk, f) in PAIRS],
        'ypolys': [POLYS[i] for i in YPOLYS],
        'time': (t1 - t0, t2 - t1),
    }

# ---------------------------------------------------------------------------
# Saved solutions.  A solution may be kept in several files, each solved over
# its own y-range (ace_strategy_H17.sobj, ace_strategy_H17_y6-10.sobj, ...).

def solution_files(rule):
    import glob
    return sorted(f for f in glob.glob('ace_strategy_%s*.sobj' % rule) if '.state.' not in f and '.tmp.' not in f)

def load_solution(paths, ev_ys=None):
    # load the files and join their y-cells into one solution; where files
    # overlap, the cell from the first file listed is used.  A slice takes
    # about 45 MB of memory, most of it the EV: with ev_ys, a list of y, only
    # the slices holding one of those keep theirs.
    sols = []
    for f in paths:
        s = load(f)
        assert 'sur_gain' in s['cells'][0], '%s is from before surrender was added: solve it again' % f
        if ev_ys is not None:
            for c in s['cells']:
                if not any(c['L'] <= yy <= c['U'] for yy in ev_ys):
                    del c['ev'], c['sur_gain']
        sols.append(s)
    out = dict(sols[0])
    cells = sorted(((c['L'], k, c) for (k, s) in enumerate(sols) for c in s['cells']), key=lambda q: q[:2])
    if len(sols) > 1:
        assert all(s.get('sampled') for s in sols), 'only sampled solutions can be joined'
        for s in sols:
            assert s.get('h17', False) == out.get('h17', False), 'solutions for different soft-17 rules'
            assert s['ROW_NAMES'] == out['ROW_NAMES'] and s['Q'] == out['Q']
        keep = []
        for (L, k, c) in cells:
            if keep and L < keep[-1]['U']:
                assert c['U'] <= keep[-1]['U'], 'overlapping solutions with different slice edges'
                continue
            assert not keep or L == keep[-1]['U'], 'no solution for y in (%s, %s)' % (keep[-1]['U'], L)
            keep.append(c)
        out.update(cells=keep, YMIN=keep[0]['L'], YMAX=keep[-1]['U'], sampled=len(keep))
    return out
