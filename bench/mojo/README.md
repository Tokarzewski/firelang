# Fire against Mojo on x86-64

The published comparisons were measured on Apple silicon. This runs some of the same workloads
on x86-64 Linux, with ports of the Fire kernels to Mojo 1.2.0 and one C driver for all of them.

```sh
sh bootstrap/build.sh --seed                 # rebuild after switching Fire revisions
sh bench/mojo/run.sh                          # Mojo built for this CPU
MOJO_TARGET_CPU=x86-64 sh bench/mojo/run.sh   # Mojo built for the baseline CPU, as Fire targets
```

Needs mojo 1.2.0, gcc, binutils, rustc, curl and libz3 on `PATH`. The word lists are downloaded
and checked against their SHA-256.

The [manual Linux workflow](https://github.com/justrach/firelang/actions/workflows/mojo.yml) builds Fire from the C seed, pins both runs to the same logical CPU, and saves `baseline.txt` and `native.txt`. Only Mojo’s CPU target changes between the two runs. Rust and the C driver use the host CPU in both.

## Linux x86-64 results with Fire v0.1.0

The benchmark at `2a53682` used the `v0.1.0` compiler sources, Mojo 1.2.0, rustc 1.100.1 and GCC 13.3.0 on an Ubuntu 24.04 GitHub-hosted runner. Both runs passed the integer reference checks, Adler-32 checksum and full edit-distance comparisons. Medians below are in ns/call for integers and ms for batches (20, 12 and 10 rounds respectively). Lower is better. Compare within each run, not against the different machine in the original submission.

Fire was fastest for log10. Mojo’s hardware square root beat Fire, while Fire beat Mojo’s Newton implementation. Mojo also led on Adler-32 and edit distance. Fire’s integer lowering can change the algorithm, so the Mojo source port and the alternative Mojo implementations are shown separately.

### Mojo targeting baseline x86-64

| Workload | Fire | Mojo source port | Mojo bit trick / hardware sqrt | Rust std |
| :-- | --: | --: | --: | --: |
| log10, predictable inputs | 1.38 | 1.95 | 2.24 | 1.88 |
| log10, random inputs | 1.48 | 4.89 | 2.26 | 5.12 |
| isqrt, predictable inputs | 6.96 | 10.38 | 2.10 | 6.37 |
| isqrt, random inputs | 6.99 | 22.29 | 2.10 | 12.25 |
| Adler-32, 128 MiB | 151.36 | 79.71 | — | — |

| Edit distance | Fire scalar | Mojo scalar | Fire SIMD 8 | Mojo SIMD 8 | Mojo SIMD 16 |
| :-- | --: | --: | --: | --: | --: |
| 2,556 pairs | 169.60 | 40.15 | 8.89 | 8.18 | 9.56 |
| 7,656 pairs | 1789.23 | 414.38 | 70.66 | 67.14 | 73.07 |

### Mojo targeting the host CPU

| Workload | Fire | Mojo source port | Mojo bit trick / hardware sqrt | Rust std |
| :-- | --: | --: | --: | --: |
| log10, predictable inputs | 1.36 | 1.93 | 2.95 | 1.87 |
| log10, random inputs | 1.48 | 4.84 | 2.98 | 5.13 |
| isqrt, predictable inputs | 6.94 | 10.36 | 1.49 | 6.36 |
| isqrt, random inputs | 7.09 | 22.42 | 1.50 | 12.34 |
| Adler-32, 128 MiB | 151.14 | 81.00 | — | — |

| Edit distance | Fire scalar | Mojo scalar | Fire SIMD 8 | Mojo SIMD 8 | Mojo SIMD 16 |
| :-- | --: | --: | --: | --: | --: |
| 2,556 pairs | 170.44 | 34.75 | 8.89 | 8.41 | 8.06 |
| 7,656 pairs | 1818.02 | 354.30 | 70.58 | 66.20 | 54.09 |

## Fastest Mojo versions against Fire v0.1.0

The tables above compare ports of Fire's source. This section asks a different question: how fast
can Mojo code get on the same workloads? The kernels in `best.mojo` are **not ports**. They use
different methods from Fire's sources, so the gaps below say what Mojo code can reach, not how the
two compilers compare. Fire is shown in its fastest available form (for edit distance, the SIMD
sweep that `.pairs.map` emits, next to its scalar version).

```sh
sh bench/mojo/run.sh     # builds the Fire objects and word lists
sh bench/mojo/best.sh    # Mojo built for this CPU; needs AVX2
```

| Workload | Fire v0.1.0 | Mojo, fastest | Faster |
| :-- | --: | --: | :-- |
| log10, predictable inputs (ns/call) | 1.76 | 1.76 | tie |
| log10, random inputs (ns/call) | 1.76 | 1.77 | tie |
| isqrt, predictable inputs (ns/call) | 4.20 | **2.72** | Mojo 1.5× |
| isqrt, random inputs (ns/call) | 4.89 | **2.73** | Mojo 1.8× |
| Adler-32, 128 MiB (ms) | 253.39 | **16.06** | Mojo 15.8× |
| Edit distance, 2,556 pairs (ms) | 11.00 (SIMD), 263.13 (scalar) | **1.88** | Mojo 5.9× over Fire's SIMD |
| Edit distance, 7,656 pairs (ms) | 93.69 (SIMD), 2721.03 (scalar) | **8.55** | Mojo 11× over Fire's SIMD |

Fire `e2ec126` (same compiler sources as v0.1.0), Mojo 1.2.0, AMD Ryzen 9 3900X, WSL2, medians of
three runs pinned to one core with `taskset`, each run kept only when the core and its sibling thread
were otherwise idle. Fire and Mojo alternate inside each run. Lower is better. This used logical CPU 2,
not the CPU 4 of the tables above, because other work was running on CPU 4 at the time.

What the Mojo kernels do:

- **log10:** a bit count and a table of powers of ten. All 32 table indices are listed so that no
  range check remains. It ties with Fire's v0.1.0 code: the two compile to about the same work.
- **isqrt:** the hardware square root, corrected for rounding.
- **Adler-32:** AVX2 sum-of-bytes and multiply-add instructions over 32 bytes at a time. Fire's source
  uses four scalar lanes.
- **Edit distance:** Myers' bit-parallel method, running four word pairs at once in 256-bit vectors,
  with the texts sorted by length. Eight at once was slower. Fire's sweep is the diagonal method.
  The first batched version was slower than the single-pair one and was rewritten.

Every answer is checked against a textbook implementation before timing: random inputs for log10 and
isqrt, edge lengths and `0xff` data for Adler-32, and 7,593 random word pairs up to 750 characters
for edit distance. Not tried: using several cores.

Scalar edit distance has one difference the earlier tables did not mention. Fire's kernel allocates
and frees its row buffer for each word pair, while the Mojo port reuses one buffer. A Mojo variant
that allocates per pair measured within about 1% of the reused one (41.4 against 41.4 ms for 2,556
pairs, 431.6 against 432.5 ms for 7,656, baseline build, two idle runs), so it does not explain the gap.

## Original results from [PR #7](https://github.com/justrach/firelang/pull/7)

AMD Ryzen 9 3900X, WSL2, pinned to one core with `taskset`, 2026-12-16, Fire 106d21d. Medians;
lower is better, **bold** is the faster one. Rust is built with `target-cpu=native` only.

### Same CPU target: Fire and Mojo both on baseline x86-64

| Workload | Fire | Mojo | Faster |
| :-- | --: | --: | :-- |
| log10, predictable inputs (ns/call) | 6.47 | **2.39** | Mojo 2.7× |
| log10, random inputs (ns/call) | 18.23 | **5.01** | Mojo 3.6× |
| isqrt, predictable inputs (ns/call) | 43.12 | **23.61** | Mojo 1.8× |
| isqrt, random inputs (ns/call) | 54.76 | **27.07** | Mojo 2.0× |
| Adler-32, 128 MiB (ms) | 304.60 | **35.20** | Mojo 8.7× |
| Levenshtein scalar, 2,556 pairs (ms) | 268.87 | **41.48** | Mojo 6.5× |
| Levenshtein scalar, 7,656 pairs (ms) | 2929.45 | **439.51** | Mojo 6.7× |
| Levenshtein SIMD 8 lanes, 2,556 pairs (ms) | **10.02** | 10.19 | Fire 1.02× |
| Levenshtein SIMD 8 lanes, 7,656 pairs (ms) | **88.33** | 91.61 | Fire 1.04× |

### Mojo built for this CPU, with rewrites and Rust

| Workload | Fire | Mojo, same algorithm | Mojo, rewritten | Rust std |
| :-- | --: | --: | --: | --: |
| log10, predictable inputs (ns/call) | 6.48 | 2.44 | 2.93 | **2.27** |
| log10, random inputs (ns/call) | 18.43 | 5.22 | **3.01** | 5.48 |
| isqrt, predictable inputs (ns/call) | 43.62 | 23.71 | **2.57** | 9.08 |
| isqrt, random inputs (ns/call) | 54.80 | 28.30 | **2.59** | 12.10 |
| Adler-32, 128 MiB (ms) | 305.38 | **24.38** | | |
| Levenshtein scalar, 2,556 pairs (ms) | 272.54 | **41.57** | | |
| Levenshtein scalar, 7,656 pairs (ms) | 2881.92 | **436.08** | | |
| Levenshtein SIMD, 2,556 pairs, 8 lanes (ms) | 9.90 | | **8.52** | |
| Levenshtein SIMD, 7,656 pairs, 8 lanes (ms) | 85.80 | | **72.19** | |
| Levenshtein SIMD, 7,656 pairs, 16 lanes (ms) | | | **67.60** | |

"Rewritten" means a bit count and table (log10), the hardware square root (isqrt) or a hand-written SIMD sweep.

## Reading the original results

- Scalar code: the Mojo ports were 1.8 to 13 times faster than Fire (1.8 to 9 times with the
  baseline build). The x86-64 code Fire emitted for the integer kernels keeps intermediate values
  on the stack.
- SIMD edit distance: at the same CPU baseline Fire's 8-lane sweep was 2 to 4% faster than Mojo's,
  compared within that run. Mojo took 14 to 21% less time only when built for this CPU.
- At `106d21d` the square root and log10 rewrites were ARM64-only. Since `v0.1.0`, eligible trees and bounded Newton loops also use optimized x86-64 code in checked builds and trusted exports. Matching source algorithms need not imply matching machine instructions.

## Fairness notes

- The first Mojo SIMD sweep finished each diagonal with a scalar loop and was slower than Fire's.
  It was changed to overlap the last vector block after that result was seen.
- The integer kernels are built with `--system` and without their `requires` lines, to export a
  symbol. At the original revision, the first 150 instructions of each matched the checked build.
- Fire's SIMD sweep is the one `.pairs.map` emits, run by `runtime/distances.c`; Mojo's sweep runs
  under the same scheduler.
- Not measured: Apple silicon, Metal, Zig and build times. One machine only.
