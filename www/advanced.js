// The betting and insurance decisions, from the two graphs on the Advanced
// Strategy chart: "Overall EV of the game" and "Insurance".  Both are functions
// of x, the Hi-Lo true count, and y, the ace density (aces per deck remaining).
//
// The chart's curves are drawn from the exact solution in ../sage, for y up to
// 10; late in a single deck the counts go well past that.  So instead of
// copying the curves, gameEV() works out the EV at the given (x, y) in floating
// point with the same card model and rules (see ../sage/ace_strategy.sage):
// infinite deck, double after split, split as often as you like, split aces get
// one card but may be re-split, dealer peeks, blackjack pays 3:2.
// test/advanced.test.js checks it against the solution's EV tables.
//
// Pure functions: window.BJAdvanced in the browser, require() in node.

(function (global) {
  'use strict';

  // True count and ace density from the running counts.  When the shoe runs out
  // mid-hand the counts keep going into a fresh one; every whole shoe seen adds
  // nothing to the Hi-Lo count and 4 aces per deck to the aces.
  function trueCounts(decks, seen, rc, aces) {
    const shoes = Math.floor(seen / (52 * decks));
    const left = decks - (seen - 52 * decks * shoes) / 52;       // decks remaining
    return { x: rc / left, y: (4 * decks * (shoes + 1) - aces) / left };
  }

  // Probabilities of a card worth 1 (ace), 2, ..., 10 (any of the four ten
  // ranks).  Extreme counts at the very end of a shoe can ask for less than no
  // cards of some rank; those are taken as none.
  function cardOdds(x, y) {
    const p = [0, y];
    for (let v = 2; v <= 6; v++) p[v] = 4 - x / 10;
    for (let v = 7; v <= 9; v++) p[v] = 4;
    p[10] = 20 + x / 2 - y;
    for (let v = 1; v <= 10; v++) p[v] = Math.max(0, p[v]);
    const sum = p.reduce((a, b) => a + b);
    return p.map(q => q / sum);
  }

  // Hands are [hard total (aces as 1), has an ace].
  const best = (hard, ace) => (ace && hard <= 11 ? hard + 10 : hard);

  // Dealer's final totals with `up` showing, given no blackjack: d[17..21], and
  // d[22] for a bust.
  function dealerOdds(p, up, h17) {
    const d = new Array(23).fill(0);
    function draw(hard, ace, prob) {
      const t = best(hard, ace);
      if (t > 21) { d[22] += prob; return; }
      if (t >= 17 && !(t === 17 && h17 && hard === 7)) { d[t] += prob; return; }
      for (let v = 1; v <= 10; v++) if (p[v]) draw(hard + v, ace || v === 1, prob * p[v]);
    }
    const bj = up === 1 ? 10 : up === 10 ? 1 : 0;        // the hole card that isn't there
    const rest = 1 - (bj ? p[bj] : 0);
    for (let v = 1; v <= 10; v++)
      if (v !== bj && p[v]) draw(up + v, up === 1 || v === 1, p[v] / rest);
    return d;
  }

  // EV of a round, per unit bet, before the cards are dealt.  insurance: also
  // take insurance whenever it pays.  surrender: late surrender is offered (the
  // chart shows it; the trainer has none, so it doesn't pass this).
  function gameEV(x, y, opts) {
    const p = cardOdds(x, y);
    let ev = 0;
    for (let up = 1; up <= 10; up++) {
      if (!p[up]) continue;
      const dealerBJ = up === 1 ? p[10] : up === 10 ? p[1] : 0;
      const natural = 2 * p[1] * p[10];
      ev += p[up] * dealerBJ * (natural - 1);
      if (dealerBJ < 1) ev += p[up] * (1 - dealerBJ) * (1.5 * natural + playEV(p, up, opts.h17, opts.surrender));
    }
    if (opts.insurance) ev += p[1] * Math.max(0, 3 * p[10] - 1) / 2;
    return ev;
  }

  // EV of playing every two-card hand but the naturals, weighted by its odds,
  // against `up` when the dealer has no blackjack.
  function playEV(p, up, h17, surrender) {
    const d = dealerOdds(p, up, h17);
    const stands = [];
    for (let t = 0; t <= 21; t++) {
      stands[t] = d[22];
      for (let s = 17; s <= 21; s++) stands[t] += t > s ? d[s] : t < s ? -d[s] : 0;
    }
    const stand = (hard, ace) => (hard > 21 ? -1 : stands[best(hard, ace)]);
    const memo = {};
    function hit(hard, ace) {
      const key = hard * 2 + (ace ? 1 : 0);
      if (key in memo) return memo[key];
      let e = 0;
      for (let v = 1; v <= 10; v++) {
        if (!p[v]) continue;
        const h = hard + v, a = ace || v === 1;
        e += p[v] * (h > 21 ? -1 : Math.max(stand(h, a), hit(h, a)));
      }
      return (memo[key] = e);
    }
    function twoCards(a, b) {                 // stand, hit or double
      const hard = a + b, ace = a === 1 || b === 1;
      let dbl = 0;
      for (let v = 1; v <= 10; v++) dbl += p[v] * stand(hard + v, ace || v === 1);
      return Math.max(stand(hard, ace), hit(hard, ace), 2 * dbl);
    }
    // EV of splitting a pair of v: twice one hand, whose second card may pair
    // it again.  Each pass allows one more split.
    function split(v) {
      const pair = v === 10 ? p[10] / 4 : p[v];           // ten ranks don't mix
      const one = w => (v === 1 ? stand(1 + w, true) : twoCards(v, w));
      let others = 0;
      for (let w = 1; w <= 10; w++) others += (w === v ? p[w] - pair : p[w]) * one(w);
      let hand = others + pair * one(v);
      for (let i = 0; i < 30; i++) hand = others + pair * Math.max(one(v), 2 * hand);
      return 2 * hand;
    }
    // the first two cards can be given up for half the bet
    const first = ev => (surrender ? Math.max(ev, -0.5) : ev);
    let ev = 0;
    for (let a = 1; a <= 10; a++) {
      if (!p[a]) continue;
      for (let b = a + 1; b <= 10; b++)
        if (p[b] && !(a === 1 && b === 10)) ev += 2 * p[a] * p[b] * first(twoCards(a, b));
      const pair = a === 10 ? p[a] / 4 : p[a], plain = twoCards(a, a);
      ev += p[a] * (pair * first(Math.max(plain, split(a))) + (p[a] - pair) * first(plain));
    }
    return ev;
  }

  // Bet high where the player is ahead.
  const betHigh = (c, opts) => gameEV(c.x, c.y, opts) > 0;

  // The insurance graph is a straight line.  On the line the bet is even.
  function insuranceIndex(y) { return 2 * y - 16 / 3; }
  const insure = c => c.x > insuranceIndex(c.y) + 1e-9;

  const signed1 = v => {
    const s = Math.abs(v).toFixed(1);
    return s === '0.0' ? '0.0' : (v < 0 ? '\u2212' : '+') + s;
  };
  // 'true count +1.8, ace density 4.6'
  const describeCounts = c => 'true count ' + signed1(c.x) + ', ace density ' + c.y.toFixed(1);

  const api = { trueCounts, cardOdds, gameEV, betHigh, insuranceIndex, insure, describeCounts };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else global.BJAdvanced = api;
})(this);
