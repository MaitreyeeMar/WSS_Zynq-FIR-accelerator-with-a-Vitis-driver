#include "fir_sim_dev.h"

#include <string.h>

#include "fir_regs.h"
#include "fir_ref.h"

#define W(off) ((off) / 4u)

#define FIR_SIM_MAGIC 0x53494D31  /* "SIM1" */

/* How many STATUS reads the model stays busy for after a start. Three is
 * enough to exercise the driver's poll loop without slowing the test down;
 * the timeout test raises it. */
#define FIR_SIM_DEFAULT_BUSY_POLLS 3u

static fir_sim_dev_t *dev_of(uintptr_t base)
{
    fir_sim_dev_t *d = (fir_sim_dev_t *)base;
    if ((d == 0) || (d->valid != FIR_SIM_MAGIC)) {
        return 0;
    }
    return d;
}

static void sim_reset(fir_sim_dev_t *dev)
{
    unsigned k;

    /* Buffer contents are deliberately NOT cleared: the register map says
     * they are undefined after reset, and software must write all n input
     * words before every run. Leaving stale data here is what makes a driver
     * that forgets to do so fail the test. */
    dev->regs[W(FIR_CTRL_OFFSET)]       = FIR_CTRL_RESET;
    dev->regs[W(FIR_STATUS_OFFSET)]     = FIR_STATUS_RESET;
    dev->regs[W(FIR_N_SAMPLES_OFFSET)]  = FIR_N_SAMPLES_RESET;
    dev->regs[W(FIR_ID_OFFSET)]         = FIR_ID_RESET;
    dev->regs[W(FIR_CYCLE_CNT_OFFSET)]  = FIR_CYCLE_CNT_RESET;
    dev->regs[W(FIR_IRQ_EN_OFFSET)]     = FIR_IRQ_EN_RESET;
    dev->regs[W(FIR_IRQ_STATUS_OFFSET)] = FIR_IRQ_STATUS_RESET;
    for (k = 0; k < FIR_COEF_WORDS; k++) {
        dev->regs[W(FIR_COEF_ADDR(k))] = 0u;
    }
    dev->busy_polls = 0u;
}

static int in_window(uint32_t off, uint32_t base_off, uint32_t words)
{
    return (off >= base_off) && (off < (base_off + 4u * words));
}

static void set_error(fir_sim_dev_t *dev)
{
    dev->regs[W(FIR_STATUS_OFFSET)] |= FIR_STATUS_ERROR_MSK;
}

static int is_busy(const fir_sim_dev_t *dev)
{
    return (dev->regs[W(FIR_STATUS_OFFSET)] & FIR_STATUS_BUSY_MSK) != 0u;
}

/* Compute the block now and park the results; BUSY is then held for a few
 * status reads so that the driver's poll loop is exercised. */
static void sim_start(fir_sim_dev_t *dev)
{
    int16_t h[FIR_NTAPS];
    static int16_t x[FIR_NMAX];
    static int16_t y[FIR_NMAX];
    uint32_t n = dev->regs[W(FIR_N_SAMPLES_OFFSET)];
    unsigned k;
    int i;

    if (is_busy(dev)) {
        set_error(dev);                 /* start while busy */
        return;
    }
    if ((n < 1u) || (n > (uint32_t)FIR_NMAX)) {
        set_error(dev);
        return;
    }

    for (k = 0; k < FIR_NTAPS; k++) {
        h[k] = (int16_t)(uint16_t)(dev->regs[W(FIR_COEF_ADDR(k))] & 0xFFFFu);
    }
    for (i = 0; i < (int)n; i++) {
        x[i] = (int16_t)(uint16_t)(dev->regs[W(FIR_IN_BUF_ADDR(i))] & 0xFFFFu);
    }

    fir_ref_block(x, h, (int)n, y);

    for (i = 0; i < (int)n; i++) {
        dev->regs[W(FIR_OUT_BUF_ADDR(i))] = (uint32_t)(int32_t)y[i];
    }

    /* docs/fir_engine_sketch.md section 4: one cycle per sample plus the
     * pipeline latency and the handshakes. */
    dev->regs[W(FIR_CYCLE_CNT_OFFSET)] = n + 10u;

    /* The start clears DONE and raises BUSY in the same access, which is
     * what the hardware does in a single clock. */
    dev->regs[W(FIR_STATUS_OFFSET)] =
        (dev->regs[W(FIR_STATUS_OFFSET)] & FIR_STATUS_ERROR_MSK)
        | FIR_STATUS_BUSY_MSK;
    dev->busy_polls = dev->busy_polls_cfg;
    dev->runs++;
}

uint32_t fir_rd32(uintptr_t base, uint32_t offset)
{
    fir_sim_dev_t *dev = dev_of(base);
    uint32_t off = offset & 0xFFFu;
    uint32_t v;

    if (dev == 0) {
        /* Not our window: behave like unmapped memory reading zero, so that
         * fir_init's ID check is what rejects it. */
        return 0u;
    }
    dev->reads++;

    if (off == FIR_STATUS_OFFSET) {
        /* Finish the run after the configured number of status reads. */
        if (is_busy(dev)) {
            if (dev->busy_polls > 0u) {
                dev->busy_polls--;
            }
            if (dev->busy_polls == 0u) {
                dev->regs[W(FIR_STATUS_OFFSET)] =
                    (dev->regs[W(FIR_STATUS_OFFSET)] & FIR_STATUS_ERROR_MSK)
                    | FIR_STATUS_DONE_MSK;
            }
        }
        return dev->regs[W(FIR_STATUS_OFFSET)];
    }

    if (off == FIR_CTRL_OFFSET) {
        return 0u;                                  /* write only, reads 0 */
    }
    if (in_window(off, FIR_IN_BUF_OFFSET, FIR_IN_BUF_WORDS)) {
        return 0u;                                  /* write only, reads 0 */
    }
    if (in_window(off, FIR_OUT_BUF_OFFSET, FIR_OUT_BUF_WORDS)) {
        return dev->regs[W(off)];                   /* already sign-extended */
    }
    if (in_window(off, FIR_COEF_OFFSET, FIR_COEF_WORDS)) {
        int16_t c = (int16_t)(uint16_t)(dev->regs[W(off)] & 0xFFFFu);
        return (uint32_t)(int32_t)c;                /* sign-extended on read */
    }
    if ((off == FIR_N_SAMPLES_OFFSET) || (off == FIR_ID_OFFSET) ||
        (off == FIR_CYCLE_CNT_OFFSET) || (off == FIR_IRQ_EN_OFFSET) ||
        (off == FIR_IRQ_STATUS_OFFSET)) {
        return dev->regs[W(off)];
    }

    v = 0u;                                         /* reserved: reads 0 */
    return v;
}

void fir_wr32(uintptr_t base, uint32_t offset, uint32_t value)
{
    fir_sim_dev_t *dev = dev_of(base);
    uint32_t off = offset & 0xFFFu;

    if (dev == 0) {
        return;
    }
    dev->writes++;

    if (off == FIR_CTRL_OFFSET) {
        /* Order: soft reset, clear error, start (register map 2.1). */
        if ((value & FIR_CTRL_SOFT_RESET_MSK) != 0u) {
            sim_reset(dev);
        }
        if ((value & FIR_CTRL_CLR_ERR_MSK) != 0u) {
            dev->regs[W(FIR_STATUS_OFFSET)] &= ~FIR_STATUS_ERROR_MSK;
        }
        if ((value & FIR_CTRL_START_MSK) != 0u) {
            sim_start(dev);
        }
        return;                                     /* CTRL self-clears */
    }

    if (off == FIR_N_SAMPLES_OFFSET) {
        if (is_busy(dev)) {
            set_error(dev);
        } else if ((value < 1u) || (value > (uint32_t)FIR_NMAX)) {
            set_error(dev);
        } else {
            dev->regs[W(off)] = value;
        }
        return;
    }

    if (in_window(off, FIR_COEF_OFFSET, FIR_COEF_WORDS) ||
        in_window(off, FIR_IN_BUF_OFFSET, FIR_IN_BUF_WORDS)) {
        if (is_busy(dev)) {
            set_error(dev);                         /* ignored while busy */
        } else {
            dev->regs[W(off)] = value & 0xFFFFu;
        }
        return;
    }

    /* ID, STATUS, CYCLE_CNT, OUT_BUF and reserved offsets ignore writes. */
}

uintptr_t fir_sim_dev_create(fir_sim_dev_t *dev)
{
    memset(dev, 0, sizeof(*dev));
    dev->valid = FIR_SIM_MAGIC;
    dev->busy_polls_cfg = FIR_SIM_DEFAULT_BUSY_POLLS;
    sim_reset(dev);
    return (uintptr_t)dev;
}

void fir_sim_dev_destroy(fir_sim_dev_t *dev)
{
    dev->valid = 0;
}
