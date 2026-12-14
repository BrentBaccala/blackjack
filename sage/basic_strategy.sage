#!/home/claude/miniforge3/envs/sage/bin/sage
# -*- mode: python -*-
#
# Sage script to compute blackjack basic strategy from first principles
#
# Key assumptions:
#    - infinite spliting of pairs
#    - split aces get only one card; if it's an ace, you can resplit

def next_card():
    return [(n, 1/13) for n in range(1,10)] + [(10, 4/13)]

# actions
(HIT, STAND, DOUBLE, SPLIT) = range(4)

BUST = -1
BLACKJACK = -2

# compute dealer odds:
#    [(dealer_up_card, {final_total: odds}]]
# for each dealer_up_card, a list of the possible dealer's final total and the associated odds
# for each inner dictionary, the odds values should add up to 1
#
# final_total is 17-21, plus -1 (bust) and -2 (dealer blackjack)

# TODO: fix and finish this function, possibly by refactoring into two or more functions
# it needs to either recurse or backtrack because we're walking a tree of possibilities

def compute_dealer_odds(dealer_up_card):
    dealer_odds = {final_total: 0 for final_total in [-1, -2] + range(17,22)}
    for (dealer_down_card, odds) in next_card():
        if dealer_up_card == 10:
            # TODO check for blackjack
            pass
        if dealer_up_card == 1:
            # TODO check for blackjack
            # TODO handle soft ace as a special case
            pass

        dealer_cards = [(dealer_up_card, 1), (dealer_down_card, odds)]
        while sum([_[0] for _ in dealer_cards]) <= 16:
            action = HIT
            for (dealer_card, odds) in next_card():
                dealer_cards += (dealer_card, odds)
        if sum(dealer_cards) > 21:
            # TODO handle dealer bust
        # TODO handle soft 17 either here or in (dealer_up_card == 1) above
        action = STAND

dealer_odds = [(dealer_up_card, compute_dealer_odds(dealer_up_card) for dealer_up_card in range(1,10)]

print(dealer_odds)
