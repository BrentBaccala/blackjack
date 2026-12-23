// Run from ~/blackjack with:  node --test
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const A = require('../www/advanced.js');

// The EV tables printed by sage/ace_strategy.sage: [x, [EV % at y = 0..10]].
function tables(rule) {
  const lines = fs.readFileSync(path.join(__dirname, '..', 'sage', `ace_strategy_${rule}.out`), 'utf8').split('\n');
  const read = heading => {
    const at = lines.findIndex(l => l.startsWith(heading));
    assert.ok(at >= 0, heading);
    const rows = [];
    for (let i = at + 2; /^\s+x =/.test(lines[i]); i++) {
      const [, x, rest] = lines[i].match(/x =\s*([-+]?\d+)\s+(.*)/);
      rows.push([Number(x), rest.trim().split(/\s+/).map(parseFloat)]);
    }
    assert.equal(rows.length, 21);
    return rows;
  };
  const games = [];
  for (const surrender of [false, true])
    for (const insurance of [false, true])
      games.push({ surrender, insurance, rows: read('Overall expected value of the game ' + (surrender ? 'with' : 'without') +
                                                   ' surrender' + (insurance ? ' and insurance taken whenever it pays' : '') + ', %') });
  return games;
}

for (const rule of ['S17', 'H17']) {
  test(`gameEV matches the chart's ${rule} solution, with and without surrender and insurance`, () => {
    for (const { surrender, insurance, rows } of tables(rule))
      for (const [x, evs] of rows) {
        assert.equal(evs.length, 11);
        evs.forEach((want, y) => {
          const got = 100 * A.gameEV(x, y, { h17: rule === 'H17', insurance, surrender });
          // the table is rounded, and sampled in slices of y
          assert.ok(Math.abs(got - want) < 0.002, `surrender ${surrender} insurance ${insurance} x=${x} y=${y}: ${got} vs ${want}`);
        });
      }
  });
}

test('bet: a full deck is low, and insurance widens the high region', () => {
  const h17 = true;
  assert.equal(A.betHigh({ x: 0, y: 4 }, { h17 }), false);
  assert.equal(A.betHigh({ x: 1.1, y: 4 }, { h17 }), false);     // H17 curve: 1.18 at y = 4
  assert.equal(A.betHigh({ x: 1.3, y: 4 }, { h17 }), true);
  assert.equal(A.betHigh({ x: 1.6, y: 1 }, { h17 }), false);     // 1.77, or 1.47 with insurance
  assert.equal(A.betHigh({ x: 1.6, y: 1 }, { h17, insurance: true }), true);
});

test('the EV includes surrender only when asked to', () => {
  const c = { x: 1, y: 4 };                                      // H17 curve: 1.18, or 0.92 with surrender
  assert.equal(A.betHigh(c, { h17: true }), false);
  assert.equal(A.betHigh(c, { h17: true, surrender: true }), true);
});

test('insurance: take it above x = 2y - 16/3', () => {
  assert.equal(A.insure({ x: 0, y: 4 }), false);
  assert.equal(A.insure({ x: 2.6, y: 4 }), false);
  assert.equal(A.insure({ x: 2.7, y: 4 }), true);
  assert.equal(A.insure({ x: 0, y: 2 }), true);
  assert.equal(A.insure({ x: 8 / 3, y: 4 }), false);             // on the line: even
});

test('true counts', () => {
  assert.deepEqual(A.trueCounts(6, 0, 0, 0), { x: 0, y: 4 });
  assert.deepEqual(A.trueCounts(1, 26, 3, 1), { x: 6, y: 6 });
  assert.deepEqual(A.trueCounts(6, 156, -6, 15), { x: -2, y: 3 });
  // 13 cards into a second single deck, 1 of its aces gone
  assert.deepEqual(A.trueCounts(1, 65, 3, 5), { x: 4, y: 4 });
});

test('every count a shoe can end on gives a finite EV', () => {
  for (const decks of [1, 6])
    for (let left = 1; left <= 12; left++)
      for (let aces = 0; aces <= Math.min(4, left); aces++)
        for (let rc = -(left - aces); rc <= left; rc++) {
          const c = A.trueCounts(decks, 52 * decks - left, rc, 4 * decks - aces);
          assert.ok(Number.isFinite(A.gameEV(c.x, c.y, { h17: true, insurance: true })), JSON.stringify(c));
        }
});

test('counts in words', () => {
  assert.equal(A.describeCounts({ x: 1.84, y: 4.62 }), 'true count +1.8, ace density 4.6');
  assert.equal(A.describeCounts({ x: -2, y: 0 }), 'true count \u22122.0, ace density 0.0');
  assert.equal(A.describeCounts({ x: -0.01, y: 4 }), 'true count 0.0, ace density 4.0');
});
