/* Fire's fastest form of each workload against the fastest Mojo versions in best.mojo. */
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "grid.h"

uint64_t flog(uint64_t), fsqt(uint64_t), best_log(uint64_t), best_sqrt(uint64_t);
uint64_t fire_adler(uint64_t, const uint8_t *, uint64_t), best_adler(uint64_t, const uint8_t *, uint64_t);
uint64_t *fire_lev(const uint64_t *, uint64_t, uint64_t), *best_lev(const uint64_t *, uint64_t, uint64_t);
int fire_grid_main(void);
extern Sweep fire_vec;

#define DIE(...) do { fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); exit(1); } while (0)
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e9 + t.tv_nsec; }
static int cmpd(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static uint64_t rnd(void) { static uint64_t s = 42; s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s; }
static void report(const char *title, const char *name, double *t, int n, const char *unit) {
    qsort(t, n, sizeof *t, cmpd); printf("%s | %s | %.2f %s\n", title, name, (t[n/2-1] + t[n/2]) / 2, unit);
}

/* textbook references */
static uint64_t ref_log(uint64_t x) { uint64_t k = 0; while (x >= 10) { x /= 10; k++; } return k; }
static uint64_t ref_root(uint64_t x) { uint64_t lo = 0, hi = 4294967295u; while (lo < hi) { uint64_t m = lo + (hi - lo + 1) / 2; if (m * m <= x) lo = m; else hi = m - 1; } return lo; }
static uint64_t ref_adler(uint64_t s, const uint8_t *d, size_t n) { uint64_t a = s % 65536, b = s / 65536; for (size_t i = 0; i < n; i++) { a = (a + d[i]) % 65521; b = (b + a) % 65521; } return a | b << 16; }
static uint64_t ref_lev(const Word *x, const Word *y) {
    uint64_t r[751]; for (uint64_t j = 0; j <= x->length; j++) r[j] = j;
    for (uint64_t i = 1; i <= y->length; i++) { uint64_t d = r[0]; r[0] = i;
        for (uint64_t j = 1; j <= x->length; j++) { uint64_t u = r[j], v = d + (x->data[j-1] != y->data[i-1]);
            if (u + 1 < v) v = u + 1; if (r[j-1] + 1 < v) v = r[j-1] + 1; r[j] = v; d = u; } }
    return r[x->length];
}

static Word words[88];
static uint8_t data[88][751];

static void check(const uint8_t *bytes) {
    for (int i = 0; i < 2000000; i++) {
        uint64_t x = rnd() >> (rnd() % 64); if (!x) continue;
        if (best_log(x) != ref_log(x)) DIE("log10 wrong at %llu", (unsigned long long)x);
        if (i < 200000 && best_sqrt(x) != ref_root(x)) DIE("isqrt wrong at %llu", (unsigned long long)x);
    }
    uint64_t p = 1; for (int i = 0; i < 20; i++, p *= 10) for (int e = -1; e <= 1; e++) if (p + e && best_log(p + e) != ref_log(p + e)) DIE("log10 wrong near a power of ten");
    if (best_log(UINT64_MAX) != 19 || best_sqrt(UINT64_MAX) != 4294967295u) DIE("wrong at the largest input");
    static const size_t sizes[] = {0, 1, 31, 32, 33, 63, 64, 5552, 65535, 65536, 65537, 200000};
    static uint8_t ff[65536]; memset(ff, 255, sizeof ff);
    for (int i = 0; i < 12; i++) if (best_adler(0xfff0fff0u, bytes, sizes[i]) != ref_adler(0xfff0fff0u, bytes, sizes[i]) || best_adler(1, bytes + 1, sizes[i]) != ref_adler(1, bytes + 1, sizes[i])) DIE("adler wrong at %zu", sizes[i]);
    if (best_adler(0xfff0fff0u, ff, 65536) != ref_adler(0xfff0fff0u, ff, 65536)) DIE("adler wrong on 0xff");
    static const int len[] = {1, 2, 63, 64, 65, 127, 128, 129, 192, 193, 511, 512, 513, 749, 750};
    size_t cases = 0;
    for (int round = 0; round < 6; round++) {
        int n = 27 + round;
        for (int i = 0; i < n; i++) { words[i].data = data[i]; words[i].length = round & 1 ? 1 + rnd() % 750 : len[i % 15];
            for (uint64_t j = 0; j < words[i].length; j++) data[i][j] = 'a' + rnd() % (round < 3 ? 2 : 26); }
        for (int ordered = 0; ordered < 2; ordered++) {
            uint64_t *o = best_lev((const uint64_t *)words, n, ordered); size_t k = 0;
            for (int i = 0; i < n; i++) for (int j = ordered ? 0 : i + 1; j < n; j++) if (i != j) {
                if (o[k] != ref_lev(&words[i], &words[j])) DIE("edit distance wrong at lengths %llu and %llu", (unsigned long long)words[i].length, (unsigned long long)words[j].length);
                k++; cases++; }
            free(o);
        }
    }
    printf("answers agree with the references, including %zu random word pairs\n", cases);
}

typedef uint64_t (*Fn)(uint64_t);
static void integers(const char *title, Fn fire, Fn mojo, const uint64_t *v, size_t len, int reps, uint64_t (*ref)(uint64_t)) {
    Fn fns[] = {fire, mojo}; const char *names[] = {"Fire", "Mojo"}; double t[2][20]; uint64_t want = 0;
    for (size_t i = 0; i < len; i++) want += ref(v[i]);
    for (int r = -3; r < 20; r++) for (int p = 0; p < 2; p++) {
        int id = (p + r + 4) % 2; Fn volatile box = fns[id]; Fn f = box; uint64_t sum = 0; double a = now();
        for (int k = 0; k < reps; k++) for (size_t i = 0; i < len; i++) {
            uint64_t x = v[i]; __asm__ volatile("" : "+r"(x)); uint64_t y = f(x); __asm__ volatile("" : "+r"(y)); sum += y; }
        if (sum != want * reps) DIE("%s %s: wrong sum", title, names[id]);
        if (r >= 0) t[id][r] = (now() - a) / ((double)reps * len);
    }
    for (int i = 0; i < 2; i++) report(title, names[i], t[i], 20, "ns/call");
}

typedef uint64_t (*Upd)(uint64_t, const uint8_t *, uint64_t);
static void adler(const uint8_t *d, size_t n) {
    Upd f[] = {fire_adler, best_adler}; const char *names[] = {"Fire", "Mojo"}; double t[2][12];
    uint64_t want = ref_adler(1, d, n);
    for (int r = -2; r < 12; r++) for (int p = 0; p < 2; p++) {
        int id = (p + r + 4) % 2; uint64_t s = 1; double a = now();
        for (size_t i = 0; i < n; i += 65536) s = f[id](s, d + i, 65536);
        double ms = (now() - a) / 1e6; if (s != want) DIE("adler %s wrong", names[id]); if (r >= 0) t[id][r] = ms;
    }
    for (int i = 0; i < 2; i++) report("Adler-32, 128 MiB", names[i], t[i], 12, "ms");
}

static void lev(const char *title, const char *path, uint64_t ordered) {
    FILE *f = fopen(path, "r"); if (!f) DIE("no %s", path); char buf[1024]; int n = 0;
    while (fscanf(f, "%1023s", buf) == 1) { if (n == 88) DIE("too many words"); words[n].data = (uint8_t *)strdup(buf); words[n].length = strlen(buf); n++; }
    fclose(f);
    size_t total = (size_t)n * (n - 1) / (ordered ? 1 : 2);
    const char *names[] = {"Fire scalar", "Fire SIMD 8", "Mojo"};
    double t[3][10]; uint64_t *want = fire_lev((const uint64_t *)words, n, ordered);
    for (int r = -1; r < 10; r++) for (int p = 0; p < 3; p++) {
        int id = (p + r + 3) % 3; double a = now(); uint64_t *o =
            id == 0 ? fire_lev((const uint64_t *)words, n, ordered) :
            id == 1 ? fire_grid_run(words, n, ordered, fire_vec) :
            best_lev((const uint64_t *)words, n, ordered);
        double ms = (now() - a) / 1e6; if (!o || memcmp(o, want, total * 8)) DIE("%s wrong", names[id]); free(o); if (r >= 0) t[id][r] = ms;
    }
    for (int i = 0; i < 3; i++) report(title, names[i], t[i], 10, "ms");
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    fire_grid_main();
    if (!fire_vec) DIE("no Fire vector sweep captured");
    size_t n = 128u << 20; uint8_t *d = malloc(n); for (size_t i = 0; i < n; i++) d[i] = rnd();
    check(d);
    static uint64_t pred[800], mix[65536]; int k = 0;
    for (int s = 0; s < 64; s += 8) for (uint64_t i = 1; i <= 100; i++) pred[k++] = i << s;
    for (int i = 0; i < 65536; i++) { int w = 1 + rnd() % 64; uint64_t x = rnd() >> (64 - w); mix[i] = x ? x : 1; }
    integers("log10, predictable inputs", flog, best_log, pred, 800, 2000, ref_log);
    integers("log10, random inputs", flog, best_log, mix, 65536, 24, ref_log);
    integers("isqrt, predictable inputs", fsqt, best_sqrt, pred, 800, 500, ref_root);
    integers("isqrt, random inputs", fsqt, best_sqrt, mix, 65536, 6, ref_root);
    adler(d, n);
    lev("Edit distance, 2556 pairs", ".fire-build/mojo/levenshtein-words.txt", 0);
    lev("Edit distance, 7656 pairs", ".fire-build/mojo/input.txt", 1);
    return 0;
}
