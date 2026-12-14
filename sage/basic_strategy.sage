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
