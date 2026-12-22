#!/usr/bin/env python3
"""Play one shoe of blackjack with machine players and print the trainer's log.

The game is the one in ../www (game.js, table.js, strategy.js): same rules,
dealing order, basic strategy and Hi-Lo counting.  See README.md.
"""
import argparse
import random

RANKS = ['A', '2', '3', '4', '5', '6', '7', '8', '9', 'T', 'J', 'Q', 'K']
MAX_HANDS = 4                 # split cap, per seat
MAX_PLAYERS = 7
ACTION_NAME = {'H': 'Hit', 'S': 'Stand', 'D': 'Double', 'P': 'Split'}


# ---------- cards ----------

def card_value(rank):
    return 11 if rank == 'A' else 10 if rank in 'TJQK' else int(rank)


def hi_lo(rank):
    v = card_value(rank)
    return 1 if v <= 6 else -1 if v >= 10 else 0


def hand_total(cards):
    """(total, soft)"""
    total = sum(map(card_value, cards))
    aces = cards.count('A')
    while total > 21 and aces:
        total -= 10
        aces -= 1
    return total, aces > 0


def is_blackjack(cards):
    return len(cards) == 2 and hand_total(cards)[0] == 21


def is_pair(cards):
    """Two cards of the same rank: K-K yes, K-Q no."""
    return len(cards) == 2 and cards[0] == cards[1]


# ---------- basic strategy (www/strategy.js) ----------
# `up` is the dealer's up card as a value, 2..11 (11 = ace).

def pair_action(v, up, decks):
    """'P' split, 'S' stand, or None: play the pair as a total."""
    if v in (11, 8):
        return 'P'
    if v == 9:
        return 'S' if up in (7, 10, 11) else 'P'
    if v == 7:
        if decks <= 2 and up == 8:
            return 'P'
        if decks == 1 and up == 10:
            return 'S'
        return 'P' if up <= 7 else None
    if v == 6:
        return 'P' if up <= (6 if decks > 2 else 7) else None
    if v == 4:
        return 'P' if (4 if decks == 1 else 5) <= up <= 6 else None
    if v == 3:
        return 'P' if up <= (8 if decks == 1 else 7) else None
    if v == 2:
        return 'P' if up <= 7 else None
    return None               # tens and fives


def hard_action(t, up, decks, h17):
    if t >= 17:
        return 'S'
    if t >= 13:
        return 'S' if up <= 6 else 'H'
    if t == 12:
        return 'S' if 4 <= up <= 6 else 'H'
    if t == 11:
        return 'H' if up == 11 and decks > 2 and not h17 else 'D'
    if t == 10:
        return 'D' if up <= 9 else 'H'
    if t == 9:
        return 'D' if (3 if decks > 2 else 2) <= up <= 6 else 'H'
    if t == 8 and decks == 1:
        return 'D' if up in (5, 6) else 'H'
    return 'H'


def soft_action(t, up, decks, h17):
    if t >= 20:
        return 'S'
    if t == 19:
        return 'Ds' if up == 6 and (h17 or decks == 1) else 'S'
    if t == 18:
        if (2 if h17 else 3) <= up <= 6:
            return 'Ds'
        if up in (2, 7, 8) or (up == 11 and decks == 1 and not h17):
            return 'S'
        return 'H'
    if t == 17:
        return 'D' if (2 if decks == 1 else 3) <= up <= 6 else 'H'
    if t in (15, 16):
        return 'D' if 4 <= up <= 6 else 'H'
    if t in (13, 14):
        return 'D' if (4 if decks == 1 else 5) <= up <= 6 else 'H'
    return 'H'                # soft 12: aces that can't be split


def basic_strategy(cards, up_rank, decks, h17, can_double, can_split):
    """The play to make: 'H', 'S', 'D' or 'P'."""
    up = card_value(up_rank)
    code = None
    if can_split and is_pair(cards):
        code = pair_action(card_value(cards[0]), up, decks)
    if code is None:
        total, soft = hand_total(cards)
        code = (soft_action if soft else hard_action)(total, up, decks, h17)
    if code == 'D':
        return 'D' if can_double else 'H'
    if code == 'Ds':
        return 'D' if can_double else 'S'
    return code


# ---------- the game ----------

def combined_count(cards, count, aces):
    """Cards seen, Hi-Lo count and aces seen, e.g. '31-minus-2-and-3'."""
    c = f'-plus-{count}' if count > 0 else f'-minus-{-count}' if count < 0 else '-even'
    return f'{cards}{c}-and-{aces or "none"}'


class Hand:
    def __init__(self, seat, cards=(), from_split=False):
        self.seat = seat
        self.cards = list(cards)
        self.from_split = from_split
        self.split_aces = from_split and self.cards == ['A']
        self.done = False


class Game:
    """One shoe.  Every line of the log is passed to `log`.

    The shoe is a list of ranks dealt from its end; `new_shoe` makes one.
    The round in which the cut card is reached is the last one.
    """

    def __init__(self, players=1, decks=6, penetration=1.0, h17=True,
                 strategy_decks=None, new_shoe=None, rng=random, log=print):
        self.players, self.decks, self.h17, self.log = players, decks, h17, log
        self.strategy_decks = strategy_decks or max(4, decks)
        self.rng = rng
        self.new_shoe = new_shoe or self.shuffled_shoe
        self.shoe = self.new_shoe()
        self.cut = max(1, round(penetration * len(self.shoe)))   # cards dealt before the cut card
        self.dealt = 0
        self.seen = self.count = self.aces = 0
        self.rounds = 0

    def shuffled_shoe(self):
        shoe = RANKS * (4 * self.decks)
        self.rng.shuffle(shoe)
        return shoe

    # A card counts when it is seen, which for the hole card is later.
    def draw(self, face_up=True):
        if not self.shoe:                   # ran out mid-round
            self.shoe = self.new_shoe()
        card = self.shoe.pop()
        self.dealt += 1
        if face_up:
            self.see(card)
        return card

    def see(self, card):
        self.seen += 1
        self.count += hi_lo(card)
        self.aces += card == 'A'

    def play_shoe(self):
        while self.dealt < self.cut:
            self.play_round()

    def play_round(self):
        self.rounds += 1
        self.log(f'Round {self.rounds}')
        self.play_hands()
        self.log(combined_count(self.seen, self.count, self.aces))

    def play_hands(self):
        # Seats are numbered from the left; the rightmost is dealt to, and plays, first.
        self.hands = [Hand(seat) for seat in range(self.players, 0, -1)]
        for h in self.hands:
            h.cards.append(self.draw())
        dealer = [self.draw()]
        for h in self.hands:
            h.cards.append(self.draw())
        dealer.append(self.draw(face_up=False))

        contested = False                   # some hand is neither a natural nor busted
        if not is_blackjack(dealer):        # the dealer peeks
            i = 0
            while i < len(self.hands):      # splits insert hands as we go
                h = self.hands[i]
                if not is_blackjack(h.cards) or h.from_split:
                    self.play_hand(i, dealer[0])
                    contested |= hand_total(h.cards)[0] <= 21
                i += 1
        self.see(dealer[1])
        if contested:
            while self.dealer_hits(dealer):
                dealer.append(self.draw())

    def dealer_hits(self, cards):
        total, soft = hand_total(cards)
        return total < 17 or (total == 17 and soft and self.h17)

    def can_split(self, h):
        return is_pair(h.cards) and sum(x.seat == h.seat for x in self.hands) < MAX_HANDS

    def deal_to_split(self, h):
        """The second card of a split hand.  Split aces get only that card,
        though another ace may be split again."""
        h.cards.append(self.draw())
        h.done = not self.can_split(h) if h.split_aces else hand_total(h.cards)[0] == 21

    def play_hand(self, i, up):
        h = self.hands[i]
        if len(h.cards) == 1:               # second hand of a split
            self.deal_to_split(h)
        while not h.done:
            action = basic_strategy(h.cards, up, self.strategy_decks, self.h17,
                                    can_double=len(h.cards) == 2 and not h.split_aces,
                                    can_split=self.can_split(h))
            tag = f'Seat {h.seat}: ' if self.players > 1 else ''
            self.log(tag + ACTION_NAME[action])
            if action == 'S':
                h.done = True
            elif action == 'P':
                self.hands.insert(i + 1, Hand(h.seat, [h.cards.pop()], from_split=True))
                h.from_split = True
                h.split_aces = h.cards == ['A']
                self.deal_to_split(h)
            else:
                h.cards.append(self.draw())
                h.done = action == 'D' or hand_total(h.cards)[0] >= 21

    def summary(self):
        def n(k, word):
            return f'{k} {word}' + ('' if k == 1 else 's')
        return (f'{n(self.decks, "deck")}, {n(self.players, "player")}, {n(self.rounds, "hand")}, '
                f'{n(self.seen, "card")} seen, {n(self.aces, "ace")}. '
                f'Final running count {self.count:+d}.'.replace('+0.', '0.'))


# ---------- command line ----------

def int_in(lo, hi):
    def parse(s):
        n = int(s)
        if not lo <= n <= hi:
            raise argparse.ArgumentTypeError(f'must be {lo} to {hi}')
        return n
    parse.__name__ = 'number'
    return parse


def percent(s):
    p = float(s.rstrip('%'))
    if not 1 <= p <= 100:
        raise argparse.ArgumentTypeError('must be a percentage, 1 to 100')
    return p / 100


def main():
    ap = argparse.ArgumentParser(
        description="Play one shoe of blackjack with basic-strategy machine players and print the trainer's log.")
    ap.add_argument('-p', '--players', type=int_in(1, MAX_PLAYERS), default=1, metavar='N',
                    help=f'number of players, 1 to {MAX_PLAYERS} (default 1)')
    ap.add_argument('-d', '--decks', type=int_in(1, 8), default=6, metavar='N',
                    help='decks in the shoe, 1 to 8 (default 6)')
    ap.add_argument('-n', '--penetration', type=percent, default=1.0, metavar='PCT',
                    help='percentage of the shoe dealt before the cut card; the round that reaches it '
                         'is the last (default 100: until the shoe runs out, like the trainer)')
    ap.add_argument('--s17', action='store_true', help='dealer stands on soft 17 (default: hits)')
    ap.add_argument('--exact-strategy', action='store_true',
                    help='with 1 or 2 decks, play the strategy for that many decks '
                         '(default: the 4+ deck strategy, like the trainer)')
    ap.add_argument('--seed', type=int, metavar='N', help='shuffle seed, to replay the same shoe')
    a = ap.parse_args()

    game = Game(a.players, a.decks, a.penetration, h17=not a.s17,
                strategy_decks=a.decks if a.exact_strategy else None, rng=random.Random(a.seed))
    game.play_shoe()
    print()
    print(game.summary())


if __name__ == '__main__':
    try:
        main()
    except BrokenPipeError:           # e.g. piped into head
        import os
        import sys
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
