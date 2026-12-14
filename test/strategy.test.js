// Run from ~/blackjack with:  node --test
const test = require('node:test');
const assert = require('node:assert/strict');
const { basicStrategy, isPair } = require('../www/strategy.js');

const hand = s => s.split(',').map(rank => ({ rank }));
const bs = (cards, up, o = {}) =>
  basicStrategy(hand(cards), up, Object.assign({ decks: 6, h17: false, canDouble: true, canSplit: true }, o));

test('only two cards of the same rank form a splittable pair', () => {
  assert.equal(isPair(hand('K,K')), true);
  assert.equal(isPair(hand('T,T')), true);
  assert.equal(isPair(hand('8,8')), true);
  assert.equal(isPair(hand('A,A')), true);
  assert.equal(isPair(hand('K,Q')), false);
  assert.equal(isPair(hand('T,J')), false);
  assert.equal(isPair(hand('J,K')), false);
  assert.equal(isPair(hand('8,9')), false);
  assert.equal(isPair(hand('8,8,8')), false);
});

test('basic strategy spot checks', () => {
  assert.equal(bs('T,6', 'T'), 'H');
  assert.equal(bs('T,2', '4'), 'S');
  assert.equal(bs('6,5', 'A'), 'H');
  assert.equal(bs('6,5', 'A', { h17: true }), 'D');
  assert.equal(bs('6,5', 'A', { decks: 1 }), 'D');
  assert.equal(bs('A,7', '9'), 'H');
  assert.equal(bs('A,7', '2', { h17: true }), 'D');
  assert.equal(bs('A,7', '4', { canDouble: false }), 'S');
  assert.equal(bs('8,8', 'T'), 'P');
  assert.equal(bs('9,9', '7'), 'S');
  assert.equal(bs('7,7', 'T', { decks: 1 }), 'S');
  assert.equal(bs('A,A', 'T'), 'P');
  assert.equal(bs('A,A', 'T', { canSplit: false }), 'H');
  assert.equal(bs('K,Q', '6'), 'S');
  assert.equal(bs('5,5', '9'), 'D');
  assert.equal(bs('4,4', '5'), 'P');
});

test('strategyCode keeps the double fallback the chart shows as DH / DS', () => {
  const { strategyCode } = require('../www/strategy.js');
  const sc = (cards, up, o = {}) =>
    strategyCode(hand(cards), up, Object.assign({ decks: 6, h17: false, canSplit: true }, o));
  assert.equal(sc('6,5', '6'), 'D');            // hard 11: double, else hit
  assert.equal(sc('A,7', '4'), 'Ds');           // soft 18 vs 4: double, else stand
  assert.equal(sc('A,6', '4'), 'D');            // soft 17 vs 4: double, else hit
  assert.equal(sc('A,8', '6', { h17: true }), 'Ds');
  // basicStrategy resolves the same entries when doubling isn't allowed
  assert.equal(bs('A,7', '4', { canDouble: false }), 'S');
  assert.equal(bs('A,6', '4', { canDouble: false }), 'H');
});
