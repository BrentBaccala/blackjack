// Table configuration: seats, dealing order, machine players and round
// bookkeeping.  Pure functions, tested in node (require) and exposed as
// window.BJTable in the browser.  Needs strategy.js (window.BJ / require).
//
// Seats are a 5-character string, seat 1 at the left of the screen ... seat 5
// at the right:  '-' empty,  'M' machine player (basic strategy),  'H' you.
// The dealer deals clockwise from the dealer's left, i.e. from the player's-
// view RIGHTMOST occupied seat ("first base") to the leftmost ("third base").

(function (global) {
  'use strict';

  const BJ = (typeof module !== 'undefined' && module.exports) ? require('./strategy.js') : global.BJ;
  const { basicStrategy, handTotal, isPair } = BJ;

  const SEAT_COUNT = 5;
  const DEFAULT_SEATS = '--H--';
  const MAX_HANDS = 4;          // split cap, per seat
  const CYCLE = { '-': 'M', 'M': 'H', 'H': '-' };

  // A seat string in canonical form ('-', 'M', 'H'; '–' and '_' read as '-',
  // letters case-insensitive), or null if it isn't 5 valid seats.
  function normalizeSeats(str) {
    if (typeof str !== 'string') return null;
    const s = str.replace(/[–—_ ]/g, '-').toUpperCase();
    return /^[-MH]{5}$/.test(s) ? s : null;
  }
  const hasPlayer = s => /[MH]/.test(s);

  // The seats to play with: the given string if valid with at least one M or H
  // (all M: you only watch and count), otherwise the default (one human in the
  // middle seat).
  function parseSeats(str) {
    const s = normalizeSeats(str);
    return s && hasPlayer(s) ? s : DEFAULT_SEATS;
  }

  const cycleSeat = c => CYCLE[c] || '-';

  // Occupied seat indices (0 = leftmost) in screen order.
  function occupiedSeats(s) {
    const out = [];
    for (let i = 0; i < s.length; i++) if (s[i] !== '-') out.push(i);
    return out;
  }

  // Order the seats receive cards and act: rightmost occupied seat first.
  const dealOrder = s => occupiedSeats(s).reverse();

  // The initial deal, card by card: each seat face up, dealer up card,
  // each seat again, dealer hole card.
  function dealSequence(s) {
    const order = dealOrder(s);
    return [...order.map(seat => ({ seat })), { dealer: 'up' },
            ...order.map(seat => ({ seat })), { dealer: 'hole' }];
  }

  const isBlackjack = cards => cards.length === 2 && handTotal(cards).total === 21;
  const isBust = cards => handTotal(cards).total > 21;

  // h: {cards, splitAces, ...};  seatHands: how many hands that seat holds now.
  const canDouble = h => h.cards.length === 2 && !h.splitAces;
  const canSplit = (h, seatHands) => seatHands < MAX_HANDS && isPair(h.cards);
  // A split hand is finished once it has two cards if it's split aces (one
  // card only, but an ace may be re-split) or it has reached 21.
  function splitHandDone(h, seatHands) {
    if (h.splitAces) return !canSplit(h, seatHands);
    return handTotal(h.cards).total === 21;
  }

  // Actions offered for a hand, in button order.
  function allowedActions(h, seatHands) {
    const a = ['S'];
    if (!h.splitAces) a.push('H');
    if (canDouble(h)) a.push('D');
    if (canSplit(h, seatHands)) a.push('P');
    return a;
  }

  // Basic-strategy play for hand h against the dealer's up card.
  // opts: {decks, h17}  (the same settings the trainer grades with).
  function strategyFor(h, upRank, seatHands, opts) {
    return basicStrategy(h.cards, upRank,
      { decks: opts.decks, h17: opts.h17, canDouble: canDouble(h), canSplit: canSplit(h, seatHands) });
  }

  // A machine player's decision: basic strategy, restricted to what's allowed.
  function machineAction(h, upRank, seatHands, opts) {
    const a = strategyFor(h, upRank, seatHands, opts);
    return allowedActions(h, seatHands).includes(a) ? a : 'S';
  }

  // The dealer draws only if some hand, at any seat, is neither busted nor a
  // natural (a two-card 21 that wasn't split).
  const isNatural = h => isBlackjack(h.cards) && !h.fromSplit;
  const dealerShouldDraw = hands => hands.some(h => !isBust(h.cards) && !isNatural(h));

  function dealerHits(cards, h17) {
    const t = handTotal(cards);
    return t.total < 17 || (t.total === 17 && h17 && t.soft);
  }

  // Result of one hand: {text, cls}.
  function handResult(h, dealerCards) {
    const d = handTotal(dealerCards).total;
    const p = handTotal(h.cards).total;
    const pBJ = isNatural(h);
    const dealerBJ = isBlackjack(dealerCards);
    if (pBJ && dealerBJ) return { text: 'Push', cls: 'push' };
    if (pBJ) return { text: 'Blackjack!', cls: 'win' };
    if (dealerBJ) return { text: 'Dealer blackjack', cls: 'lose' };
    if (p > 21) return { text: 'Bust', cls: 'lose' };
    if (d > 21) return { text: 'Win', cls: 'win' };
    if (p > d) return { text: 'Win', cls: 'win' };
    if (p < d) return { text: 'Lose', cls: 'lose' };
    return { text: 'Push', cls: 'push' };
  }

  // Card width (px) for the seated layout: the seats share the width in
  // proportion to the hands each holds, every hand one cascaded card wide.
  // avail: table width;  seats: occupied seats;  hands: hands on the table.
  // Fixed gaps: 6px between seats, 4px between a seat's hands, 12px of
  // padding+border per hand.
  function seatCardWidth(avail, seats, hands, cap) {
    const w = (avail - 6 * (seats - 1) - 4 * (hands - seats) - 12 * hands) / hands;
    return Math.max(16, Math.floor(Math.min(cap, w)));
  }

  const api = {
    SEAT_COUNT, DEFAULT_SEATS, MAX_HANDS,
    normalizeSeats, parseSeats, hasPlayer, cycleSeat, occupiedSeats, dealOrder, dealSequence,
    isBlackjack, isBust, isNatural, canDouble, canSplit, splitHandDone, allowedActions,
    strategyFor, machineAction, dealerShouldDraw, dealerHits, handResult, seatCardWidth,
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else global.BJTable = api;
})(this);
