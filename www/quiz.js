// Answer windows for the count quizzes.  Each quiz offers 5 consecutive
// numbers containing the correct answer.  Pure functions: the random slot
// comes from the caller's randInt(n) (uniform 0..n-1), so node tests can
// pass a fixed one.  Works in the browser (window.BJQuiz) and node (require).

(function (global) {
  'use strict';

  const N = 5;

  // 5 consecutive numbers containing `correct`, kept inside [lo, hi] where
  // possible (either bound may be omitted), with `correct` in a random one of
  // the slots that satisfy the bounds.
  function window5(correct, randInt, lo, hi) {
    let minStart = correct - (N - 1), maxStart = correct;
    if (lo !== undefined) minStart = Math.max(minStart, lo);
    if (hi !== undefined) maxStart = Math.min(maxStart, hi - (N - 1));
    if (maxStart < minStart) maxStart = minStart;  // range narrower than 5: honour lo
    const start = maxStart - randInt(maxStart - minStart + 1);
    return Array.from({ length: N }, (_, i) => start + i);
  }

  // 'Aces seen?' window.  Fixed at 0..4 while that can still hold the answer
  // (single deck: up to 4 aces; more decks: up to 2 aces, so the player can't
  // read the count off the window late in the shoe).  After that it slides
  // like the other quizzes, never below 0 and never above the aces in the shoe
  // (4 per deck).  The counts keep going when a fresh shoe is shuffled in
  // mid-hand, so the answer can pass 4*decks; then the ceiling is the answer
  // itself, i.e. the window slides just far enough to include it.
  function aceChoices(correct, decks, randInt) {
    const fixedUpTo = decks <= 1 ? 4 : 2;
    if (correct <= fixedUpTo) return [0, 1, 2, 3, 4];
    return window5(correct, randInt, 0, Math.max(4 * decks, correct));
  }

  // 'Aces this round?' window: fixed at 0..4 unless the round saw more than
  // 4 aces, then it slides just far enough to include the answer.
  function roundAceChoices(correct, randInt) {
    return aceChoices(correct, 1, randInt);
  }

  // Round score: TOTAL, the Hi-Lo sum as '-plus-N' / '-minus-N' (or
  // '-even' when 0), then '-and-' and the aces (or 'none').
  //   roundScore(5, 1, 0) -> '5-plus-1-and-none'   roundScore(7, 0, 1) -> '7-even-and-1'
  function roundScore(cards, count, aces) {
    const c = count > 0 ? '-plus-' + count : count < 0 ? '-minus-' + (-count) : '-even';
    return cards + c + '-and-' + (aces ? String(aces) : 'none');
  }

  const api = { window5, aceChoices, roundAceChoices, roundScore };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else global.BJQuiz = api;
})(this);
