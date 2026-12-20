# Blackjack Trainer

A mobile-first blackjack trainer for Hi-Lo card counting. There is no betting.
After each hand it quizzes you on the number of cards seen, the running count and (optionally) the aces seen,
and it grades every playing decision against basic strategy.

The app is plain static HTML/CSS/JS in `www/`, with no build step:

| File | Purpose |
|------|---------|
| `www/index.html` | Launch page: decks (1/2/4/6/8), always use 4+ deck strategy (default on: grade and chart with the multi-deck tables whatever the deck count), dealer hits soft 17, track total count (the cards-seen quiz), track aces (the aces-seen quiz, default off), basic-strategy feedback. Settings are remembered in `localStorage`. |
| `www/play.html`  | The table. Settings arrive in the query string (`?decks=1&multi=1&h17=1&seen=1&aces=1&bs=1`; an unchecked box is simply absent). |
| `www/chart.html` | Basic-strategy chart (H/S/DH/DS/SP grid; DH = double else hit, DS = double else stand) filling the whole screen, for the deck count and S17/H17 rule passed in the query string (`?decks=6&h17=1`), generated at load time from `strategyCode()` in `strategy.js`, the same table `basicStrategy()` grades the trainer against. Linked from the launch page with its current deck/H17 choices; no controls of its own. |
| `www/drill.html` | Chart drill: the same chart layout, blank. Starting top-left, each cell in turn shows `?` and waits for the right H/S/SP/DH/DS button along the bottom; a wrong button shakes the cell red and it stays there. Ends with a count of wrong taps and an Again button. Same query string as the chart; linked from the launch page under the chart link. |
| `www/game.js`    | Shoe, dealing, the hand flow, the count quizzes and the summary. |
| `www/quiz.js`    | Answer windows for the count quizzes (`window5()`, `aceChoices()`): pure functions, tested in node, `window.BJQuiz` in the browser. |
| `www/strategy.js`| `chartRows()` (the chart's row layout, shared by `chart.html` and `drill.html`) and the basic-strategy tables (1 deck / 2 decks / 4+ decks, S17 or H17, DAS). Works in the browser (`window.BJ`) and in node (`require`). |
| `www/style.css`  | Styles. Cards are drawn with CSS, so no images are needed. |

`archive/` holds the 1990s Freesoft Casino (C CGI). It is kept for reference only and the app doesn't use it.

## Deploy

```
sudo ln -s ~/blackjack/www /var/www/html/blackjack
```

Then browse to `http://<host>/blackjack/`.

## Rules implemented

- Deal order: player, dealer up card, player, dealer hole card.
- The dealer peeks with an A or a ten-value card up. If the dealer has blackjack, it's turned over and the hand ends.
  If the player has a natural, the hand ends at once and the hole card is turned over.
- If you bust (all hands, after splits), the hole card is turned over but the dealer doesn't draw.
- Double on any first two cards, including after a split. Split only same-rank pairs (K-K yes, K-Q no), up to 4 hands. Split aces get one card each, but if that card is another ace the hand may be re-split (still up to 4 hands); a split-aces hand can only stand or split.
- No surrender, no insurance.

## Counting

- A card counts when it becomes face up. The hole card counts when it's revealed.
- Hi-Lo: 2–6 = +1, 7–9 = 0, T/J/Q/K/A = −1.
- After each hand the quizzes run in order: cards seen (if "Track total count"), running count,
  aces seen (if "Track aces"). Aces are counted by the same face-up rule as Hi-Lo.
- Each quiz offers 5 consecutive numbers with the correct answer in a random slot.
  For the cards-seen quiz the range never goes below 0.
- The aces-seen quiz is fixed at 0 1 2 3 4 while that can hold the answer: always for a single deck,
  up to 2 aces seen for more decks. From the third ace (multi-deck) it slides like the others, never below 0
  and never above the aces in the shoe (4 per deck). If a mid-hand reshuffle pushes the answer past that,
  the answer itself becomes the ceiling, so the window slides just far enough (single deck, 5 aces → 1–5).
- When the shoe runs out mid-hand, a fresh shoe is shuffled in to finish that hand and the counts keep going.
  After that hand's quizzes the session ends with a summary.

## Basic strategy

The tables are the standard total-dependent charts. Composition-dependent exceptions are not modelled.
During play the history under the cards shows ✓/✗ and the action taken (plus "; should have X" when wrong), count answers show just the label when right and the correct value when wrong. The end-of-shoe summary lists each strategy mistake with the situation and the correct play (from `describe()` in `game.js`).

## Tests

```
cd ~/blackjack && node --test
```

`test/strategy.test.js` covers the pair rule and spot-checks the basic-strategy tables.
`test/quiz.test.js` covers the quiz answer windows (bounds, every slot reachable, the aces-seen rule).

## Caching

nginx sends no Cache-Control, so phones may keep stale JS/CSS. The HTML links carry `?v=<timestamp>`;
run `tools/bump-version.sh` before committing any change to `www/*.js` or `www/*.css`.

## Debugging

`window.__bj` exposes the game state (e.g. `__bj.seen`, `__bj.rc`, `__bj.aces`) in the browser console.
