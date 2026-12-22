"""Run with:  python3 -m unittest discover ~/blackjack/simulator"""
import itertools
import json
import os
import pathlib
import random
import subprocess
import unittest
from concurrent.futures import ThreadPoolExecutor

import simulator as sim

HERE = pathlib.Path(__file__).parent


def run(shoes, **options):
    """The simulator's log for the given shoes, and the game."""
    log, shoes = [], iter(shoes)
    game = sim.Game(new_shoe=lambda: list(next(shoes)), log=log.append, **options)
    game.play_shoe()
    return log, game


class AgainstTrainer(unittest.TestCase):
    def test_strategy_tables(self):
        """Every one- to three-card hand, up card, deck class and rule."""
        cases = [(list(cards), up, decks, h17, dbl, spl)
                 for n in (2, 3) for cards in itertools.combinations_with_replacement(sim.RANKS, n)
                 for up in sim.RANKS for decks in (1, 2, 6)
                 for h17 in (False, True) for dbl in (False, True) for spl in (False, True)
                 if sim.hand_total(list(cards))[0] <= 21]
        js = '''const {basicStrategy} = require(process.argv[1]);
            const cases = JSON.parse(require("fs").readFileSync(0));
            console.log(JSON.stringify(cases.map(([c, up, decks, h17, canDouble, canSplit]) =>
              basicStrategy(c.map(rank => ({rank})), up, {decks, h17, canDouble, canSplit}))))'''
        out = subprocess.run(['node', '-e', js, str(HERE.parent / 'www' / 'strategy.js')],
                             input=json.dumps(cases), capture_output=True, text=True, check=True).stdout
        for case, want in zip(cases, json.loads(out), strict=True):
            self.assertEqual(sim.basic_strategy(*case), want, case)

    def test_same_log_as_trainer(self):
        """Whole shoes, dealt by the trainer's own code and replayed here."""
        games = [dict(decks=d, players=p, h17=h, multi=m)
                 for d in (1, 2, 6, 8) for p in range(1, 6) for h in (False, True) for m in (False, True)
                 for _ in range(40 // d)]
        def trainer(batch):
            return json.loads(subprocess.run(['node', str(HERE / 'trainer_log.js'), json.dumps(batch)],
                                             capture_output=True, text=True, check=True).stdout)
        workers = min(3, os.cpu_count() or 1)
        batches = [games[i::workers] for i in range(workers)]
        with ThreadPoolExecutor(workers) as pool:
            results = [pair for batch, res in zip(batches, pool.map(trainer, batches))
                       for pair in zip(batch, res, strict=True)]
        self.assertEqual(len(results), len(games))
        splits = reshuffles = 0
        for g, t in results:
            log, _ = run(t['shoes'], players=g['players'], decks=g['decks'], h17=g['h17'],
                         strategy_decks=None if g['multi'] else g['decks'])
            self.assertEqual(log, t['log'], g)
            splits += sum(line.endswith('Split') for line in log)
            reshuffles += len(t['shoes']) > 1
        self.assertGreater(splits, 100)       # the runs did cover these
        self.assertGreater(reshuffles, 100)


class Penetration(unittest.TestCase):
    def test_stops_after_the_round_that_reaches_the_cut_card(self):
        for seed in range(50):
            rng = random.Random(seed)
            shoes = [rng.sample(sim.RANKS * 24, 312) for _ in range(2)]
            full, _ = run(shoes, players=3, decks=6)
            log, game = run(shoes, players=3, decks=6, penetration=0.75)
            self.assertEqual(log, full[:len(log)])
            self.assertLess(len(log), len(full))
            self.assertGreaterEqual(game.dealt, 234)
            # one round fewer would not have got there
            game = sim.Game(3, 6, new_shoe=lambda: list(shoes[0]), log=lambda line: None)
            for _ in range(sum(line.startswith('Round') for line in log) - 1):
                game.play_round()
            self.assertLess(game.dealt, 234)


if __name__ == '__main__':
    unittest.main()
