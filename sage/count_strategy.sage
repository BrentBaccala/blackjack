#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# Sage script to compute blackjack basic strategy from first principles, as
# a function of the Hi-Lo (plus-minus) true count x.
#
# This is basic_strategy.sage with the card odds depending on x.  The same
# rules and assumptions apply:
#    - infinite spliting of pairs.  www/game.js caps a round at 4 hands; that
#      cap is deliberately not modelled
#    - split aces get only one card on each hand, but if that card is another
#      ace, you may re-split (the same rule as www/game.js)
#    - double after split, dealer peeks for blackjack, blackjack pays 3:2
#    - late surrender of the first two cards for half the bet, after the
#      dealer peeks and not after a split; --no-surrender leaves it out
#    - infinite deck: every card is drawn with the probabilities in next_card(),
#      which stay the same for the whole round
#
# The count model.  Hi-Lo counts 2-6 as +1, 7-9 as 0, and T, J, Q, K, A as
# -1.  The running count is the number of low cards dealt minus the number
# of high cards dealt, which is the number of high cards left minus the
# number of low cards left.  The true count x is that per deck remaining.
# Taking the neutral cards as undisturbed (12 per deck), a deck of the
# remaining cards holds 20 + x/2 high cards and 20 - x/2 low cards, spread
# evenly over the 5 ranks in each group:
#
#    each low rank (2-6):         (4 - x/10) / 52
#    each neutral rank (7-9):      4 / 52
#    each high rank (T-K, A):     (4 + x/10) / 52
#
# At x = 0 this is the full deck, and everything reduces to
# basic_strategy.sage.
#
# Choosing the best play now depends on x, so the EVs are piecewise: exact
# rational functions of x on intervals of [XMIN, XMAX], with breakpoints
# (exact real algebraic numbers) where the best play somewhere in the hand
# changes.  The breakpoints in the strategy chart are the count indexes.

from bisect import bisect_right
import sys
import argparse

parser = argparse.ArgumentParser(description='Blackjack basic strategy and EV as functions of the Hi-Lo true count x')
# --basic-strategy: play basic strategy at every count, instead of the best
# play for the count.  Every choice (hit or stand, double, split, re-split)
# is then made as it is at x = 0, which is the strategy basic_strategy.sage
# computes, and the EVs are plain rational functions of x with no breakpoints.
parser.add_argument('--basic-strategy', action='store_true',
                    help='play the x = 0 basic strategy at every count')
# --spread M: also print the overall EV for a player who bets 1 unit below
# the break-even count and M units above it, over a real shoe (see the end).
parser.add_argument('--spread', type=float, metavar='M',
                    help='bet 1 unit below the break-even count and M units above; print the overall EV')
parser.add_argument('--decks', type=int, default=6, help='decks in the shoe, for --spread (default 6)')
parser.add_argument('--penetration', type=float, default=0.75,
                    help='fraction of the shoe dealt before the shuffle, for --spread (default 0.75)')
parser.add_argument('--no-surrender', action='store_true', help='no late surrender')
args = parser.parse_args(sys.argv[1:])
SURRENDER = not args.no_surrender
BASIC_STRATEGY = args.basic_strategy

R.<x> = QQ[]
K = R.fraction_field()
x = K(x)

XMIN = QQ(-10)
XMAX = QQ(10)

def rank_odds(card):
    if 2 <= card <= 6:
        return (40 - x) / 520
    if 7 <= card <= 9:
        return K(40 / 520)
    return (40 + x) / 520         # each of A, T, J, Q, K

def next_card():
    return [(n, rank_odds(n)) for n in range(1,10)] + [(10, 4 * rank_odds(10))]

# ---------------------------------------------------------------------------
# Piecewise functions of x on [XMIN, XMAX]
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
    if BASIC_STRATEGY:
        return ya if (a.at(0) - b.at(0))(0) >= 0 else yb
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

def describe(pw, fmt):
    # e.g. "H  < +0.12 <  S"
    s = fmt(pw.values[0])
    for (b, v) in zip(pw.breaks, pw.values[1:]):
        s += '  < %+.2f <  %s' % (float(b), fmt(v))
    return s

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

dealer_odds = {up: compute_dealer_odds(up) for up in range(1,11)}

# ---------------------------------------------------------------------------
# Player EVs, given no dealer blackjack.  Standing and doubling involve no
# later choices, so they're rational functions; hitting and splitting are
# piecewise.

def stand_ev(player_total, odds):
    ev = K(0)
    for (final_total, p) in odds.items():
        if final_total == BUST or final_total < player_total:
            ev += p
        elif final_total > player_total:
            ev -= p
    return ev

stand_ev_table = {up: {t: stand_ev(t, dealer_odds[up]) for t in range(4,22)} for up in range(1,11)}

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
# now the odds of drawing the pair's own rank.  2 q < 1 for every x in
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
# hit), Ds (double, else stand), P (split), and Xh, Xs, Xp (surrender, else
# hit, stand, split; see basic_strategy.sage for why there is no Xd)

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

SURRENDER_EV = as_pw(-1/2)

def surrender_code(code, ev):
    if not SURRENDER:
        return code
    out = choose(ev, SURRENDER_EV, code, PW(code.breaks, ['X' + v.lower() for v in code.values]))
    assert not any(v in ('Xd', 'Xds') for v in out.values)
    return out

def strategy_code(hand, up):
    (total, soft) = hand
    stand = stand_pw(total, soft, up)
    hit = hit_ev(total, soft, up)
    hit_or_stand = choose(hit, stand, 'H', 'S')
    double = choose(hit, stand, 'D', 'Ds')
    return choose(double_ev(total, soft, up), pw_max(hit, stand), double, hit_or_stand)

def pair_code(c, up):
    hand = (2 * c, c == 1)
    (split, no_split) = (split_ev(c, up), best_ev(hand[0], hand[1], up))
    return surrender_code(choose(split, no_split, 'P', strategy_code(hand, up)), pw_max(split, no_split))

rows = [(hand_name(hand), {up: surrender_code(strategy_code(hand, up), best_ev(hand[0], hand[1], up)) for up in UPS}) for hand in HARD_HANDS + SOFT_HANDS] + \
       [(pair_name(c), {up: pair_code(c, up) for up in UPS}) for c in [1] + list(range(10,1,-1))]

print('Hi-Lo true count x, from %s to %s' % (XMIN, XMAX))
if BASIC_STRATEGY:
    print('Playing basic strategy (the best play at x = 0) at every count')
print()
print('Basic strategy at x = 0 (* = the play changes somewhere in range)')
print('%-9s' % '' + ''.join('%6s' % up_name(up) for up in UPS))
for (name, cells) in rows:
    print('%-9s' % name + ''.join('%6s' % (cells[up].at(0) + ('*' if cells[up].breaks else '')) for up in UPS))

if not BASIC_STRATEGY:
    print()
    print('Count indexes: the play on each side of each true count where it changes')
    for (name, cells) in rows:
        for up in UPS:
            if cells[up].breaks:
                print('  %-8s vs %-2s  %s' % (name, up_name(up), describe(cells[up], lambda a: a)))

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
    return pw_max(ev, SURRENDER_EV) if SURRENDER else ev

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

overall_ev = game_ev()

print()
print('Overall expected value of the game, %% of the initial bet%s' % (', with surrender' if SURRENDER else ''))
for x0 in range(XMIN, XMAX + 1):
    print('  x = %+3d   %+8.4f%%' % (x0, float(100 * overall_ev.at(x0)(x0))))

even = [r for (lo, hi, f) in zip([XMIN] + overall_ev.breaks, overall_ev.breaks + [XMAX], overall_ev.values)
        for r in f.numerator().roots(AA, multiplicities=False) if lo <= r <= hi]
print('The game breaks even at x = %s' % ', '.join('%+.4f' % float(r) for r in even))

# ---------------------------------------------------------------------------
# --spread M: overall EV with a bet spread, over a real shoe.
#
# The player bets 1 unit when the true count is below the break-even point
# and M units when it's above.  The EV per hand is then E[bet(x) ev(x)],
# averaged over the true counts the player actually sees, which come from
# a shoe of D decks dealt to the penetration:
#
#    - a hand starts after n cards have been dealt, with n equally likely
#      to be any of 0, 1, ..., (cards dealt before the shuffle) - 1
#    - of those n cards, the numbers of low (l), high (h) and neutral cards
#      follow the multivariate hypergeometric distribution from a shoe of
#      20 D low, 20 D high and 12 D neutral cards
#    - the true count is the running count l - h over the decks remaining,
#      (52 D - n) / 52
#
# ev(x) is the overall EV above, which takes the card odds at a true count
# of x as fixed for the hand.  It is only computed for XMIN <= x <= XMAX,
# so counts outside that range are clamped to it; the share of hands that
# happens to is printed.

import numpy as np
from scipy.special import gammaln

def log_choose(n, k):
    return gammaln(n + 1) - gammaln(k + 1) - gammaln(n - k + 1)

def true_count_distribution(decks, penetration):
    # yields (weights, true counts) arrays, one pair per depth n, weights summing to 1 overall
    low = high = 20 * decks
    neutral = 12 * decks
    cards = 52 * decks
    depths = int(penetration * cards)
    l = np.arange(low + 1)[:, None]
    h = np.arange(high + 1)[None, :]
    base = log_choose(low, l) + log_choose(high, h)
    for n in range(depths):
        m = n - l - h                       # neutral cards dealt
        ok = (m >= 0) & (m <= neutral)
        logp = base + log_choose(neutral, np.where(ok, m, 0)) - log_choose(cards, n)
        p = np.where(ok, np.exp(logp), 0.0) / depths
        yield (p[ok], ((l - h) * 52.0 / (cards - n) * np.ones_like(m))[ok])

# ev(x) for an array of floats, from the pieces of overall_ev
def float_coefficients(poly):
    return np.array([float(c) for c in reversed(poly.list())])

pieces = [(float_coefficients(f.numerator()), float_coefficients(f.denominator())) for f in overall_ev.values]
float_breaks = np.array([float(b) for b in overall_ev.breaks])

def ev_at(xs):
    xs = np.clip(xs, float(XMIN), float(XMAX))
    which = np.searchsorted(float_breaks, xs, side='right')
    ev = np.empty_like(xs)
    for (i, (num, den)) in enumerate(pieces):
        sel = which == i
        ev[sel] = np.polyval(num, xs[sel]) / np.polyval(den, xs[sel])
    return ev

# the float evaluation must agree with the exact one
for x0 in [XMIN, -3, 0, QQ(1)/2, 3, XMAX]:
    assert abs(ev_at(np.array([float(x0)]))[0] - float(overall_ev.at(x0)(x0))) < 1e-12

if args.spread is not None:
    M = args.spread
    rising = [r for r in even if overall_ev.at(r + QQ(1)/1000)(r + QQ(1)/1000) > 0]
    assert len(rising) == 1, 'expected one break-even count, found %s' % even
    x_even = float(rising[0])
    (ev_sum, bet_sum, big_share, outside) = (0.0, 0.0, 0.0, 0.0)
    for (p, xs) in true_count_distribution(args.decks, args.penetration):
        bet = np.where(xs < x_even, 1.0, M)
        ev_sum += np.sum(p * bet * ev_at(xs))
        bet_sum += np.sum(p * bet)
        big_share += np.sum(p * (xs >= x_even))
        outside += np.sum(p * ((xs < float(XMIN)) | (xs > float(XMAX))))
    print()
    print('Bet spread 1-%g (%d decks, %g%% penetration, %s play): %+.5f units per hand,'
          ' %+.4f%% of the average bet of %.4f units; %.2f%% of hands above break-even'
          % (M, args.decks, 100 * args.penetration, 'basic strategy' if BASIC_STRATEGY else 'count-optimal',
             ev_sum, 100 * ev_sum / bet_sum, bet_sum, 100 * big_share)
          + ('; %.4f%% of hands clamped to x in [%s, %s]' % (100 * outside, XMIN, XMAX) if outside > 1e-6 else ''))
