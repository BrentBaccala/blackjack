# Blackjack Trainer

A mobile-first blackjack trainer for Hi-Lo card counting. There is no money: the bet and insurance prompts are quizzes.
After each hand it quizzes you on the number of cards seen, the running count and (optionally) the aces seen,
and it grades every playing decision against basic strategy.

The app is plain static HTML/CSS/JS in `www/`, with no build step:

| File | Purpose |
|------|---------|
| `www/index.html` | Launch page: decks (1/2/4/6/8), table configuration (five seat buttons below the decks; each tap cycles – empty → M machine player → H you; default `--H--`; Deal is disabled with a hint while every seat is empty), always use 4+ deck strategy (default on: grade and chart with the multi-deck tables whatever the deck count), dealer hits soft 17 (default on), track total count (the cards-seen quiz), track aces (the aces-seen quiz, default on), show score after each round (default off), query user for round score (default off), basic-strategy feedback, 1s timer on busts (default off), prompt for bet and prompt for insurance (default off, see Bet and insurance). Settings, including the seats, are remembered in `localStorage`. |
| `www/ace_strategy_H17.pdf` | Symlink to the H17 poster in `sage/`, linked from the launch page under "Advanced Strategy"; a re-exported poster is picked up by itself (run `tools/bump-version.sh` so browsers fetch it). |
| `www/play.html`  | The table. Settings arrive in the query string (`?decks=1&seats=-MHM-&multi=1&h17=1&seen=1&aces=1&rscore=1&rquiz=1&bs=1&bustfade=1&bet=1&ins=1`; an unchecked box is simply absent). `rscore=1` logs the running score after each round (and the round score, with `rquiz=1`), `rquiz=1` asks for it (see Counting). `seats` is 5 characters `-`/`M`/`H`, seat 1 (screen left) to seat 5 (screen right); a missing or invalid value, or one with every seat empty, means `--H--`. |
| `www/chart.html` | Basic-strategy chart (H/S/DH/DS/SP grid; DH = double else hit, DS = double else stand) filling the whole screen, for the deck count and S17/H17 rule passed in the query string (`?decks=6&h17=1`), generated at load time from `strategyCode()` in `strategy.js`, the same table `basicStrategy()` grades the trainer against. Linked from the launch page with its current deck/H17 choices; no controls of its own. |
| `www/drill.html` | Chart drill: the same chart layout, blank. Starting top-left, each cell in turn shows `?` and waits for the right H/S/SP/DH/DS button along the bottom; a wrong button shakes the cell red and it stays there. Ends with a count of wrong taps and an Again button. Same query string as the chart; linked from the launch page under the chart link. |
| `www/game.js`    | Shoe, dealing, the hand flow (all seats), the count quizzes and the summary. |
| `www/table.js`   | Table configuration (`parseSeats()`, `cycleSeat()`, `dealOrder()`, `dealSequence()`), per-seat split cap and allowed actions, the machine players' decision (`machineAction()`), the dealer's draw rule, hand results and the seated-layout card width: pure functions, tested in node, `window.BJTable` in the browser. |
| `www/quiz.js`    | Answer windows for the count quizzes (`window5()`, `aceChoices()`, `roundAceChoices()`) and the round-score string (`roundScore()`): pure functions, tested in node, `window.BJQuiz` in the browser. |
| `www/advanced.js`| The bet and insurance decisions: `trueCounts()`, `gameEV()` (EV of the game by true count and ace density), `betHigh()`, `insure()`: pure functions, tested in node, `window.BJAdvanced` in the browser. |
| `www/strategy.js`| `chartRows()` (the chart's row layout, shared by `chart.html` and `drill.html`) and the basic-strategy tables (1 deck / 2 decks / 4+ decks, S17 or H17, DAS). Works in the browser (`window.BJ`) and in node (`require`). |
| `www/style.css`  | Styles. Cards are drawn with CSS, so no images are needed. |

`archive/` holds the 1990s Freesoft Casino (C CGI). It is kept for reference only and the app doesn't use it.

`simulator/` is a command-line Python version with machine players only; see its README.

## Deploy

**samsung (LAN):** `/var/www/html/blackjack` is a symlink to `~/blackjack/www`, so changes are live at once at
`http://<host>/blackjack/`.

**https://freesoft.org/blackjack** (u24, Apache behind CloudFront): a clone of this repo in `/var/www/blackjack`,
with `/var/www/html/blackjack` a symlink to its `www/`. To publish what is on `master`:

```
git push
ssh ubuntu@u24.freesoft.org git -C /var/www/blackjack pull --ff-only
aws cloudfront create-invalidation --distribution-id E24PEBOCRPD65L --paths '/blackjack/*'
```

CloudFront keeps pages for up to a day without the invalidation. The clone pulls with a read-only deploy key.
The 1990s casino that used to be there is in `/var/www/blackjack-1990s` on u24, outside the web root.

## Rules implemented

- Seats: up to five, seat 1 on the left of the screen … seat 5 on the right. The dealer deals clockwise from
  the dealer's left, i.e. from the rightmost occupied seat (first base) to the leftmost (third base):
  each seat a card face up, dealer up card, each seat a second card, dealer hole card. The seats then act in the same order.
  With one seat (e.g. the default `--H--`) this is the old order: player, dealer up card, player, dealer hole card.
- **M** seats are machine players: they play basic strategy (`machineAction()`, the same `basicStrategy()` and
  decks/multi/H17 settings the trainer grades against), including doubles and splits, with a short pause per action.
  Their decisions are not graded. With only M seats you watch the machines play and answer the count quizzes
  after each round (and the bet and insurance prompts, if on); the summary then has no Strategy row.
- **H** seats are yours: you play every H seat in turn, including its splits. Every human decision is graded; with more than
  one H seat the history lines, the action prompt and the summary's mistake list name the seat (`Seat 3: Hit; should have Stand`).
- The dealer peeks with an A or a ten-value card up. If the dealer has blackjack, it's turned over and the hand ends
  (a seat with a natural pushes, the rest lose). A natural is paid at once and skipped in play; if every seat has one,
  the hole card is turned over and the hand ends.
- The dealer draws only if at least one hand at any seat (human or machine) is neither busted nor a natural;
  otherwise the hole card is turned over and the dealer doesn't draw. Results show per hand.
- Double on any first two cards, including after a split. Split only same-rank pairs (K-K yes, K-Q no), up to 4 hands per seat. Split aces get one card each, but if that card is another ace the hand may be re-split (still up to 4 hands); a split-aces hand can only stand or split.
- No surrender (the Advanced Strategy Chart shows it; see Bet and insurance). Insurance is only a quiz.
- **1s timer on busts** (`bustfade=1`): when any hand busts (yours, a split hand, a machine player's, or the dealer's),
  its cards stay up for one second and are then taken off the table; play continues straight after.
  Its place shows **Bust**. Without the option busted cards stay until the round ends.

The seated layout (more than one occupied seat) stacks each hand's cards in a downward cascade and shares the width
between seats in proportion to their hands (`seatCardWidth()`), so five seats with splits fit a 390 px phone.

## Counting

- A card counts when it becomes face up. The hole card counts when it's revealed.
  Every seat's cards count, machine players' included; cards taken away by the bust timer were already counted.
- Hi-Lo: 2–6 = +1, 7–9 = 0, T/J/Q/K/A = −1.
- After each hand (once per round, after all seats and the dealer) the quizzes run in order: the three round-score quizzes (if "Query user for round score"), cards seen (if "Track total count"), running count,
  aces seen (if "Track aces"). Aces are counted by the same face-up rule as Hi-Lo.
- Each quiz offers 5 consecutive numbers with the correct answer in a random slot.
  For the cards-seen quiz the range never goes below 0.
- The aces-seen quiz is fixed at 0 1 2 3 4 while that can hold the answer: always for a single deck,
  up to 2 aces seen for more decks. From the third ace (multi-deck) it slides like the others, never below 0
  and never above the aces in the shoe (4 per deck). If a mid-hand reshuffle pushes the answer past that,
  the answer itself becomes the ceiling, so the window slides just far enough (single deck, 5 aces → 1–5).
- **Round score**: the cards of the round just played, i.e. every card turned face up during the round at every seat
  and the dealer (the hole card once revealed; busted hands taken away by the bust timer still count; a mid-round
  reshuffle doesn't reset it). Written `TOTAL` + the round's Hi-Lo sum + `-and-` + the aces, with the sum as `-plus-N`/`-minus-N`
  or `-even` when 0, and the aces as a number or `none` when 0 (`roundScore()` in `quiz.js`):
  `5-plus-1-and-none` (5 cards, +1, no aces), `7-even-and-1`, `6-minus-2-and-2`.
  - **Query user for round score** (`rquiz=1`): three extra quizzes before the others — "Cards this round?"
    (window like cards seen, never below 0), "Count this round?" (like the running count) and "Aces this round?"
    (fixed 0–4 unless the answer is above 4, then it slides just far enough). Same buttons, grading and history
    as the other quizzes (history labels Round cards / Round count / Round aces); each has its own summary row.
  - **Show score after each round** (`rscore=1`): after all the quizzes, the history gets the running score (cards seen
    so far, running count, aces seen so far) in the same format, as an ungraded line in gold italics: `31-minus-2-and-3`.
    With "Query user for round score" also on, it gets two lines, the round score and the running score:
    `Round: 5-plus-1-and-none` and `Running: 31-minus-2-and-3`.
- When the shoe runs out mid-hand, a fresh shoe is shuffled in to finish that hand and the counts keep going.
  After that hand's quizzes the session ends with a summary: a "Shoe Complete" block at the end of the history,
  which can still be scrolled back through, with the table cleared and a "Deal another shoe" button in place of the action buttons. A new round is dealt whenever the shoe isn't empty
  (no cut card), so with several seats the last round usually finishes from a fresh shoe.

## Bet and insurance

Two optional yes/no prompts, graded against the two large graphs on the Advanced Strategy Chart. Neither changes the play.

- **Prompt for bet** (`bet=1`): Low or High, before each hand is dealt. High is right where the graph "Overall EV of the game"
  has the player ahead, for the S17/H17 rule in use. If the insurance prompt is on too, that includes the
  "player ahead with surrender or insurance" region; if not, there's no insurance in the game and that region is Low.
  The trainer has no surrender, so the chart's regions that need it ("player ahead with surrender" and
  "with surrender and insurance") are always Low.
- **Prompt for insurance** (`ins=1`): Decline or Accept, once per round when the dealer shows an ace, after the deal and
  before the dealer peeks. Accept is right when the true count is above 2 × ace density − 16/3, the line in the graph "Insurance".
- Both use the exact Hi-Lo true count (running count / decks remaining) and ace density (aces remaining / decks remaining)
  from the face-up cards, not rounded to whole or half decks. A wrong answer shows them:
  `✗ Bet low; should be high (true count +1.8, ace density 4.6)`.
- The EV is computed at the exact counts by `gameEV()` in `advanced.js`, with the chart's card model, rather than read off
  the drawn curves, so it also covers counts beyond the edges of the chart. It can include late surrender
  (`surrender: true`), which the trainer doesn't use. The tests compare it with the EV tables in `sage/ace_strategy_*.out`.
- The summary has a row for each.

## Basic strategy

The tables are the standard total-dependent charts. Composition-dependent exceptions are not modelled.
During play the history, in a scrollable box under the cards (the whole shoe is kept; it follows the newest line unless you scroll up to read), shows ✓/✗ and the action taken (plus "; should have X" when wrong), count answers show just the label when right and the correct value when wrong. The end-of-shoe summary, the history's last block, lists each strategy mistake with the situation and the correct play (from `describe()` in `game.js`).

## Tests

```
cd ~/blackjack && node --test
```

`test/strategy.test.js` covers the pair rule and spot-checks the basic-strategy tables.
`test/advanced.test.js` checks the EV of the game against the solution behind the chart, and the insurance line and true counts.
`test/quiz.test.js` covers the quiz answer windows (bounds, every slot reachable, the aces-seen and aces-this-round rules)
and the round-score format.
`test/table.test.js` covers seat parsing and cycling, deal order, the per-seat split cap, machine decisions,
the dealer's draw rule, hand results and the seated card width.
`simulator/test_simulator.py` replays shoes from the real `www/game.js` in the simulator; run it after changing the
rules, the strategy or the log in `www/` (`python3 -m unittest discover simulator`).

## Caching

nginx sends no Cache-Control, so phones may keep stale JS/CSS. The HTML links carry `?v=<timestamp>`;
run `tools/bump-version.sh` before committing any change to `www/*.js` or `www/*.css`.

## Debugging

`window.__bj` exposes the game state (e.g. `__bj.seen`, `__bj.rc`, `__bj.aces`, and `__bj.round` = `{seen, rc, aces}` for the current round) in the browser console;
`__bj.seats` is the table configuration, `__bj.hands` every hand in playing order (each with its `seat`, 0-based),
`__bj.bySeat` the hands grouped by seat number (1-based).

For browser tests, a "rigged shoe" forces the cards: `page.addInitScript` defines a setter for `window.__bj`
that replaces the top of `S.shoe` (cards are popped from the end) before the first deal.
