// Runs the real trainer (../www/game.js) without a browser, for
// test_simulator.py.  Every seat is a human seat, because only those are
// logged, and each button press is the basic-strategy play.
//
//   node trainer_log.js '[{"decks":6,"players":3,"h17":true,"multi":true}, ...]'
//
// prints, for each game, {shoes, log}: every shoe used (ranks, dealt from the
// end) and the trainer's log without the count quizzes.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const www = path.join(__dirname, '..', 'www');
const BJ = require(path.join(www, 'strategy.js'));
const BJTable = require(path.join(www, 'table.js'));
const BJQuiz = require(path.join(www, 'quiz.js'));
const BJAdvanced = require(path.join(www, 'advanced.js'));
const script = new vm.Script(fs.readFileSync(path.join(www, 'game.js'), 'utf8'), { filename: 'game.js' });

// Just enough of a DOM element for game.js.
function element() {
  const el = {
    kids: [], on: {}, className: '', style: { setProperty() {} },
    classList: { add() {}, toggle() {}, remove() {} },
    append(...k) { el.kids.push(...k); },
    appendChild(k) { el.kids.push(k); },
    replaceChildren(...k) { el.kids = k; },
    addEventListener(type, fn) { el.on[type] = fn; },
    querySelector: () => element(),
    getAttribute: () => '',
  };
  return el;
}

async function play({ decks, players, h17, multi }) {
  const ids = {};
  const byId = id => (ids[id] = ids[id] || element());
  const document = { getElementById: byId, createElement: element, querySelector: () => element(),
                     documentElement: { clientWidth: 390 }, body: element() };
  const shoes = [];
  let S;
  const window = {
    BJ, BJTable, BJQuiz, BJAdvanced, addEventListener() {},
    // Set just before the first deal: record each shoe as it is shuffled.
    set __bj(state) {
      S = state;
      let shoe = S.shoe;
      const record = () => shoes.push(shoe.map(c => c.rank));
      record();
      Object.defineProperty(S, 'shoe', { get: () => shoe, set(v) { shoe = v; record(); } });
    },
  };
  const seats = players === 1 ? '--H--' : 'H'.repeat(players).padEnd(5, '-');
  const search = `?decks=${decks}&seats=${seats}&bs=1&rscore=1` + (h17 ? '&h17=1' : '') + (multi ? '&multi=1' : '');
  script.runInNewContext({ window, document, location: { search }, URLSearchParams,
                           setTimeout: fn => setImmediate(fn) });

  const opts = { decks: multi ? Math.max(4, decks) : decks, h17 };
  const NAME = { H: 'Hit', S: 'Stand', D: 'Double', P: 'Split' };
  while (!ids.again) {                     // the summary's button: the shoe is over
    const c = byId('controls');
    const row = c.kids[c.kids.length - 1];
    if (row && row.kids.length) {
      c.kids = [];                         // press once
      let button = row.kids[0];            // a count quiz: any answer will do
      if (c.className === 'actions') {
        const h = S.hands[S.active];
        const want = BJTable.strategyFor(h, S.dealer[0].rank, S.hands.filter(x => x.seat === h.seat).length, opts);
        button = row.kids.find(b => b.textContent === NAME[want]);
      }
      button.on.click();
    }
    await new Promise(setImmediate);
  }
  const log = S.log.filter(e => !/^Count/.test(e.text || ''))
    .map(e => (e.hand ? 'Round ' + e.hand : e.score || (e.ok ? '' : 'WRONG ') + e.text));
  return { shoes, log };
}

(async () => {
  const out = [];
  for (const g of JSON.parse(process.argv[2])) out.push(await play(g));
  process.stdout.write(JSON.stringify(out));
})();
