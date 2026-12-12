/*============================================================================
 * test_fir_ref.c -- host self-test for the C golden model.
 *
 * Reads vectors/ and checks that:
 *   1. the compiler shifts negative values arithmetically;
 *   2. fir_ref_block() reproduces expected.hex for every vector set,
 *      sample for sample;
 *   3. fir_ref_block_fast() agrees with fir_ref_block() wherever the
 *      coefficients are inside the gain budget;
 *   4. the C xorshift32 produces the stream pinned in vectors/prng/, so the
 *      1000 on-board blocks will match the Python model.
 *
 * Build and run from the repository root:
 *     make -C sw/ref test
 *
 * This is the host twin of the on-board check; the Vitis application reuses
 * the same fir_ref.c and prng.c unchanged.
 *==========================================================================*/

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "fir_ref.h"
#include "prng.h"

#define MAXV   (100 * 256)       /* largest file is random_sim: 100 x 256 */
#define NTAPS  FIR_REF_NTAPS

static int failures = 0;
static int checks = 0;

/* Read a .hex file of 4-digit 16-bit two's complement values, one per line.
 * Returns the count read, or -1 if the file cannot be opened. */
static long read_hex16(const char *path, int16_t *dst, long max)
{
    FILE *f = fopen(path, "r");
    char line[64];
    long count = 0;

    if (f == NULL) {
        return -1;
    }
    while (fgets(line, (int)sizeof(line), f) != NULL) {
        unsigned long v;
        char *end;
        if (line[0] == '\n' || line[0] == '\r' || line[0] == '\0') {
            continue;
        }
        v = strtoul(line, &end, 16);
        if (end == line) {
            fprintf(stderr, "%s: cannot parse line %ld: %s", path, count + 1, line);
            fclose(f);
            return -2;
        }
        if (count >= max) {
            fprintf(stderr, "%s: more than %ld values\n", path, max);
            fclose(f);
            return -2;
        }
        dst[count++] = (int16_t)(uint16_t)(v & 0xFFFFu);
    }
    fclose(f);
    return count;
}

static int16_t h_buf[MAXV];
static int16_t x_buf[MAXV];
static int16_t e_buf[MAXV];
static int16_t y_buf[MAXV];

/* Check one vector-set directory. blocks = how many blocks it holds. */
static void check_set(const char *root, const char *name, int blocks)
{
    char path[512];
    long nh, nx, ne;
    long n;             /* samples per block */
    int b;
    int bad = 0;

    snprintf(path, sizeof(path), "%s/vectors/%s/coefs.hex", root, name);
    nh = read_hex16(path, h_buf, MAXV);
    if (nh < 0) {
        printf("  %-14s SKIP (cannot read %s)\n", name, path);
        return;
    }
    snprintf(path, sizeof(path), "%s/vectors/%s/input.hex", root, name);
    nx = read_hex16(path, x_buf, MAXV);
    snprintf(path, sizeof(path), "%s/vectors/%s/expected.hex", root, name);
    ne = read_hex16(path, e_buf, MAXV);

    if (nx < 0 || ne < 0 || nx != ne || nh != (long)NTAPS * blocks || nx % blocks != 0) {
        printf("  %-14s FAIL (file sizes: coefs %ld, input %ld, expected %ld)\n",
               name, nh, nx, ne);
        failures++;
        return;
    }
    n = nx / blocks;

    for (b = 0; b < blocks; b++) {
        const int16_t *h = &h_buf[(long)b * NTAPS];
        const int16_t *x = &x_buf[(long)b * n];
        const int16_t *e = &e_buf[(long)b * n];
        int16_t *y = y_buf;
        long i;

        fir_ref_block(x, h, (int)n, y);
        for (i = 0; i < n; i++) {
            checks++;
            if (y[i] != e[i]) {
                if (bad < 4) {
                    printf("  %-14s MISMATCH block %d sample %ld: "
                           "golden %6d, C %6d\n", name, b, i, e[i], y[i]);
                }
                bad++;
            }
        }

        if (fir_ref_coefs_in_budget(h)) {
            static int16_t yf[MAXV];
            fir_ref_block_fast(x, h, (int)n, yf);
            for (i = 0; i < n; i++) {
                checks++;
                if (yf[i] != e[i]) {
                    if (bad < 4) {
                        printf("  %-14s FAST MISMATCH block %d sample %ld: "
                               "golden %6d, fast %6d\n", name, b, i, e[i], yf[i]);
                    }
                    bad++;
                }
            }
        }
    }

    if (bad == 0) {
        printf("  %-14s pass  (%d block(s) x %ld samples)\n", name, blocks, n);
    } else {
        printf("  %-14s FAIL  (%d mismatching samples)\n", name, bad);
        failures++;
    }
}

static void check_prng(const char *root)
{
    char path[512];
    FILE *f;
    fir_rng_t rng;
    unsigned long want;
    int i, b;
    int bad = 0;

    snprintf(path, sizeof(path), "%s/vectors/prng/stream_u32.txt", root);
    f = fopen(path, "r");
    if (f == NULL) {
        printf("  %-14s SKIP (cannot read %s)\n", "prng stream", path);
        return;
    }
    fir_rng_seed(&rng, FIR_PRNG_SEED);
    i = 0;
    while (fscanf(f, "%lx", &want) == 1) {
        uint32_t got = fir_rng_next_u32(&rng);
        checks++;
        if ((unsigned long)got != want) {
            if (bad < 4) {
                printf("  prng stream MISMATCH at %d: golden %08lx, C %08lx\n",
                       i, want, (unsigned long)got);
            }
            bad++;
        }
        i++;
    }
    fclose(f);
    printf("  %-14s %s  (%d words)\n", "prng stream", bad ? "FAIL" : "pass", i);
    if (bad) {
        failures++;
    }

    /* The first two blocks, generated rather than read. */
    fir_rng_seed(&rng, FIR_PRNG_SEED);
    for (b = 0; b < 2; b++) {
        int16_t h[NTAPS], x[256], y[256], eh[NTAPS], ex[256], ey[256];
        long nh, nx, ny;
        int k, bb = 0;

        fir_rng_block(&rng, h, x, 256);
        fir_ref_block(x, h, 256, y);

        snprintf(path, sizeof(path), "%s/vectors/prng/block%d_coefs.hex", root, b);
        nh = read_hex16(path, eh, NTAPS);
        snprintf(path, sizeof(path), "%s/vectors/prng/block%d_input.hex", root, b);
        nx = read_hex16(path, ex, 256);
        snprintf(path, sizeof(path), "%s/vectors/prng/block%d_expected.hex", root, b);
        ny = read_hex16(path, ey, 256);
        if (nh != NTAPS || nx != 256 || ny != 256) {
            printf("  prng block%d SKIP (files missing)\n", b);
            continue;
        }
        for (k = 0; k < NTAPS; k++) {
            checks++;
            if (h[k] != eh[k]) { bb++; }
        }
        for (k = 0; k < 256; k++) {
            checks++;
            if (x[k] != ex[k]) { bb++; }
            checks++;
            if (y[k] != ey[k]) { bb++; }
        }
        printf("  prng block%-4d %s\n", b, bb ? "FAIL" : "pass");
        if (bb) {
            failures++;
        }
    }
}

int main(int argc, char **argv)
{
    const char *root = (argc > 1) ? argv[1] : "../..";

    printf("C golden model self-test (repository root: %s)\n", root);

    checks++;
    if (!fir_ref_shift_is_arithmetic()) {
        printf("  FAIL: this compiler does not shift negative values "
               "arithmetically; fir_ref.c needs a portable shift\n");
        failures++;
    } else {
        printf("  %-14s pass\n", "arith shift");
    }

    check_set(root, "zeros", 1);
    check_set(root, "impulse", 1);
    check_set(root, "impulse_ramp", 1);
    check_set(root, "delay15", 1);
    check_set(root, "sat_pos_max", 1);
    check_set(root, "sat_pos_safe", 1);
    check_set(root, "sat_neg_min", 1);
    check_set(root, "alt_max_min", 1);
    check_set(root, "alt_cancel", 1);
    check_set(root, "rounding_ties", 1);
    check_set(root, "short_n1", 1);
    check_set(root, "short_n17", 1);
    check_set(root, "random_sim", 100);
    check_prng(root);

    printf("%s: %d checks, %d failing group(s)\n",
           failures ? "FAIL" : "PASS", checks, failures);
    return failures ? 1 : 0;
}
