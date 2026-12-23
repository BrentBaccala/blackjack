#!/bin/sh
# Solve both rules over ace density 0..10, in pieces of 50 slices: each process keeps its
# slices in memory (about 45 MB each), so a long range in one run fills the RAM.
# Restartable: finished pieces are skipped, an unfinished one resumes.
set -e
cd "$(dirname "$0")"
r() {   # rule ymin ymax
    out=ace_strategy_$1_y$2-$3.sobj
    [ -e $out ] && return
    [ $1 = H17 ] && opt=--h17 || opt=
    echo "== $1 y $2-$3"
    nice -n 10 ./ace_strategy.sage $opt --samples 50 --ymin $2 --ymax $3 --no-report --resume \
        --state $1_y$2-$3.state.sobj --save $out
}
for y in 0 1 2 3 4 5; do r H17 $y $((y + 1)); done
r H17 6 8; r H17 8 10
r S17 0 2
for y in 2 3 4 5; do r S17 $y $((y + 1)); done
r S17 6 8; r S17 8 10
echo ALL DONE
