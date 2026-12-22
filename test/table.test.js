// Run from ~/blackjack with:  node --test
const test = require('node:test');
const assert = require('node:assert/strict');
const T = require('../www/table.js');

const cards = s => s.split(',').map(rank => ({ rank }));
const hand = (s, o = {}) => Object.assign({ cards: cards(s), splitAces: false, fromSplit: false }, o);
const STRAT = { decks: 6, h17: false };

test('seat strings: normalize, parse, default', () => {
  assert.equal(T.normalizeSeats('--h--'), '--H--');
  assert.equal(T.normalizeSeats('–MHM–'), '-MHM-');
  assert.equal(T.normalizeSeats('-MHM'), null);          // 4 seats
  assert.equal(T.normalizeSeats('-MXM-'), null);
  assert.equal(T.normalizeSeats(null), null);
  assert.equal(T.parseSeats('-HHH-'), '-HHH-');
  assert.equal(T.parseSeats('-MMM-'), '-MMM-');          // no human: watch and count
  assert.equal(T.parseSeats('-----'), '--H--');
  assert.equal(T.parseSeats(undefined), '--H--');
  assert.equal(T.parseSeats('garbage'), '--H--');
  assert.equal(T.hasPlayer('M---M'), true);
  assert.equal(T.hasPlayer('-----'), false);
});

test('a tap cycles - -> M -> H -> -', () => {
  assert.equal(T.cycleSeat('-'), 'M');
  assert.equal(T.cycleSeat('M'), 'H');
  assert.equal(T.cycleSeat('H'), '-');
});

test('deal order: rightmost occupied seat first', () => {
  assert.deepEqual(T.occupiedSeats('-MHM-'), [1, 2, 3]);
  assert.deepEqual(T.dealOrder('--H--'), [2]);
  assert.deepEqual(T.dealOrder('-MHM-'), [3, 2, 1]);
  assert.deepEqual(T.dealOrder('HM--H'), [4, 1, 0]);
  assert.deepEqual(T.dealSequence('--H--'),
    [{ seat: 2 }, { dealer: 'up' }, { seat: 2 }, { dealer: 'hole' }]);
  assert.deepEqual(T.dealSequence('H-H--'),
    [{ seat: 2 }, { seat: 0 }, { dealer: 'up' }, { seat: 2 }, { seat: 0 }, { dealer: 'hole' }]);
});

test('split cap is per seat', () => {
  assert.equal(T.canSplit(hand('8,8'), 3), true);
  assert.equal(T.canSplit(hand('8,8'), 4), false);
  assert.deepEqual(T.allowedActions(hand('8,8'), 1), ['S', 'H', 'D', 'P']);
  assert.deepEqual(T.allowedActions(hand('8,8'), 4), ['S', 'H', 'D']);
  assert.deepEqual(T.allowedActions(hand('T,6,2'), 1), ['S', 'H']);
  assert.deepEqual(T.allowedActions(hand('A,A', { splitAces: true }), 2), ['S', 'P']);
  assert.equal(T.splitHandDone(hand('A,5', { splitAces: true }), 2), true);
  assert.equal(T.splitHandDone(hand('A,A', { splitAces: true }), 2), false);
  assert.equal(T.splitHandDone(hand('A,A', { splitAces: true }), 4), true);
  assert.equal(T.splitHandDone(hand('8,3'), 2), false);
});

test('machine players play basic strategy', () => {
  assert.equal(T.machineAction(hand('T,6'), 'T', 1, STRAT), 'H');
  assert.equal(T.machineAction(hand('T,2'), '4', 1, STRAT), 'S');
  assert.equal(T.machineAction(hand('6,5'), '6', 1, STRAT), 'D');
  assert.equal(T.machineAction(hand('6,3,2'), '6', 1, STRAT), 'H');      // can't double 3 cards
  assert.equal(T.machineAction(hand('8,8'), 'T', 1, STRAT), 'P');
  assert.equal(T.machineAction(hand('8,8'), 'T', 4, STRAT), 'H');        // seat full: hard 16
  assert.equal(T.machineAction(hand('A,7'), '4', 1, STRAT), 'D');
  assert.equal(T.machineAction(hand('A,7', { splitAces: true, fromSplit: true }), '4', 2, STRAT), 'S');
  assert.equal(T.machineAction(hand('6,5'), 'A', 1, { decks: 6, h17: true }), 'D');
  assert.equal(T.machineAction(hand('6,5'), 'A', 1, { decks: 6, h17: false }), 'H');
  // the same answer the trainer grades humans against
  assert.equal(T.strategyFor(hand('9,9'), '7', 1, STRAT), 'S');
});

test('dealer draws only while some hand is live (not bust, not a natural)', () => {
  assert.equal(T.dealerShouldDraw([hand('T,6,8')]), false);
  assert.equal(T.dealerShouldDraw([hand('A,K')]), false);
  assert.equal(T.dealerShouldDraw([hand('A,K'), hand('T,6,9')]), false);
  assert.equal(T.dealerShouldDraw([hand('A,K'), hand('T,6')]), true);
  assert.equal(T.dealerShouldDraw([hand('A,K', { fromSplit: true })]), true);   // split 21 is no natural
  assert.equal(T.dealerHits(cards('T,6'), false), true);
  assert.equal(T.dealerHits(cards('A,6'), false), false);
  assert.equal(T.dealerHits(cards('A,6'), true), true);
  assert.equal(T.dealerHits(cards('T,7'), true), false);
});

test('hand results', () => {
  const r = (p, d, o) => T.handResult(hand(p, o), cards(d)).text;
  assert.equal(r('A,K', 'T,7'), 'Blackjack!');
  assert.equal(r('A,K', 'A,K'), 'Push');
  assert.equal(r('T,7', 'A,K'), 'Dealer blackjack');
  assert.equal(r('A,K', 'T,7', { fromSplit: true }), 'Win');
  assert.equal(r('T,6,9', 'T,6,8'), 'Bust');
  assert.equal(r('T,6', 'T,6,8'), 'Win');
  assert.equal(r('T,6', 'T,7'), 'Lose');
  assert.equal(r('T,7', 'T,7'), 'Push');
});

test('seated card width shrinks with seats and hands, capped', () => {
  assert.equal(T.seatCardWidth(580, 2, 2, 80), 80);
  const five = T.seatCardWidth(370, 5, 5, 80);
  assert.ok(five >= 50 && five < 60, String(five));
  assert.ok(T.seatCardWidth(370, 5, 6, 80) < five);
  assert.equal(T.seatCardWidth(100, 5, 16, 80), 16);   // floor
});
