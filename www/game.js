// Card counting trainer: game loop and UI.
(function () {
  'use strict';

  // ---------- settings ----------
  const params = new URLSearchParams(location.search);
  const SETTINGS_URL = document.querySelector('a.quit').getAttribute('href');   // with its version stamp
  const DECKS = Math.max(1, Math.min(8, parseInt(params.get('decks'), 10) || 1));
  const H17 = params.has('decks') ? params.get('h17') === '1' : true;
  const BS_FEEDBACK = params.has('decks') ? params.get('bs') === '1' : true;
  const TRACK_SEEN = params.has('decks') ? params.get('seen') === '1' : true;   // ask 'Cards seen?'
  const TRACK_ACES = params.has('decks') ? params.get('aces') === '1' : true;   // ask 'Aces seen?'
  const SHOW_ROUND = params.get('rscore') === '1';    // log the round score after each round
  const QUIZ_ROUND = params.get('rquiz') === '1';     // ask cards / count / aces this round
  const ASK_BET = params.get('bet') === '1';          // ask for a low or high bet before each hand
  const ASK_INSURANCE = params.get('ins') === '1';    // ask about insurance when the dealer shows an ace
  // Grade against the 4+ deck tables whatever the number of decks dealt.
  const MULTI_STRATEGY = params.has('decks') ? params.get('multi') === '1' : true;
  const STRATEGY_DECKS = MULTI_STRATEGY ? Math.max(4, DECKS) : DECKS;
  const BUST_FADE = params.get('bustfade') === '1';   // busted cards vanish after 1 s
  const BUST_FADE_MS = 1000;
  const MACHINE_MS = 500;                              // a machine player's pause per action

  const RANKS = ['A', '2', '3', '4', '5', '6', '7', '8', '9', 'T', 'J', 'Q', 'K'];
  const SUITS = ['S', 'H', 'D', 'C'];
  const SUIT_GLYPH = { S: '♠', H: '♥', D: '♦', C: '♣' };
  const ACTION_NAME = { H: 'Hit', S: 'Stand', D: 'Double', P: 'Split' };
  const ACTION_PAST = { H: 'hit', S: 'stood', D: 'doubled', P: 'split' };

  const { basicStrategy, handTotal, cardValue, isPair } = window.BJ;
  const { window5, aceChoices, roundAceChoices, roundScore } = window.BJQuiz;
  const { trueCounts, betHigh, insure, describeCounts } = window.BJAdvanced;
  const T = window.BJTable;

  // Table configuration: seat 1 (screen left) .. seat 5 (screen right).
  const SEATS = T.parseSeats(params.get('seats'));
  const OCCUPIED = T.occupiedSeats(SEATS);           // screen order
  const SEATED = OCCUPIED.length > 1;                 // more than one seat: seated layout
  const HUMAN_SEATS = OCCUPIED.filter(i => SEATS[i] === 'H').length;
  const GRADE_PLAY = BS_FEEDBACK && HUMAN_SEATS > 0;  // all-machine table: no decisions to grade
  const STRAT = { decks: STRATEGY_DECKS, h17: H17 };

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
  const isBlackjack = T.isBlackjack;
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
    round: { seen: 0, rc: 0, aces: 0 },   // the same, for the current round only
    handNo: 0,
    seats: SEATS,           // table configuration, e.g. '-MHM-'
    dealer: [],             // [{rank,suit,down}]
    dealerGone: false,      // dealer busted and the cards were taken away
    hands: [],              // every hand on the table, in playing order: {seat, cards, ...}
    active: 0,              // index into hands
    busy: false,
    log: [],                // feedback history: {ok, text}, {hand: n}, {score} or {summary}
    stats: { seen: [0, 0], rc: [0, 0], aces: [0, 0], bs: [0, 0],     // [right, wrong]
             rseen: [0, 0], rrc: [0, 0], races: [0, 0],
             bet: [0, 0], ins: [0, 0] },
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
    const v = hiLo(c.rank), ace = c.rank === 'A' ? 1 : 0;
    S.seen++; S.rc += v; S.aces += ace;
    S.round.seen++; S.round.rc += v; S.round.aces += ace;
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

  // Per-seat view of the hands (debugging): {seatIndex: [hand, ...]}.
  Object.defineProperty(S, 'bySeat', {
    enumerable: true,
    get() {
      const o = {};
      for (const i of OCCUPIED) o[i + 1] = S.hands.filter(h => h.seat === i);
      return o;
    },
  });

  function handEl(h, i, active) {
    const wrap = document.createElement('div');
    wrap.className = 'phand';
    if (active && i === S.active && !h.done) wrap.classList.add('active');
    const cards = document.createElement('div');
    cards.className = 'hand' + (SEATED ? ' cascade' : '') + (h.cards.length > 4 ? ' long' : '');
    if (h.gone) {                 // busted and taken away (bust timer)
      cards.classList.add('gone');
      cards.replaceChildren(goneNote());
    } else {
      cards.replaceChildren(...h.cards.map(cardEl));
    }
    const lab = document.createElement('div');
    lab.className = 'hlabel';
    lab.textContent = h.doubled ? (SEATED ? 'dbl' : 'doubled') : '';
    if (h.result && !h.gone) {
      const r = document.createElement('span');
      r.className = 'result ' + h.result.cls;
      r.textContent = h.result.text;
      lab.appendChild(r);
    }
    wrap.append(cards, lab);
    return wrap;
  }

  function goneNote() {
    const note = document.createElement('div');
    note.className = 'gone-note';
    note.textContent = 'Bust';
    return note;
  }

  function render() {
    $('handno').textContent = S.handNo ? 'Round ' + S.handNo : '';

    const dh = $('dealer-hand');
    if (S.dealerGone) {
      dh.replaceChildren(goneNote());
    } else {
      dh.replaceChildren(...S.dealer.map(cardEl));
    }
    dh.classList.toggle('long', S.dealer.length > 4);

    const ph = $('player-hands');
    if (!SEATED) {
      ph.classList.toggle('multi', S.hands.length > 1);
      ph.classList.toggle('many', S.hands.length > 2);
      ph.replaceChildren(...S.hands.map((h, i) => handEl(h, i, S.hands.length > 1)));
    } else {
      ph.classList.add('seated');
      const avail = Math.min(document.documentElement.clientWidth, 600) - 20;
      const nh = OCCUPIED.reduce((n, seat) => n + Math.max(1, S.hands.filter(h => h.seat === seat).length), 0);
      ph.style.setProperty('--cw', T.seatCardWidth(avail, OCCUPIED.length, nh, 80) + 'px');
      ph.replaceChildren(...OCCUPIED.map(seat => {
        const col = document.createElement('div');
        const mine = [];
        S.hands.forEach((h, i) => { if (h.seat === seat) mine.push([h, i]); });
        col.className = 'seat ' + (SEATS[seat] === 'H' ? 'human' : 'machine');
        col.style.flexGrow = Math.max(1, mine.length);
        const lab = document.createElement('div');
        lab.className = 'slabel';
        lab.innerHTML = '<span class="seatno">' + (seat + 1) + '</span>' +
          (SEATS[seat] === 'H' ? 'You' : OCCUPIED.length >= 4 ? 'M' : 'Machine');
        const hs = document.createElement('div');
        hs.className = 'seathands';
        hs.replaceChildren(...mine.map(([h, i]) => handEl(h, i, true)));
        col.append(lab, hs);
        return col;
      }));
    }

    renderFeedback();
  }
  if (!HUMAN_SEATS) $('player-area').querySelector('.label').textContent = 'Machine';
  if (SEATED) {
    document.body.classList.add('seated');
    window.addEventListener('resize', render);
  }

  // Feedback history, in a scrollable box.  Newest entries sit at the bottom,
  // next to the buttons, and the box follows them, unless the player has
  // scrolled up to read: then it stays put until they scroll back down.
  let followLog = true, logHeight = 0;
  function pinLog() {
    const f = $('feedback');
    logHeight = f.clientHeight;
    if (followLog) f.scrollTop = f.scrollHeight;
  }
  $('feedback').addEventListener('scroll', e => {
    const f = e.target;
    // The box changes height as cards are dealt and the buttons change; a
    // scroll event seen before pinLog() has caught up isn't the player's.
    if (f.clientHeight !== logHeight) return;
    followLog = f.scrollHeight - f.scrollTop - f.clientHeight < 8;
  });
  if (window.ResizeObserver) new ResizeObserver(pinLog).observe($('feedback'));

  function addLog(ok, text) {
    S.log.push({ ok: ok, text: text });
    renderFeedback();
  }

  function renderFeedback() {
    const box = $('feedback'), top = box.scrollTop;
    box.replaceChildren(...S.log.map(e => {
      if (e.summary) return summaryBlock();
      const d = document.createElement('div');
      if (e.hand) {
        d.className = 'fb sep';
        d.textContent = 'Round ' + e.hand;
      } else if (e.score) {        // round or running score: not graded
        d.className = 'fb round';
        d.textContent = e.score;
      } else {
        d.className = 'fb ' + (e.ok ? 'good' : 'bad');
        d.textContent = (e.ok ? '\u2713 ' : '\u2717 ') + e.text;
      }
      return d;
    }));
    if (!followLog) box.scrollTop = top;
    pinLog();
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
  const newHandObj = (seat, fromSplit, splitAces) =>
    ({ seat, cards: [], doubled: false, done: false, fromSplit, splitAces, result: null, gone: false });
  const seatHands = h => S.hands.filter(x => x.seat === h.seat).length;
  const seatTag = h => (HUMAN_SEATS > 1 ? 'Seat ' + (h.seat + 1) : '');

  // Take all the cards away: one empty hand per occupied seat, in playing
  // order (rightmost seat first).
  function clearTable() {
    S.dealer = [];
    S.dealerGone = false;
    S.active = -1;            // no hand is highlighted until play starts
    S.hands = T.dealOrder(SEATS).map(seat => newHandObj(seat, false, false));
  }

  async function newHand() {
    S.handNo++;
    clearTable();
    S.round = { seen: 0, rc: 0, aces: 0 };
    S.log.push({ hand: S.handNo });
    const bySeat = {};
    for (const h of S.hands) bySeat[h.seat] = h;
    if (ASK_BET) {
      render();                                   // clear the table
      await askDecision(BET);
    }
    setControls([]);

    // each seat, dealer up, each seat, dealer hole
    for (const step of T.dealSequence(SEATS)) {
      if (step.dealer) S.dealer.push(draw(step.dealer === 'up'));
      else bySeat[step.seat].cards.push(draw(true));
      render(); await sleep(150);
    }

    const up = cardValue(S.dealer[0].rank);
    const dealerBJ = isBlackjack(S.dealer);
    if (ASK_INSURANCE && up === 11) {             // before the dealer peeks
      await askDecision(INSURANCE);
      setControls([]);
    }
    if ((up === 10 || up === 11) && dealerBJ) {
      revealHole();
      return finishHand();
    }
    for (const h of S.hands) if (isBlackjack(h.cards)) h.done = true;   // naturals are paid
    if (S.hands.every(h => h.done)) {
      revealHole();
      return finishHand();
    }
    S.active = -1;
    await advance();
  }

  function curHand() { return S.hands[S.active]; }

  function promptAction() {
    const h = curHand();
    const btns = T.allowedActions(h, seatHands(h)).map(a => ({ label: ACTION_NAME[a], onClick: () => act(a) }));
    render();
    setControls(btns, HUMAN_SEATS > 1 ? { cls: 'actions', prompt: seatTag(h) } : { cls: 'actions' });
  }

  function describe(h) {
    const up = upLabel(S.dealer[0].rank);
    const c = h.cards;
    if (T.canSplit(h, seatHands(h))) {
      const v = cardValue(c[0].rank);
      const nm = v === 11 ? 'Aces' : v === 10 ? '10s' : v + 's';
      return 'pair of ' + nm + ' vs ' + up;
    }
    const t = handTotal(c);
    return (t.soft ? 'soft ' : 'hard ') + t.total + ' vs ' + up;
  }

  // A human decision: grade it, then play it.
  async function act(a) {
    if (S.busy) return;
    S.busy = true;
    const h = curHand();

    const want = T.strategyFor(h, S.dealer[0].rank, seatHands(h), STRAT);
    const situation = describe(h);
    const tag = seatTag(h);
    if (a === want) {
      S.stats.bs[0]++;
    } else {
      S.stats.bs[1]++;
      S.mistakes.push('Round ' + S.handNo + (tag ? ', ' + tag.toLowerCase() : '') + ': You ' +
                      ACTION_PAST[a] + ' on ' + situation + '; basic strategy: ' + ACTION_NAME[want]);
    }
    if (BS_FEEDBACK) addLog(a === want, (tag ? tag + ': ' : '') + (a === want ? ACTION_NAME[a]
                                     : ACTION_NAME[a] + '; should have ' + ACTION_NAME[want]));
    setControls([]);
    await perform(h, a);
    S.busy = false;
    await advance();
  }

  // A machine player's decision: basic strategy, not graded.
  async function machineAct() {
    const h = curHand();
    render();
    await sleep(MACHINE_MS);
    await perform(h, T.machineAction(h, S.dealer[0].rank, seatHands(h), STRAT));
    await advance();
  }

  // If the hand just busted: with the bust timer on, leave the cards up for
  // a second, then take them away (the place still says Bust).
  async function bustCheck(h) {
    if (!BUST_FADE || !T.isBust(h.cards)) return false;
    h.result = { text: 'Bust', cls: 'lose' };
    render();
    await sleep(BUST_FADE_MS);
    h.gone = true;
    render();
    return true;
  }

  // Carry out action a on hand h (same rules for humans and machines).
  async function perform(h, a) {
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
      const nh = newHandObj(h.seat, true, aces);
      nh.cards.push(second);
      h.fromSplit = true;
      h.splitAces = aces;
      S.hands.splice(S.active + 1, 0, nh);
      render(); await sleep(200);
      h.cards.push(draw(true));
      if (T.splitHandDone(h, seatHands(h))) h.done = true;
    }
    if (await bustCheck(h)) return;
    render();
    await sleep(200);
  }

  // Move to the next unfinished hand (any seat), or to the dealer.
  async function advance() {
    while (S.active < S.hands.length && (S.active < 0 || curHand().done)) {
      S.active++;
      if (S.active < S.hands.length) {
        const h = curHand();
        if (h.cards.length === 1) {       // second hand of a split gets its card now
          render(); await sleep(200);
          h.cards.push(draw(true));
          if (T.splitHandDone(h, seatHands(h))) h.done = true;
          render(); await sleep(200);
        }
      }
    }
    if (S.active < S.hands.length) {
      return SEATS[curHand().seat] === 'M' ? machineAct() : promptAction();
    }
    await dealerPlay();
  }

  async function dealerPlay() {
    S.active = -1;
    revealHole();
    render();
    await sleep(400);
    if (T.dealerShouldDraw(S.hands)) {
      while (T.dealerHits(S.dealer, H17)) {
        S.dealer.push(draw(true));
        render();
        if (BUST_FADE && T.isBust(S.dealer)) {
          await sleep(BUST_FADE_MS);
          S.dealerGone = true;
          break;
        }
        await sleep(450);
      }
    }
    finishHand();
  }

  function finishHand() {
    S.active = -1;
    for (const h of S.hands) h.result = T.handResult(h, S.dealer);
    render();
    askCount(QUIZ_ORDER[0]);
  }

  // ---------- betting and insurance ----------
  // Yes/no decisions graded against the two graphs of the Advanced Strategy
  // chart.  They change nothing in the play: there's no money on the table.
  // With insurance on offer, the bet is graded with it (the chart's "player
  // ahead with insurance").
  const BET = {
    prompt: 'Your bet?', stat: 'bet', buttons: ['Low', 'High'],
    want: c => betHigh(c, { h17: H17, insurance: ASK_INSURANCE }),
    right: yes => 'Bet ' + (yes ? 'high' : 'low'),
    wrong: yes => 'Bet ' + (yes ? 'high; should be low' : 'low; should be high'),
  };
  const INSURANCE = {
    prompt: 'Insurance?', stat: 'ins', buttons: ['Decline', 'Accept'],
    want: insure,
    right: yes => 'Insurance ' + (yes ? 'accepted' : 'declined'),
    wrong: yes => 'Insurance ' + (yes ? 'accepted; should decline' : 'declined; should accept'),
  };

  function askDecision(q) {
    const counts = trueCounts(DECKS, S.seen, S.rc, S.aces);
    const want = q.want(counts);
    let answered = false;
    return new Promise(resolve => {
      setControls(q.buttons.map((label, i) => ({
        label: label,
        onClick: el => {
          if (answered) return;
          answered = true;
          const yes = i === 1, ok = yes === want;
          S.stats[q.stat][ok ? 0 : 1]++;
          addLog(ok, ok ? q.right(yes) : q.wrong(yes) + ' (' + describeCounts(counts) + ')');
          markAnswer(el, ok);
          setTimeout(resolve, 700);
        },
      })), { prompt: q.prompt, cls: 'quiz' });
    });
  }

  // Color the button tapped and put a check or cross beside the prompt.
  function markAnswer(el, ok) {
    el.classList.add(ok ? 'right' : 'wrong');
    const mark = document.createElement('div');
    mark.className = 'mark ' + (ok ? 'good' : 'bad');
    mark.textContent = ok ? '✓' : '✗';
    $('controls').querySelector('.prompt').appendChild(mark);
  }

  // ---------- count quiz ----------
  // Quizzes after each hand, in order: this round's cards, count and aces
  // (if 'Query user for round score'), then cards seen, running count, aces seen.
  const QUIZ = {
    rseen: { prompt: 'Cards this round?', label: 'Round cards', fmt: String,
             value: () => S.round.seen, choices: c => window5(c, randInt, 0) },
    rrc:   { prompt: 'Count this round?', label: 'Round count', fmt: fmtSigned,
             value: () => S.round.rc, choices: c => window5(c, randInt) },
    races: { prompt: 'Aces this round?', label: 'Round aces', fmt: String,
             value: () => S.round.aces, choices: c => roundAceChoices(c, randInt) },
    seen: { prompt: 'Cards seen so far?', label: 'Cards seen', fmt: String,
            value: () => S.seen, choices: c => window5(c, randInt, 0) },
    rc:   { prompt: 'Running count?', label: 'Count', fmt: fmtSigned,
            value: () => S.rc, choices: c => window5(c, randInt) },
    aces: { prompt: 'Aces seen?', label: 'Aces', fmt: String,
            value: () => S.aces, choices: c => aceChoices(c, DECKS, randInt) },
  };
  const QUIZ_ORDER = [QUIZ_ROUND && 'rseen', QUIZ_ROUND && 'rrc', QUIZ_ROUND && 'races',
                      TRACK_SEEN && 'seen', 'rc', TRACK_ACES && 'aces'].filter(Boolean);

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
        markAnswer(el, ok);
        const after = QUIZ_ORDER[QUIZ_ORDER.indexOf(kind) + 1];
        const next = () => (after ? askCount(after) : endOfHand());
        setTimeout(next, 700);
      },
    })), { prompt: prompt, cls: 'quiz' });
  }

  function endOfHand() {
    // After the quizzes, so the score lines never give an answer away.  The
    // round's own score is shown only if it was asked for.
    if (SHOW_ROUND) {
      const running = roundScore(S.seen, S.rc, S.aces);
      if (QUIZ_ROUND) {
        S.log.push({ score: 'Round: ' + roundScore(S.round.seen, S.round.rc, S.round.aces) },
                   { score: 'Running: ' + running });
      } else {
        S.log.push({ score: running });
      }
    }
    if (S.shoeDone) return summary();
    newHand();
  }

  // ---------- summary ----------
  // The end of the shoe: the results go into the history as its last block, so
  // the whole shoe can still be scrolled back through, under an empty table.
  function summary() {
    S.log.push({ summary: true });
    clearTable();
    render();
    setControls([{ label: 'Deal another shoe', onClick: () => location.reload() }]);
  }

  function summaryBlock() {
    const add = (parent, tag, cls, text) => {
      const el = document.createElement(tag);
      el.className = cls;
      if (text !== undefined) el.textContent = text;
      parent.appendChild(el);
      return el;
    };
    const box = document.createElement('div');
    box.className = 'fb summary';
    add(box, 'div', 'sumtitle', 'Shoe Complete');
    add(box, 'div', '', DECKS + (DECKS === 1 ? ' deck' : ' decks') + ', ' +
      S.handNo + (S.handNo === 1 ? ' round, ' : ' rounds, ') + (SEATED ? 'table ' + SEATS + ', ' : '') +
      S.seen + ' cards seen' + (TRACK_ACES ? ', ' + S.aces + (S.aces === 1 ? ' ace' : ' aces') : '') +
      '. Final running count ' + fmtSigned(S.rc) + '.');
    const table = add(box, 'table', '');
    const row = (name, [right, wrong]) => {
      const tr = add(table, 'tr', '');
      add(tr, 'th', '', name);
      add(tr, 'td', 'good', '\u2713 ' + right);
      add(tr, 'td', 'bad', '\u2717 ' + wrong);
      add(tr, 'td', '', right + wrong ? Math.round(100 * right / (right + wrong)) + '%' : '\u2013');
    };
    if (QUIZ_ROUND) {
      row('Cards this round', S.stats.rseen);
      row('Count this round', S.stats.rrc);
      row('Aces this round', S.stats.races);
    }
    if (TRACK_SEEN) row('Cards seen', S.stats.seen);
    row('Running count', S.stats.rc);
    if (TRACK_ACES) row('Aces seen', S.stats.aces);
    if (GRADE_PLAY) row('Strategy', S.stats.bs);
    if (ASK_BET) row('Bet', S.stats.bet);
    if (ASK_INSURANCE) row('Insurance', S.stats.ins);
    if (GRADE_PLAY && S.mistakes.length) {
      add(box, 'div', 'sumhead', 'Strategy mistakes');
      const ul = add(box, 'ul', 'mistakes');
      for (const m of S.mistakes) add(ul, 'li', '', m);
    }
    return box;
  }

  // ---------- go ----------
  window.__bj = S;   // for debugging / automated tests
  newHand();
})();
