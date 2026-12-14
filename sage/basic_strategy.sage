#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# Sage script to compute blackjack basic strategy from first principles
#
# Key assumptions:
#    - infinite spliting of pairs
#    - split aces get only one card; if it's an ace, you can resplit
#    - infinite deck: every card is drawn with the probabilities in next_card()

def next_card():
    return [(n, 1/13) for n in range(1,10)] + [(10, 4/13)]

# actions
(HIT, STAND, DOUBLE, SPLIT) = range(4)

BUST = -1
BLACKJACK = -2

FINAL_TOTALS = [BUST, BLACKJACK] + list(range(17,22))

# compute dealer odds:
#    [(dealer_up_card, {final_total: odds}]]
# for each dealer_up_card, a list of the possible dealer's final total and the associated odds
# for each inner dictionary, the odds values should add up to 1
#
# final_total is 17-21, plus -1 (bust) and -2 (dealer blackjack)
#
# The odds are unconditional: dealer blackjack is included as an outcome
# rather than conditioned away by the dealer's peek.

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
    for (dealer_down_card, odds) in next_card():
        if sorted([dealer_up_card, dealer_down_card]) == [1, 10]:
            dealer_odds[BLACKJACK] += odds
            continue
        soft = dealer_up_card == 1 or dealer_down_card == 1
        for (final_total, p) in dealer_final_odds(dealer_up_card + dealer_down_card, soft, h17).items():
            dealer_odds[final_total] += odds * p
    assert sum(dealer_odds.values()) == 1
    return dealer_odds

dealer_odds = [(dealer_up_card, compute_dealer_odds(dealer_up_card)) for dealer_up_card in range(1,11)]

def print_dealer_odds(dealer_odds):
    names = {BUST: 'bust', BLACKJACK: 'BJ'}
    columns = list(range(17,22)) + [BLACKJACK, BUST]
    print('up  ' + ''.join('%9s' % names.get(c, c) for c in columns))
    for (up, odds) in dealer_odds:
        print('%-4s' % ('A' if up == 1 else up) + ''.join('%9.5f' % float(odds[c]) for c in columns))

print('Dealer final-total odds, infinite deck, dealer stands on soft 17')
print_dealer_odds(dealer_odds)
