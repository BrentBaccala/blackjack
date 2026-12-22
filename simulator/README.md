# Blackjack simulator

`simulator.py` plays one shoe of the trainer's game with machine players only and prints the trainer's log,
with each action in place of the check mark. It needs only Python 3.

```
./simulator.py -p 3 -d 2 -n 75 --seed 1
```

```
Round 1
Seat 3: Hit
Seat 2: Double
Seat 1: Stand
11-plus-2-and-none
...
```

The last line of each round is the running score, in the trainer's format: cards seen so far, Hi-Lo running count,
aces seen so far. Hands with nothing to decide (naturals, or any hand when the dealer has blackjack) have no action lines.

| Option | Meaning |
|---|---|
| `-p`, `--players N` | Players, 1–7 (default 1). Seats are numbered from the left; the highest number plays first, as in the trainer. With one player the seat isn't named. |
| `-d`, `--decks N` | Decks in the shoe, 1–8 (default 6). |
| `-n`, `--penetration PCT` | Percentage of the shoe dealt before the cut card. The round that reaches it is the last. Default 100: play until the shoe runs out, like the trainer. |
| `--s17` | Dealer stands on soft 17 (default: hits). |
| `--exact-strategy` | With 1 or 2 decks, play the strategy for that many decks (default: the 4+ deck strategy, like the trainer). |
| `--seed N` | Shuffle seed, to replay the same shoe. |

If the shoe runs out during a round, a fresh one is shuffled in to finish it and the counts keep going, as in the trainer.
The rules are in `../README.md`.

## Tests

```
python3 -m unittest discover ~/blackjack/simulator
```

The rules and strategy are a Python copy of those in `../www`, so the tests compare the two (needs node):
the strategy for every two- and three-card hand, and the logs of whole shoes played by the real `game.js`
(`trainer_log.js` runs it without a browser).
