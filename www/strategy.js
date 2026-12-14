// Basic strategy for blackjack: S17 or H17, double after split allowed,
// no surrender, dealer peeks for blackjack.  Total-dependent tables (the
// standard published charts), with separate variants for 1 deck, 2 decks and
// 4+ decks.  Composition-dependent exceptions are not modelled.
//
// Dealer up card is given as a value 2..11 (11 = Ace).
// Result is one of 'H' (hit), 'S' (stand), 'D' (double), 'P' (split).

(function (global) {
  'use strict';

  function deckClass(decks) {
    if (decks <= 1) return 'single';
    if (decks === 2) return 'double';
    return 'multi';
  }

  function inRange(up, lo, hi) { return up >= lo && up <= hi; }

  // Returns 'P' (split), 'S' (stand instead of splitting), or null (play as a total).
  function pairAction(v, up, dc) {
    switch (v) {
      case 11: return 'P';
      case 10: return null;
      case 9:  return (inRange(up, 2, 6) || up === 8 || up === 9) ? 'P' : 'S';
      case 8:  return 'P';
      case 7:
        if (dc === 'multi') return inRange(up, 2, 7) ? 'P' : null;
        if (inRange(up, 2, 8)) return 'P';
        if (dc === 'single' && up === 10) return 'S';
        return null;
      case 6:  return (dc === 'multi' ? inRange(up, 2, 6) : inRange(up, 2, 7)) ? 'P' : null;
      case 5:  return null;
      case 4:  return (dc === 'single' ? inRange(up, 4, 6) : inRange(up, 5, 6)) ? 'P' : null;
      case 3:  return (dc === 'single' ? inRange(up, 2, 8) : inRange(up, 2, 7)) ? 'P' : null;
      case 2:  return inRange(up, 2, 7) ? 'P' : null;
    }
    return null;
  }

  // 'D' = double, else hit;  'Ds' = double, else stand.
  function hardAction(t, up, dc, h17) {
    if (t >= 17) return 'S';
    if (t >= 13) return inRange(up, 2, 6) ? 'S' : 'H';
    if (t === 12) return inRange(up, 4, 6) ? 'S' : 'H';
    if (t === 11) {
      if (dc === 'multi' && !h17) return up === 11 ? 'H' : 'D';
      return 'D';
    }
    if (t === 10) return inRange(up, 2, 9) ? 'D' : 'H';
    if (t === 9) return (dc === 'multi' ? inRange(up, 3, 6) : inRange(up, 2, 6)) ? 'D' : 'H';
    if (t === 8 && dc === 'single') return inRange(up, 5, 6) ? 'D' : 'H';
    return 'H';
  }

  function softAction(t, up, dc, h17) {
    if (t >= 20) return 'S';
    if (t === 19) {
      if ((h17 || dc === 'single') && up === 6) return 'Ds';
      return 'S';
    }
    if (t === 18) {
      if (h17 ? inRange(up, 2, 6) : inRange(up, 3, 6)) return 'Ds';
      if (up === 2 || up === 7 || up === 8) return 'S';
      if (up === 11 && dc === 'single' && !h17) return 'S';
      return 'H';
    }
    if (t === 17) return (dc === 'single' ? inRange(up, 2, 6) : inRange(up, 3, 6)) ? 'D' : 'H';
    if (t === 15 || t === 16) return inRange(up, 4, 6) ? 'D' : 'H';
    if (t === 13 || t === 14) return (dc === 'single' ? inRange(up, 4, 6) : inRange(up, 5, 6)) ? 'D' : 'H';
    return 'H'; // soft 12 (A,A that can't be split)
  }

  function cardValue(rank) {
    if (rank === 'A') return 11;
    if (rank === 'T' || rank === 'J' || rank === 'Q' || rank === 'K') return 10;
    return parseInt(rank, 10);
  }

  function handTotal(cards) {
    let total = 0, aces = 0;
    for (const c of cards) {
      const v = cardValue(c.rank);
      total += v;
      if (v === 11) aces++;
    }
    while (total > 21 && aces > 0) { total -= 10; aces--; }
    return { total: total, soft: aces > 0 };
  }

  // A splittable pair: exactly two cards of the same rank (K-K yes, K-Q no).
  function isPair(cards) {
    return cards.length === 2 && cards[0].rank === cards[1].rank;
  }

  // cards: array of {rank}; upRank: dealer up card rank.
  // opts: {decks, h17, canDouble, canSplit}
  // The chart entry before the double fallback is applied:
  // 'H', 'S', 'P', 'D' (double, else hit) or 'Ds' (double, else stand).
  // opts: {decks, h17, canSplit}
  function strategyCode(cards, upRank, opts) {
    const up = cardValue(upRank);
    const dc = deckClass(opts.decks);
    let code = null;
    if (opts.canSplit && isPair(cards)) {
      code = pairAction(cardValue(cards[0].rank), up, dc);
    }
    if (!code) {
      const ht = handTotal(cards);
      code = ht.soft ? softAction(ht.total, up, dc, opts.h17)
                     : hardAction(ht.total, up, dc, opts.h17);
    }
    return code;
  }

  // The play to make: 'H', 'S', 'D' or 'P'.
  // opts: {decks, h17, canDouble, canSplit}
  function basicStrategy(cards, upRank, opts) {
    const code = strategyCode(cards, upRank, opts);
    if (code === 'D') return opts.canDouble ? 'D' : 'H';
    if (code === 'Ds') return opts.canDouble ? 'D' : 'S';
    return code;
  }

  // Rows of the printed basic-strategy chart, shared by chart.html and
  // drill.html: [{label, acts}] where acts[i] is the strategyCode for dealer
  // up card CHART_UP[i].  Hard 5..8 rows that play identically are merged.
  const CHART_UP = ['2', '3', '4', '5', '6', '7', '8', '9', 'T', 'A'];
  function chartRows(decks, h17) {
    const cardName = r => (r === 'T' ? '10' : r);
    // Two non-pair cards that make a given hard total (5..17).
    const hardCards = t => (t <= 11 ? [String(t - 2), '2'] : ['T', String(t - 10)]);
    const rowActions = (cards, canSplit) => CHART_UP.map(up =>
      strategyCode(cards.map(rank => ({ rank })), up, { decks, h17, canSplit }));
    const out = [];
    let groupStart = 5, prev = null;
    const flush = (end, acts) => out.push({
      label: groupStart === 5 ? '\u2264 ' + end : (groupStart === end ? String(end) : groupStart + ' \u2013 ' + end), acts });
    for (let t = 5; t <= 8; t++) {
      const acts = rowActions(hardCards(t), false);
      if (prev && acts.join() !== prev.join()) { flush(t - 1, prev); groupStart = t; }
      prev = acts;
    }
    flush(8, prev);
    for (let t = 9; t <= 16; t++) out.push({ label: String(t), acts: rowActions(hardCards(t), false) });
    out.push({ label: '17+', acts: rowActions(['T', '7'], false) });
    for (let n = 2; n <= 9; n++) out.push({ label: 'A - ' + n, acts: rowActions(['A', String(n)], false) });
    for (const r of CHART_UP)
      out.push({ label: cardName(r) + ' - ' + cardName(r), acts: rowActions([r, r], true) });
    return out;
  }

  const api = { basicStrategy, strategyCode, handTotal, cardValue, isPair, chartRows, CHART_UP };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else global.BJ = api;
})(this);
