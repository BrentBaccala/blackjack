// Card counting trainer: game loop and UI.
(function () {
  'use strict';

  // ---------- settings ----------
  const params = new URLSearchParams(location.search);
  const DECKS = Math.max(1, Math.min(8, parseInt(params.get('decks'), 10) || 1));
  const H17 = params.get('h17') === '1';
  const BS_FEEDBACK = params.has('decks') ? params.get('bs') === '1' : true;
  const TRACK_SEEN = params.has('decks') ? params.get('seen') === '1' : true;   // ask 'Cards seen?'
  const TRACK_ACES = params.get('aces') === '1';                                 // ask 'Aces seen?'
  // Grade against the 4+ deck tables whatever the number of decks dealt.
  const MULTI_STRATEGY = params.has('decks') ? params.get('multi') === '1' : true;
  const STRATEGY_DECKS = MULTI_STRATEGY ? Math.max(4, DECKS) : DECKS;

  const RANKS = ['A', '2', '3', '4', '5', '6', '7', '8', '9', 'T', 'J', 'Q', 'K'];
  const SUITS = ['S', 'H', 'D', 'C'];
  const SUIT_GLYPH = { S: '♠', H: '♥', D: '♦', C: '♣' };
  const ACTION_NAME = { H: 'Hit', S: 'Stand', D: 'Double', P: 'Split' };
  const ACTION_PAST = { H: 'hit', S: 'stood', D: 'doubled', P: 'split' };

  const { basicStrategy, handTotal, cardValue, isPair } = window.BJ;
  const { window5, aceChoices } = window.BJQuiz;

  // ---------- helpers ----------
  function randInt(n) {            // uniform 0..n-1
    if (window.crypto && crypto.getRandomValues) {
      const buf = new Uint32Array(1);
      const limit = Math.floor(0x100000000 / n) * n;
      let x;
      do { crypto.getRandomValues(buf); x = buf[0]; } while (x >= limit);
      return x % n;
    }
    return Math.floor(Math.random() * n);
  }

  function newShoe() {
    const shoe = [];
    for (let d = 0; d < DECKS; d++)
      for (const s of SUITS)
        for (const r of RANKS) shoe.push({ rank: r, suit: s });
    for (let i = shoe.length - 1; i > 0; i--) {
      const j = randInt(i + 1);
      [shoe[i], shoe[j]] = [shoe[j], shoe[i]];
    }
    return shoe;
  }

  function hiLo(rank) {
    const v = cardValue(rank);
    if (v >= 2 && v <= 6) return 1;
    if (v >= 10) return -1;   // 10s and Aces (11)
    return 0;
  }

  const sleep = ms => new Promise(res => setTimeout(res, ms));
  const $ = id => document.getElementById(id);
  const isBlackjack = cards => cards.length === 2 && handTotal(cards).total === 21;
  const rankLabel = r => (r === 'T' ? '10' : r);
  const upLabel = r => (cardValue(r) === 10 ? '10' : r);
  const fmtSigned = n => (n > 0 ? '+' + n : n < 0 ? '−' + (-n) : '0');

  // ---------- state ----------
  const S = {
    shoe: newShoe(),
    shoeDone: false,        // the original shoe has run out
    seen: 0,                // cards turned face up so far
    rc: 0,                  // Hi-Lo running count of cards seen
    aces: 0,                // aces turned face up so far
    handNo: 0,
    dealer: [],             // [{rank,suit,down}]
    hands: [],              // player hands
    active: 0,
    busy: false,
    log: [],                // feedback history: {ok, text} or {hand: n}
    stats: { seen: [0, 0], rc: [0, 0], aces: [0, 0], bs: [0, 0] },   // [right, wrong]
    mistakes: [],
  };

  // Deal a card from the shoe.  Face-up cards are counted immediately;
  // a face-down card is counted when it's revealed.
  function draw(faceUp) {
    if (S.shoe.length === 0) S.shoe = newShoe();
    const c = S.shoe.pop();
    if (S.shoe.length === 0 && !S.shoeDone) S.shoeDone = true;
    c.down = !faceUp;
    if (faceUp) see(c);
    return c;
  }

  function see(c) {
    S.seen++;
    S.rc += hiLo(c.rank);
    if (c.rank === 'A') S.aces++;
  }

  function revealHole() {
    const hole = S.dealer[1];
    if (hole && hole.down) { hole.down = false; see(hole); }
  }

  // ---------- rendering ----------
  // Only a card's first appearance (or the hole card's flip) animates;
  // later re-renders of the same card are static so nothing flickers.
  function cardEl(c) {
    const el = document.createElement('div');
    const face = c.down ? 'down' : 'up';
    const fresh = c.shown !== face;
    c.shown = face;
    if (c.down) { el.className = 'card back' + (fresh ? ' fresh' : ''); return el; }
    const red = c.suit === 'H' || c.suit === 'D';
    el.className = 'card ' + (red ? 'red' : 'black') + (fresh ? ' fresh' : '');
    const g = SUIT_GLYPH[c.suit];
    el.innerHTML =
      '<span class="corner tl">' + rankLabel(c.rank) + '<br>' + g + '</span>' +
      '<span class="pip">' + g + '</span>' +
      '<span class="corner br">' + rankLabel(c.rank) + '<br>' + g + '</span>';
    return el;
  }

  function render() {
    $('handno').textContent = S.handNo ? 'Hand ' + S.handNo : '';

    const dh = $('dealer-hand');
    dh.replaceChildren(...S.dealer.map(cardEl));
    dh.classList.toggle('long', S.dealer.length > 4);

    const ph = $('player-hands');
    ph.classList.toggle('multi', S.hands.length > 1);
    ph.classList.toggle('many', S.hands.length > 2);
    ph.replaceChildren(...S.hands.map((h, i) => {
      const wrap = document.createElement('div');
      wrap.className = 'phand';
      if (S.hands.length > 1 && i === S.active && !h.done) wrap.classList.add('active');
      const cards = document.createElement('div');
      cards.className = 'hand' + (h.cards.length > 4 ? ' long' : '');
      cards.replaceChildren(...h.cards.map(cardEl));
      const lab = document.createElement('div');
      lab.className = 'hlabel';
      const txt = h.doubled ? 'doubled' : '';
      lab.textContent = txt;
      if (h.result) {
        const r = document.createElement('span');
        r.className = 'result ' + h.result.cls;
        r.textContent = h.result.text;
        lab.appendChild(r);
      }
      wrap.append(cards, lab);
      return wrap;
    }));

    renderFeedback();
  }

  // Feedback history.  Newest entries sit at the bottom, next to the buttons;
  // the oldest scroll off the top once the area under the cards is full.
  function addLog(ok, text) {
    S.log.push({ ok: ok, text: text });
    if (S.log.length > 60) S.log.splice(0, S.log.length - 60);
    renderFeedback();
  }

  function renderFeedback() {
    $('feedback').replaceChildren(...S.log.map(e => {
      const d = document.createElement('div');
      if (e.hand) {
        d.className = 'fb sep';
        d.textContent = 'Hand ' + e.hand;
      } else {
        d.className = 'fb ' + (e.ok ? 'good' : 'bad');
        d.textContent = (e.ok ? '\u2713 ' : '\u2717 ') + e.text;
      }
      return d;
    }));
  }

  function setControls(buttons, opts) {
    const c = $('controls');
    c.className = (opts && opts.cls) || '';
    c.replaceChildren();
    if (opts && opts.prompt) {
      const p = document.createElement('div');
      p.className = 'prompt';
      p.textContent = opts.prompt;
      c.appendChild(p);
    }
    const row = document.createElement('div');
    row.className = 'btnrow n' + buttons.length;
    for (const b of buttons) {
      const el = document.createElement('button');
      el.type = 'button';
      el.textContent = b.label;
      if (b.cls) el.className = b.cls;
      el.addEventListener('click', () => b.onClick(el));
      row.appendChild(el);
    }
    c.appendChild(row);
    return row;
  }

  // ---------- hand flow ----------
  async function newHand() {
    S.handNo++;
    S.dealer = [];
    S.hands = [];
    S.active = 0;
    S.log.push({ hand: S.handNo });
    const hand = { cards: [], doubled: false, done: false, fromSplit: false, splitAces: false, result: null };
    S.hands.push(hand);
    setControls([]);

    // player, dealer up, player, dealer hole
    hand.cards.push(draw(true)); render(); await sleep(150);
    S.dealer.push(draw(true)); render(); await sleep(150);
    hand.cards.push(draw(true)); render(); await sleep(150);
    S.dealer.push(draw(false)); render(); await sleep(150);

    const up = cardValue(S.dealer[0].rank);
    const dealerBJ = isBlackjack(S.dealer);
    if ((up === 10 || up === 11) && dealerBJ) {
      revealHole();
      return finishHand();
    }
    if (isBlackjack(hand.cards)) {
      revealHole();
      return finishHand();
    }
    promptAction();
  }

  function curHand() { return S.hands[S.active]; }

  function canDouble(h) { return h.cards.length === 2 && !h.splitAces; }
  function canSplit(h) {
    return S.hands.length < 4 && isPair(h.cards);
  }
  // A split hand is finished once it has two cards if it's split aces (one
  // card only, but an ace may be re-split) or it has reached 21.
  function splitHandDone(h) {
    if (h.splitAces) return !canSplit(h);
    return handTotal(h.cards).total === 21;
  }

  function promptAction() {
    const h = curHand();
    const btns = [{ label: 'Stand', onClick: () => act('S') }];
    if (!h.splitAces) btns.push({ label: 'Hit', onClick: () => act('H') });
    if (canDouble(h)) btns.push({ label: 'Double', onClick: () => act('D') });
    if (canSplit(h)) btns.push({ label: 'Split', onClick: () => act('P') });
    render();
    setControls(btns, { cls: 'actions' });
  }

  function describe(h) {
    const up = upLabel(S.dealer[0].rank);
    const c = h.cards;
    if (canSplit(h)) {
      const v = cardValue(c[0].rank);
      const nm = v === 11 ? 'Aces' : v === 10 ? '10s' : v + 's';
      return 'pair of ' + nm + ' vs ' + up;
    }
    const t = handTotal(c);
    return (t.soft ? 'soft ' : 'hard ') + t.total + ' vs ' + up;
  }

  async function act(a) {
    if (S.busy) return;
    S.busy = true;
    const h = curHand();

    const want = basicStrategy(h.cards, S.dealer[0].rank,
      { decks: STRATEGY_DECKS, h17: H17, canDouble: canDouble(h), canSplit: canSplit(h) });
    const situation = describe(h);
    if (a === want) {
      S.stats.bs[0]++;
    } else {
      S.stats.bs[1]++;
      S.mistakes.push('Hand ' + S.handNo + ': You ' + ACTION_PAST[a] + ' on ' + situation +
                      '; basic strategy: ' + ACTION_NAME[want]);
    }
    if (BS_FEEDBACK) addLog(a === want, a === want ? ACTION_NAME[a]
                                     : ACTION_NAME[a] + '; should have ' + ACTION_NAME[want]);
    setControls([]);

    if (a === 'S') {
      h.done = true;
    } else if (a === 'H') {
      h.cards.push(draw(true));
      const t = handTotal(h.cards).total;
      if (t >= 21) h.done = true;
    } else if (a === 'D') {
      h.doubled = true;
      h.cards.push(draw(true));
      h.done = true;
    } else if (a === 'P') {
      const second = h.cards.pop();
      const aces = h.cards[0].rank === 'A';
      const nh = { cards: [second], doubled: false, done: false, fromSplit: true, splitAces: aces, result: null };
      h.fromSplit = true;
      h.splitAces = aces;
      S.hands.splice(S.active + 1, 0, nh);
      render(); await sleep(200);
      h.cards.push(draw(true));
      if (splitHandDone(h)) h.done = true;
    }
    render();
    await sleep(200);
    S.busy = false;
    await advance();
  }

  // Move to the next unfinished player hand, or to the dealer.
  async function advance() {
    while (S.active < S.hands.length && curHand().done) {
      S.active++;
      if (S.active < S.hands.length) {
        const h = curHand();
        if (h.cards.length === 1) {       // second hand of a split gets its card now
          render(); await sleep(200);
          h.cards.push(draw(true));
          if (splitHandDone(h)) h.done = true;
          render(); await sleep(200);
        }
      }
    }
    if (S.active < S.hands.length) return promptAction();
    await dealerPlay();
  }

  async function dealerPlay() {
    S.active = -1;
    revealHole();
    render();
    await sleep(400);
    const anyLive = S.hands.some(h => handTotal(h.cards).total <= 21);
    if (anyLive) {
      for (;;) {
        const t = handTotal(S.dealer);
        if (t.total > 17 || (t.total === 17 && !(H17 && t.soft))) break;
        S.dealer.push(draw(true));
        render();
        await sleep(450);
      }
    }
    finishHand();
  }

  function finishHand() {
    S.active = -1;
    const d = handTotal(S.dealer).total;
    const dealerBJ = isBlackjack(S.dealer);
    for (const h of S.hands) {
      const p = handTotal(h.cards).total;
      const pBJ = isBlackjack(h.cards) && !h.fromSplit;
      let res;
      if (pBJ && dealerBJ) res = { text: 'Push', cls: 'push' };
      else if (pBJ) res = { text: 'Blackjack!', cls: 'win' };
      else if (dealerBJ) res = { text: 'Dealer blackjack', cls: 'lose' };
      else if (p > 21) res = { text: 'Bust', cls: 'lose' };
      else if (d > 21) res = { text: 'Win', cls: 'win' };
      else if (p > d) res = { text: 'Win', cls: 'win' };
      else if (p < d) res = { text: 'Lose', cls: 'lose' };
      else res = { text: 'Push', cls: 'push' };
      h.result = res;
    }
    render();
    askCount(QUIZ_ORDER[0]);
  }

  // ---------- count quiz ----------
  // Quizzes after each hand, in order: cards seen, running count, aces seen.
  const QUIZ = {
    seen: { prompt: 'Cards seen so far?', label: 'Cards seen', fmt: String,
            value: () => S.seen, choices: c => window5(c, randInt, 0) },
    rc:   { prompt: 'Running count?', label: 'Count', fmt: fmtSigned,
            value: () => S.rc, choices: c => window5(c, randInt) },
    aces: { prompt: 'Aces seen?', label: 'Aces', fmt: String,
            value: () => S.aces, choices: c => aceChoices(c, DECKS, randInt) },
  };
  const QUIZ_ORDER = [TRACK_SEEN && 'seen', 'rc', TRACK_ACES && 'aces'].filter(Boolean);

  function askCount(kind) {
    const q = QUIZ[kind];
    const correct = q.value();
    const vals = q.choices(correct);
    const fmt = q.fmt;
    const prompt = q.prompt;
    let answered = false;

    setControls(vals.map(v => ({
      label: fmt(v),
      cls: 'num',
      onClick: (el) => {
        if (answered) return;
        answered = true;
        const ok = v === correct;
        S.stats[kind][ok ? 0 : 1]++;
        // Correct: just the label (the player must keep the number in their head).
        // Wrong: show what the value should have been.
        const label = q.label;
        addLog(ok, ok ? label : label + ': ' + fmt(correct));
        el.classList.add(ok ? 'right' : 'wrong');
        const mark = document.createElement('div');
        mark.className = 'mark ' + (ok ? 'good' : 'bad');
        mark.textContent = ok ? '✓' : '✗';
        $('controls').querySelector('.prompt').appendChild(mark);
        const after = QUIZ_ORDER[QUIZ_ORDER.indexOf(kind) + 1];
        const next = () => (after ? askCount(after) : endOfHand());
        setTimeout(next, 700);
      },
    })), { prompt: prompt, cls: 'quiz' });
  }

  function endOfHand() {
    if (S.shoeDone) return summary();
    newHand();
  }

  // ---------- summary ----------
  function summary() {
    const app = $('app');
    const pct = ([r, w]) => (r + w ? Math.round(100 * r / (r + w)) + '%' : '–');
    const row = (name, s) =>
      '<tr><th>' + name + '</th><td class="good">' + s[0] + '</td><td class="bad">' + s[1] +
      '</td><td>' + pct(s) + '</td></tr>';
    let html =
      '<div class="summary">' +
      '<h1>Shoe complete</h1>' +
      '<p>' + DECKS + (DECKS === 1 ? ' deck' : ' decks') + ', ' + S.handNo + ' hands, ' +
      S.seen + ' cards seen' + (TRACK_ACES ? ', ' + S.aces + (S.aces === 1 ? ' ace' : ' aces') : '') +
      '. Final running count ' + fmtSigned(S.rc) + '.</p>' +
      '<table><thead><tr><th></th><th>✓</th><th>✗</th><th></th></tr></thead><tbody>' +
      (TRACK_SEEN ? row('Cards seen', S.stats.seen) : '') +
      row('Running count', S.stats.rc) +
      (TRACK_ACES ? row('Aces seen', S.stats.aces) : '') +
      (BS_FEEDBACK ? row('Strategy', S.stats.bs) : '') +
      '</tbody></table>';
    if (BS_FEEDBACK && S.mistakes.length) {
      html += '<h2>Strategy mistakes</h2><ul class="mistakes">' +
        S.mistakes.map(m => '<li>' + m + '</li>').join('') + '</ul>';
    }
    html += '<div class="sumbtns"><button type="button" class="big" id="again">Deal another shoe</button>' +
      '<a class="big secondary" href="index.html">Settings</a></div></div>';
    app.innerHTML = html;
    $('again').addEventListener('click', () => location.reload());
  }

  // ---------- go ----------
  window.__bj = S;   // for debugging / automated tests
  newHand();
})();
