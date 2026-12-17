#!/bin/sh
# Fire against the fastest Mojo versions. Run bench/mojo/run.sh first: this reuses the Fire objects
# and word lists it leaves in .fire-build/mojo. Mojo is built for this CPU, which needs AVX2.
set -eu
cd "$(dirname "$0")/../.."
W=.fire-build/mojo
S=bench/mojo
[ -f $W/flev.o ] || { echo 'run sh bench/mojo/run.sh first' >&2; exit 1; }
mojo build --emit object $S/best.mojo -o $W/best.o
gcc -O3 -march=native -DFIRE_GRID_CPU_ONLY -I runtime -c $S/best.c -o $W/best-driver.o
gcc -no-pie $W/best-driver.o $W/shim.o $W/dist.o $W/fsqt.o $W/flog.o $W/fadler.o $W/flev.o $W/grid.o \
    $W/best.o -lm -o $W/best
$W/best
