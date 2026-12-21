// Run from ~/blackjack with:  node --test
const test = require('node:test');
const assert = require('node:assert/strict');
const { window5, aceChoices, roundAceChoices, roundScore } = require('../www/quiz.js');

const range = (a, b) => Array.from({ length: b - a + 1 }, (_, i) => a + i);
// Every window a quiz can produce, one per possible random draw.
function allWindows(f) {
  const out = [];
  for (let k = 0; ; k++) {
    let n = 0;
    const w = f(m => { n = m; return k; });
    if (n === 0) return [w];          // randInt not called: fixed window
    out.push(w);
    if (k === n - 1) return out;
  }
}
const starts = f => allWindows(f).map(w => w[0]);

test('window5: 5 consecutive numbers containing the answer, every slot possible', () => {
  for (const w of allWindows(r => window5(-3, r))) {
    assert.deepEqual(w, range(w[0], w[0] + 4));
    assert.ok(w.includes(-3));
  }
  assert.deepEqual(starts(r => window5(-3, r)).sort((a, b) => a - b), range(-7, -3));
});

test('window5: lower bound (cards seen never below 0)', () => {
  assert.deepEqual(starts(r => window5(0, r, 0)), [0]);
  assert.deepEqual(starts(r => window5(2, r, 0)).sort(), [0, 1, 2]);
  assert.deepEqual(starts(r => window5(9, r, 0)).sort((a, b) => a - b), range(5, 9));
});

test('aces: single deck is always 0..4 while the answer fits', () => {
  for (let c = 0; c <= 4; c++)
    assert.deepEqual(allWindows(r => aceChoices(c, 1, r)), [[0, 1, 2, 3, 4]]);
});

test('aces: single deck after a mid-hand reshuffle slides just enough', () => {
  assert.deepEqual(allWindows(r => aceChoices(5, 1, r)), [[1, 2, 3, 4, 5]]);
  assert.deepEqual(allWindows(r => aceChoices(7, 1, r)), [[3, 4, 5, 6, 7]]);
});

test('aces: multi-deck fixed through 2 aces, slides from the third', () => {
  for (const d of [2, 4, 6, 8]) {
    for (let c = 0; c <= 2; c++)
      assert.deepEqual(allWindows(r => aceChoices(c, d, r)), [[0, 1, 2, 3, 4]]);
    assert.deepEqual(starts(r => aceChoices(3, d, r)).sort(), [0, 1, 2, 3]);
  }
  assert.deepEqual(starts(r => aceChoices(10, 6, r)).sort((a, b) => a - b), range(6, 10));
});

test('aces: multi-deck window never above the aces in the shoe', () => {
  // 6 decks = 24 aces
  assert.deepEqual(starts(r => aceChoices(22, 6, r)).sort(), [18, 19, 20]);
  assert.deepEqual(starts(r => aceChoices(24, 6, r)), [20]);
  // 2 decks = 8 aces
  assert.deepEqual(starts(r => aceChoices(7, 2, r)).sort(), [3, 4]);
  // past the shoe's aces after a reshuffle: the answer is the ceiling
  assert.deepEqual(starts(r => aceChoices(26, 6, r)), [22]);
});

test('aces: every window contains the answer and stays >= 0', () => {
  for (const d of [1, 2, 4, 6, 8])
    for (let c = 0; c <= 4 * d + 4; c++)
      for (const w of allWindows(r => aceChoices(c, d, r))) {
        assert.equal(w.length, 5);
        assert.ok(w.includes(c), `decks ${d} aces ${c}: ${w}`);
        assert.ok(w[0] >= 0);
        assert.ok(w[4] <= Math.max(4 * d, c));
      }
});

test('roundScore: format TOTAL-[plus|minus]-N|even-and-ACES|none', () => {
  assert.equal(roundScore(5, 1, 0), '5-plus-1-and-none');
  assert.equal(roundScore(7, 0, 1), '7-even-and-1');
  assert.equal(roundScore(6, -2, 2), '6-minus-2-and-2');
  assert.equal(roundScore(4, 0, 0), '4-even-and-none');
  assert.equal(roundScore(12, 5, 3), '12-plus-5-and-3');
  assert.equal(roundScore(9, -4, 0), '9-minus-4-and-none');
});

test('roundAceChoices: fixed 0..4, slides just enough past 4', () => {
  for (let c = 0; c <= 4; c++)
    assert.deepEqual(allWindows(r => roundAceChoices(c, r)), [[0, 1, 2, 3, 4]]);
  assert.deepEqual(allWindows(r => roundAceChoices(5, r)), [[1, 2, 3, 4, 5]]);
  assert.deepEqual(allWindows(r => roundAceChoices(6, r)), [[2, 3, 4, 5, 6]]);
});
