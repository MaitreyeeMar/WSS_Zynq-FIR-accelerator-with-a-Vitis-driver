/*============================================================================
 * test_driver_sim.c -- simulation driver tests (Member B, Week 2).
 *
 * Runs the UNMODIFIED sw/driver/fir_driver.c against the synchronous C model
 * of the IP in fir_sim_dev.c. The driver object is compiled from the same
 * source and the same headers as the Vitis application will use; the test
 * build only defines FIR_MMIO_HOOK, which redirects the driver's two
 * register accessors into the model. Every register sequence, poll loop,
 * sign extension and error path above those two accessors is the real
 * driver's.
 *
 * Build and run from the repository root:  make -C sw/sim test
 *==========================================================================*/

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "fir_driver.h"
#include "fir_sim_dev.h"
#include "vecio.h"

#define NTAPS      FIR_NTAPS
#define MAXBLOCKS  100
#define MAXV       (MAXBLOCKS * FIR_NMAX)

static int  failures;
static long checks;

static void ok(int cond, const char *what)
{
    checks++;
    if (!cond) {
        printf("  FAIL: %s\n", what);
        failures++;
    } else {
        printf("  ok   %s\n", what);
    }
}

static int16_t h_buf[MAXV];
static int16_t x_buf[MAXV];
static int16_t e_buf[MAXV];
static int16_t y_buf[FIR_NMAX];

static fir_sim_dev_t device;
static fir_sim_dev_t decoy;        /* zeroed: not a device, so reads give 0 */

struct vset { const char *name; int blocks; };

static const struct vset SETS[] = {
    { "zeros",         1 }, { "impulse",       1 }, { "impulse_ramp", 1 },
    { "delay15",       1 }, { "sat_pos_max",   1 }, { "sat_pos_safe", 1 },
    { "sat_neg_min",   1 }, { "alt_max_min",   1 }, { "alt_cancel",   1 },
    { "rounding_ties", 1 }, { "short_n1",      1 }, { "short_n17",    1 },
    { "random_sim",  100 },
};
#define NSETS ((int)(sizeof(SETS) / sizeof(SETS[0])))

static void run_set(uintptr_t base, const char *root, const char *name, int blocks)
{
    long nh = fir_read_set_file(root, name, "coefs",    h_buf, MAXV);
    long nx = fir_read_set_file(root, name, "input",    x_buf, MAXV);
    long ne = fir_read_set_file(root, name, "expected", e_buf, MAXV);
    long n;
    int b, bad = 0;

    if (nh < 0 || nx < 0 || ne < 0) {
        printf("  %-14s SKIP (vectors not found under %s)\n", name, root);
        failures++;
        return;
    }
    if (nh != (long)NTAPS * blocks || nx != ne || (nx % blocks) != 0) {
        printf("  %-14s FAIL (file sizes %ld / %ld / %ld)\n", name, nh, nx, ne);
        failures++;
        return;
    }
    n = nx / blocks;

    for (b = 0; b < blocks; b++) {
        const int16_t *h = &h_buf[(long)b * NTAPS];
        const int16_t *x = &x_buf[(long)b * n];
        const int16_t *e = &e_buf[(long)b * n];
        fir_status_t s;
        long i;

        s = fir_set_coefs(base, h);
        if (s != FIR_OK) {
            printf("  %-14s FAIL: fir_set_coefs: %s\n", name, fir_strerror(s));
            failures++;
            return;
        }
        s = fir_run(base, x, y_buf, (int)n, 0u);
        if (s != FIR_OK) {
            printf("  %-14s FAIL: fir_run block %d: %s\n", name, b, fir_strerror(s));
            failures++;
            return;
        }
        for (i = 0; i < n; i++) {
            checks++;
            if (y_buf[i] != e[i]) {
                if (bad < 3) {
                    printf("  %-14s MISMATCH block %d sample %ld: "
                           "golden %6d, driver %6d\n", name, b, i, e[i], y_buf[i]);
                }
                bad++;
            }
        }
        checks++;
        if (fir_cycles(base) != (uint32_t)n + 10u) {
            printf("  %-14s FAIL: CYCLE_CNT %u, expected %u\n",
                   name, (unsigned)fir_cycles(base), (unsigned)n + 10u);
            failures++;
            return;
        }
    }

    if (bad == 0) {
        printf("  %-14s pass  (%d block(s) x %ld samples through the driver)\n",
               name, blocks, n);
    } else {
        printf("  %-14s FAIL  (%d mismatching samples)\n", name, bad);
        failures++;
    }
}

int main(int argc, char **argv)
{
    const char *root = (argc > 1) ? argv[1] : "../..";
    uintptr_t base;
    int16_t h0[NTAPS];
    int16_t x0[8];
    int i;

    printf("simulation driver tests: unmodified fir_driver.c against the "
           "synchronous C model of the IP\n\n");

    base = fir_sim_dev_create(&device);

    /* ---- 1. init and identification ---------------------------------- */
    ok(fir_init(base) == FIR_OK, "fir_init returns FIR_OK on the model");
    ok(fir_status(base) == 0u, "STATUS is clear after a soft reset");
    ok(fir_rd32(base, FIR_ID_OFFSET) == 0x46495231u, "ID reads \"FIR1\"");
    ok(fir_rd32(base, FIR_N_SAMPLES_OFFSET) == 256u,
       "soft reset restores N_SAMPLES to 256");
    ok(fir_init((uintptr_t)&decoy) == FIR_ERR_ID,
       "fir_init returns FIR_ERR_ID when the window is not the IP");

    /* ---- 2. argument validation -------------------------------------- */
    for (i = 0; i < NTAPS; i++) { h0[i] = 0; }
    for (i = 0; i < 8; i++)     { x0[i] = 0; }
    ok(fir_set_coefs(base, NULL) == FIR_ERR_PARAM, "fir_set_coefs(NULL)");
    ok(fir_load(base, NULL, 4) == FIR_ERR_PARAM,   "fir_load(NULL)");
    ok(fir_load(base, x0, 0) == FIR_ERR_PARAM,     "fir_load rejects n = 0");
    ok(fir_load(base, x0, FIR_NMAX + 1) == FIR_ERR_PARAM,
       "fir_load rejects n = 257");
    ok(fir_read(base, NULL, 4) == FIR_ERR_PARAM,   "fir_read(NULL)");
    ok(fir_run(base, x0, y_buf, 0, 0u) == FIR_ERR_PARAM, "fir_run rejects n = 0");

    /* ---- 3. map behaviour the driver depends on ----------------------- */
    ok(fir_rd32(base, FIR_CTRL_OFFSET) == 0u, "CTRL is write only and reads 0");
    ok(fir_rd32(base, FIR_IN_BUF_OFFSET) == 0u, "IN_BUF is write only and reads 0");
    ok(fir_rd32(base, 0x05Cu) == 0u, "a reserved offset reads 0");
    {
        int16_t neg[NTAPS];
        for (i = 0; i < NTAPS; i++) { neg[i] = (int16_t)-1234; }
        (void)fir_set_coefs(base, neg);
        ok(fir_rd32(base, FIR_COEF_ADDR(0)) == 0xFFFFFB2Eu,
           "a negative coefficient reads back sign-extended to 32 bits");
    }

    printf("\n  vector sets, each one filtered by the driver:\n");

    /* ---- 4. every vector set, through the driver ---------------------- */
    for (i = 0; i < NSETS; i++) {
        run_set(base, root, SETS[i].name, SETS[i].blocks);
    }
    printf("\n");

    /* ---- 5. error paths ----------------------------------------------- */
    ok(fir_init(base) == FIR_OK, "re-init before the error tests");

    /* An illegal length written straight to the register, which the driver
     * itself would never do: the IP must refuse and raise STATUS.error. */
    fir_wr32(base, FIR_N_SAMPLES_OFFSET, 9999u);
    ok((fir_status(base) & FIR_STATUS_ERROR_MSK) != 0u,
       "an out-of-range N_SAMPLES raises STATUS.error");
    ok(fir_rd32(base, FIR_N_SAMPLES_OFFSET) == 256u,
       "and leaves the previous length in place");
    (void)fir_clear_error(base);
    ok((fir_status(base) & FIR_STATUS_ERROR_MSK) == 0u,
       "fir_clear_error clears STATUS.error");

    /* A start while busy. The model holds busy for a few status reads, so
     * the second start lands inside the window. */
    device.busy_polls_cfg = 1000u;
    (void)fir_set_coefs(base, h0);
    (void)fir_load(base, x0, 8);
    (void)fir_start(base);
    ok((fir_status(base) & FIR_STATUS_BUSY_MSK) != 0u, "the IP is busy after a start");
    ok(fir_start(base) == FIR_ERR_BUSY, "the driver refuses to start while busy");
    fir_wr32(base, FIR_CTRL_OFFSET, FIR_CTRL_START_MSK);   /* go around the driver */
    ok((fir_status(base) & FIR_STATUS_ERROR_MSK) != 0u,
       "a start while busy raises STATUS.error");
    fir_wr32(base, FIR_COEF_ADDR(3), 0x1234u);
    ok((fir_status(base) & FIR_STATUS_ERROR_MSK) != 0u,
       "a coefficient write while busy raises STATUS.error");
    ok(fir_set_coefs(base, h0) == FIR_ERR_BUSY,
       "the driver refuses to write coefficients while busy");
    ok(fir_load(base, x0, 8) == FIR_ERR_BUSY,
       "the driver refuses to load input while busy");

    /* ---- 6. the timeout path ------------------------------------------ */
    ok(fir_init(base) == FIR_OK, "re-init before the timeout test");
    device.busy_polls_cfg = 1000u;
    (void)fir_set_coefs(base, h0);
    ok(fir_run(base, x0, y_buf, 8, 1u) == FIR_ERR_TIMEOUT,
       "fir_run reports FIR_ERR_TIMEOUT when done never arrives in budget");
    device.busy_polls_cfg = 3u;
    ok(fir_init(base) == FIR_OK, "the IP recovers after a timeout");

    /* ---- 7. the model really did the work ------------------------------ */
    ok(device.runs >= 113u, "the model computed at least one block per set");
    printf("\n  model serviced %u register reads and %u writes across %u runs\n",
           (unsigned)device.reads, (unsigned)device.writes, (unsigned)device.runs);

    fir_sim_dev_destroy(&device);

    printf("\n%s: %ld checks, %d failure(s)\n",
           failures ? "FAIL" : "PASS", checks, failures);
    return failures ? 1 : 0;
}
