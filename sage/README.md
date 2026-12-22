# Blackjack strategy computations

Sage scripts that compute blackjack strategy and expected value (EV) from first principles, and the
posters drawn from the results. All of them assume an infinite deck, double after split, a dealer who peeks,
and 3:2 blackjack; each script's opening comment has its full card model and rules.

Two variables run through everything here: `x` is the Hi-Lo true count, and `y` is the ace density, in aces per
deck remaining (4 in a full deck). `S17` and `H17` in a file name mean the dealer stands on or hits soft 17.

## Tracked by git

### Scripts

| File | What it does |
|------|--------------|
| `basic_strategy.sage` | Basic strategy and the EV of the game for a full deck. |
| `count_strategy.sage` | The same as exact functions of `x`: count indexes, break-even count, EV with a bet spread (`--spread`). |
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

The solver's output, as compressed Sage pickles. **Git has no copy**, and each takes from about 15 minutes to over
an hour to solve again on samsung.

| File | `y` range | Slices | Size |
|------|-----------|--------|------|
| `ace_strategy_S17_y0-2.sobj` | 0–2 | 50 | 68 MB |
| `ace_strategy_S17.sobj` | 2–6 | 200 | 384 MB |
| `ace_strategy_S17_y6-10.sobj` | 6–10 | 100 | 203 MB |
| `ace_strategy_H17.sobj` | 0–5 | 250 | 442 MB |
| `ace_strategy_H17_y2-6.sobj` | 2–6 (needed for 5–6) | 200 | 415 MB |
| `ace_strategy_H17_y6-10.sobj` | 6–10 | 100 | 232 MB |

The `y` range is cut into slices, each solved exactly at its middle. A slice holds the best plays and the boundaries
between them for every hand and dealer card, the EV of the game (without insurance) and where it is positive.
The boundaries and EVs are exact polynomials in `x` and `y`, which is why the files are so big.

`ace_diagram.sage` and `ace_strategy.sage --report-only` load and join **every** `ace_strategy_<rule>*.sobj` here
(except names containing `.state.` or `.tmp.`), so don't leave other solutions under such names.

### Caches and leftovers: safe to delete

| File | What it's for |
|------|---------------|
| `ace_diagram_{S17,H17}.cache.sobj` | The traced poster curves. With them a layout change redraws in under a minute; without them all the solutions are loaded and traced again, about 10 minutes or more. Rebuilt when a solution's size or modification time changes. |
| `ace_curvature_S17.pts.sobj` | The boundary points for `ace_curvature.sage`, so a rerun needn't load the solution. |
| `ace_strategy_*.state*.sobj` | Solver checkpoints, there only during or after an interrupted run. Needed for `--resume`; useless once the solution is saved. |
| `*.sage.py` | Python that Sage generates each time a script runs. |
| `*.log` | Progress output from past runs. |
| `ace_strategy_{S17,H17}-600dpi.png` | Poster rasters, from `export-poster.sh`. |
| `ace_strategy_{S17,H17}.gif` | Posters converted by hand; not updated by any script, so they can be out of date. |

## Regenerating

From this directory:

```
# solve one range (hours in total for all six files; ranges and slice counts are in the table above)
./ace_strategy.sage --ymin 0 --ymax 2 --samples 50 --no-report --save ace_strategy_S17_y0-2.sobj
./ace_strategy.sage --h17 --ymin 0 --ymax 5 --samples 250 --no-report --save ace_strategy_H17.sobj

# reports
./ace_strategy.sage --report-only > ace_strategy_S17.out
./ace_strategy.sage --h17 --report-only > ace_strategy_H17.out

# posters
./ace_diagram.sage --rule S17 && ./export-poster.sh ace_strategy_S17.svg
./ace_diagram.sage --rule H17 && ./export-poster.sh ace_strategy_H17.svg
```

Loading all the solutions for one rule takes several minutes and up to about 14 GB of RAM.
