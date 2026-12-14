#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# Sage script to compute blackjack basic strategy from first principles
#
# Key assumptions:
#    - infinite spliting of pairs.  www/game.js caps a round at 4 hands; that
#      cap is deliberately not modelled (it would mean choosing which pair
#      gets the last split, and changes the results very little)
#    - split aces get only one card on each hand, but if that card is another
#      ace, you may re-split (the same rule as www/game.js)
#    - infinite deck: every card is drawn with the probabilities in next_card()

def next_card():
    return [(n, 1/13) for n in range(1,10)] + [(10, 4/13)]

# actions
(HIT, STAND, DOUBLE, SPLIT) = range(4)

BUST = -1
BLACKJACK = -2

FINAL_TOTALS = [BUST] + list(range(17,22))

# compute dealer odds:
#    [(dealer_up_card, {final_total: odds}]]
# for each dealer_up_card, a list of the possible dealer's final total and the associated odds
# for each inner dictionary, the odds values should add up to 1
#
# final_total is 17-21, plus -1 (bust)
#
# The odds are conditional on the dealer not having blackjack: with an A or
# ten up the dealer peeks, and if it's blackjack the hand ends before the
# player acts, so player decisions are only ever made given no blackjack.
# The hole card that would make blackjack is excluded and the remaining
# hole cards' odds are renormalized.  (BLACKJACK is kept for later use.)

# Odds of each final dealer total, given the dealer's hand so far.
#
#    total - sum of the cards, counting every ace as 1
#    soft  - True if the hand holds at least one ace
#    h17   - True if the dealer hits soft 17
#
# An ace counts as 11 when that doesn't bust the hand; only one ace can
# ever do so, which is why a single soft flag is enough.  The result depends
# only on (total, soft, h17), so it's cached: the tree of possible draws
# collapses to a few dozen distinct states.

@cached_function
def dealer_final_odds(total, soft, h17):
    if total > 21:
        return {BUST: 1}
    best = total + 10 if soft and total + 10 <= 21 else total
    is_soft = best != total
    if best > 17 or (best == 17 and not (h17 and is_soft)):
        return {best: 1}

    # dealer hits
    result = {}
    for (card, odds) in next_card():
        for (final_total, p) in dealer_final_odds(total + card, soft or card == 1, h17).items():
            result[final_total] = result.get(final_total, 0) + odds * p
    return result

def compute_dealer_odds(dealer_up_card, h17=False):
    dealer_odds = {final_total: 0 for final_total in FINAL_TOTALS}
    no_blackjack = 1 - sum(odds for (card, odds) in next_card()
                           if sorted([dealer_up_card, card]) == [1, 10])
    for (dealer_down_card, odds) in next_card():
        if sorted([dealer_up_card, dealer_down_card]) == [1, 10]:
            continue
        odds = odds / no_blackjack
        soft = dealer_up_card == 1 or dealer_down_card == 1
        for (final_total, p) in dealer_final_odds(dealer_up_card + dealer_down_card, soft, h17).items():
            dealer_odds[final_total] += odds * p
    assert sum(dealer_odds.values()) == 1
    return dealer_odds

dealer_odds = [(dealer_up_card, compute_dealer_odds(dealer_up_card)) for dealer_up_card in range(1,11)]

def print_dealer_odds(dealer_odds):
    names = {BUST: 'bust'}
    columns = list(range(17,22)) + [BUST]
    print('up  ' + ''.join('%9s' % names.get(c, c) for c in columns))
    for (up, odds) in dealer_odds:
        print('%-4s' % ('A' if up == 1 else up) + ''.join('%9.5f' % float(odds[c]) for c in columns))

print('Dealer final-total odds, infinite deck, dealer stands on soft 17, given no dealer blackjack')
print_dealer_odds(dealer_odds)

# Player's expected value for standing, in units of the bet:
#    [(dealer_up_card, {player_total: ev})]
#
# player_total is the hand's best total (soft or hard doesn't matter once
# you stand), 4-21.  Every total of 16 or less has the same EV, since it
# beats only a dealer bust.  A player total of 21 here is not a natural:
# it pushes against a dealer 21.  Player naturals and player busts are
# scored elsewhere.  Like dealer_odds, this is given no dealer blackjack.

def stand_ev(player_total, dealer_odds):
    ev = 0
    for (final_total, p) in dealer_odds.items():
        if final_total == BUST or final_total < player_total:
            ev += p
        elif final_total > player_total:
            ev -= p
    return ev

stand_evs = [(dealer_up_card, {player_total: stand_ev(player_total, odds) for player_total in range(4,22)})
             for (dealer_up_card, odds) in dealer_odds]

def print_stand_evs(stand_evs):
    columns = list(range(16,22))
    print('up  ' + ''.join('%9s' % ('<=16' if c == 16 else c) for c in columns))
    for (up, evs) in stand_evs:
        print('%-4s' % ('A' if up == 1 else up) + ''.join('%9.5f' % float(evs[c]) for c in columns))

print()
print('Player EV for standing, given no dealer blackjack')
print_stand_evs(stand_evs)

# Player's expected value for hitting, in units of the bet:
#    [(dealer_up_card, {(player_total, soft): ev})]
#
# The hand is described as in dealer_final_odds: player_total counts every
# ace as 1 and soft says whether the hand holds an ace.  The EV is for
# taking one card and then playing on as well as possible, which after a
# hit means hitting again or standing (no doubling or splitting).  A
# player bust loses the bet whatever the dealer holds.

stand_ev_table = dict(stand_evs)

def best_total(total, soft):
    return total + 10 if soft and total + 10 <= 21 else total

# EV of the hand when the player picks the better of hitting and standing
@cached_function
def hit_or_stand_ev(total, soft, dealer_up_card):
    if total > 21:
        return -1
    return max(stand_ev_table[dealer_up_card][best_total(total, soft)],
               hit_ev(total, soft, dealer_up_card))

@cached_function
def hit_ev(total, soft, dealer_up_card):
    return sum(odds * hit_or_stand_ev(total + card, soft or card == 1, dealer_up_card)
               for (card, odds) in next_card())

# Every hand the player can hold, by best total: hard 4-21 and soft 12-21.
# A soft hand's total counts the ace as 1, so soft 12 is (2, True).
HARD_HANDS = [(t, False) for t in range(4,22)]
SOFT_HANDS = [(t - 10, True) for t in range(12,22)]

hit_evs = [(dealer_up_card, {hand: hit_ev(hand[0], hand[1], dealer_up_card) for hand in HARD_HANDS + SOFT_HANDS})
           for dealer_up_card in range(1,11)]

def hand_name(hand):
    (total, soft) = hand
    return ('soft ' if soft else 'hard ') + str(best_total(total, soft))

def print_by_hand(title, table, fmt):
    ups = list(range(2,11)) + [1]
    print(title)
    print('%-9s' % '' + ''.join('%9s' % ('A' if up == 1 else up) for up in ups))
    for hand in HARD_HANDS + SOFT_HANDS:
        print('%-9s' % hand_name(hand) + ''.join('%9s' % fmt(table[up][hand]) for up in ups))

print()
print_by_hand('Player EV for hitting (then hitting or standing), given no dealer blackjack',
              dict(hit_evs), lambda ev: '%.5f' % float(ev))

# Hit or stand, from the two EV tables (no doubling or splitting yet)
hit_or_stand = {up: {hand: 'H' if hit_ev(hand[0], hand[1], up) > stand_ev_table[up][best_total(*hand)] else 'S'
                     for hand in HARD_HANDS + SOFT_HANDS}
                for up in range(1,11)}
print()
print_by_hand('Hit (H) or stand (S)', hit_or_stand, lambda a: a)

# Player's expected value for doubling, in units of the original bet:
#    [(dealer_up_card, {(player_total, soft): ev})]
#
# Doubling doubles the bet and takes exactly one more card, then stands.
# Hands are described as for hit_evs.  Since the dealer peeks, a double
# is never made against a dealer blackjack, so this is given no dealer
# blackjack like the other tables.

@cached_function
def double_ev(total, soft, dealer_up_card):
    ev = 0
    for (card, odds) in next_card():
        new_total = total + card
        if new_total > 21:
            ev -= odds
        else:
            ev += odds * stand_ev_table[dealer_up_card][best_total(new_total, soft or card == 1)]
    return 2 * ev

double_evs = [(dealer_up_card, {hand: double_ev(hand[0], hand[1], dealer_up_card) for hand in HARD_HANDS + SOFT_HANDS})
              for dealer_up_card in range(1,11)]

print()
print_by_hand('Player EV for doubling, given no dealer blackjack',
              dict(double_evs), lambda ev: '%.5f' % float(ev))

# Basic strategy for hands that aren't pairs, with the same codes as
# www/strategy.js: H, S, D (double, else hit), Ds (double, else stand)
def strategy_code(hand, dealer_up_card):
    (total, soft) = hand
    stand = stand_ev_table[dealer_up_card][best_total(total, soft)]
    hit = hit_ev(total, soft, dealer_up_card)
    if double_ev(total, soft, dealer_up_card) > max(hit, stand):
        return 'D' if hit > stand else 'Ds'
    return 'H' if hit > stand else 'S'

strategy = {up: {hand: strategy_code(hand, up) for hand in HARD_HANDS + SOFT_HANDS} for up in range(1,11)}
print()
print_by_hand('Basic strategy, no pairs (H, S, D = double else hit, Ds = double else stand)',
              strategy, lambda a: a)
