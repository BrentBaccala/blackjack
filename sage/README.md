# Blackjack strategy computations

Sage scripts that compute blackjack strategy and expected value (EV) from first principles, and the
posters drawn from the results. All of them assume an infinite deck, double after split, a dealer who peeks,
3:2 blackjack, and late surrender; each script's opening comment has its full card model and rules.

Two variables run through everything here: `x` is the Hi-Lo true count, and `y` is the ace density, in aces per
deck remaining (4 in a full deck). `S17` and `H17` in a file name mean the dealer stands on or hits soft 17.

## Surrender

Late surrender (give up the first two cards for half the bet, once the dealer has peeked and has no blackjack; not
after a split) is on by default everywhere. Its plays are coded `Xh`, `Xs` and `Xp`: surrender, and if you can't, hit,
stand or split. So the same chart serves for a game without surrender: ignore the X. `--no-surrender` leaves it out of
`basic_strategy.sage`, `count_strategy.sage`, the report of `ace_strategy.sage` and the poster of `ace_diagram.sage`.
The saved solutions hold both games, so that option needs no new solve.

There is no "surrender, else double": a double is worth at most twice a hit, so when it loses, hitting loses less.
Surrender doesn't move the insurance index either: it is only on offer after the peek, when the insurance bet is settled.

## Tracked by git

### Scripts

| File | What it does |
|------|--------------|
| `basic_strategy.sage` | Basic strategy and the EV of the game for a full deck. |
| `count_strategy.sage` | The same as exact functions of `x`: count indexes, break-even count, EV with a bet spread (`--spread`). |
| `solve-all.sh` | Runs `ace_strategy.sage` over the whole range for both rules, in pieces. |
| `ace_strategy.sage` | The two-count solver: best plays and EV as exact functions of `x` and `y`. Saves the solution as `.sobj` and prints the report, including insurance. |
| `ace_exact_core.sage` | The computation behind `ace_strategy.sage`. Not run by itself; the three `ace_*.sage` scripts load it. |
| `ace_diagram.sage` | Draws the poster SVG from the saved solution. |
| `export-poster.sh` | Turns a poster SVG into a vector PDF and a PNG (600 dpi by default), with Playwright's Chromium and Ghostscript. |
| `ace_curvature.sage` | Measures how far the strategy boundaries are from straight lines. |
| `ace_density_chart.py` | Draws the standalone chart of ace density by cards seen and aces seen (plain Python, matplotlib). |

### Results

These are generated, but kept in git because they are what the scripts are for.

| File | Made by |
|------|---------|
| `ace_strategy_{S17,H17}.out` | The text reports, from `ace_strategy.sage --report-only`. |
| `ace_strategy_{S17,H17}.svg` | The posters, from `ace_diagram.sage`. |
| `ace_strategy_{S17,H17}.pdf` | The posters for print, from `export-poster.sh`. |
| `ace_curvature_S17.out` | The report from `ace_curvature.sage --piecewise`. |
| `ace_density.{svg,pdf,png}` | The chart from `ace_density_chart.py`. |

## Not tracked by git

`*.sobj`, `*.log` and `*.sage.py` are ignored by `../.gitignore`. The poster PNGs and GIFs aren't ignored, so they
show up as untracked in `git status`.

### Solutions: keep these

The solver's output, as compressed Sage pickles. **Git has no copy**, and each takes about 20 minutes to solve again
on samsung (5 hours for all of them). Each file has 50 slices.

| File | `y` range | Size |
|------|-----------|------|
| `ace_strategy_S17_y0-2.sobj` | 0–2 | 75 MB |
| `ace_strategy_S17_y2-3.sobj` | 2–3 | 89 MB |
| `ace_strategy_S17_y3-4.sobj` | 3–4 | 99 MB |
| `ace_strategy_S17_y4-5.sobj` | 4–5 | 107 MB |
| `ace_strategy_S17_y5-6.sobj` | 5–6 | 116 MB |
| `ace_strategy_S17_y6-8.sobj` | 6–8 | 112 MB |
| `ace_strategy_S17_y8-10.sobj` | 8–10 | 101 MB |
| `ace_strategy_H17_y0-1.sobj` | 0–1 | 78 MB |
| `ace_strategy_H17_y1-2.sobj` | 1–2 | 89 MB |
| `ace_strategy_H17_y2-3.sobj` | 2–3 | 100 MB |
| `ace_strategy_H17_y3-4.sobj` | 3–4 | 107 MB |
| `ace_strategy_H17_y4-5.sobj` | 4–5 | 118 MB |
| `ace_strategy_H17_y5-6.sobj` | 5–6 | 128 MB |
| `ace_strategy_H17_y6-8.sobj` | 6–8 | 124 MB |
| `ace_strategy_H17_y8-10.sobj` | 8–10 | 121 MB |

The `y` range is cut into slices, each solved exactly at its middle. A slice holds the best plays and the boundaries
between them for every hand and dealer card, the EV of the game (without insurance), what surrender adds to it, and where it is positive with and without surrender.
The boundaries and EVs are exact polynomials in `x` and `y`, which is why the files are so big.

`ace_diagram.sage` and `ace_strategy.sage --report-only` load and join **every** `ace_strategy_<rule>*.sobj` here
(except names containing `.state.` or `.tmp.`), so don't leave other solutions under such names. For `ace_diagram.sage` the names must give the range, as above.

### Caches and leftovers: safe to delete

| File | What it's for |
|------|---------------|
| `ace_diagram_{S17,H17}.cache.sobj` | The traced poster curves. With them a layout change redraws in under a minute; without them all the solutions are loaded and traced again, about 10 minutes or more. Rebuilt when a solution's size or modification time changes. |
| `ace_curvature_S17.pts.sobj` | The boundary points for `ace_curvature.sage`, so a rerun needn't load the solution. |
| `*.state*.sobj` | Solver checkpoints, there only during or after an interrupted run. Needed for `--resume`; useless once the solution is saved. |
| `*.sage.py` | Python that Sage generates each time a script runs. |
| `*.log` | Progress output from past runs. |
| `ace_strategy_{S17,H17}-600dpi.png` | Poster rasters, from `export-poster.sh`. |
| `ace_strategy_{S17,H17}.gif` | Posters converted by hand; not updated by any script, so they can be out of date. |

## Regenerating

From this directory:

```
# solve everything, one file after another; skips files that exist, resumes an interrupted one
./solve-all.sh

# reports
./ace_strategy.sage --report-only > ace_strategy_S17.out
./ace_strategy.sage --h17 --report-only > ace_strategy_H17.out

# posters
./ace_diagram.sage --rule S17 && ./export-poster.sh ace_strategy_S17.svg
./ace_diagram.sage --rule H17 && ./export-poster.sh ace_strategy_H17.svg
```

A solver process keeps its slices in memory, about 45 MB each, and every worker of a resumed run gets a copy: that is why
the range is solved in files of 50 slices. Drawing a poster loads up to 4 files at a time, about 3 GB each
(`--jobs 2` for less). Without its cache a poster takes about 10 minutes, and a report longer.
