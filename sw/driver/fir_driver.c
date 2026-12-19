/*============================================================================
 * fir_driver.c -- driver for the T-1 FIR accelerator.
 *
 * The same source runs in the host-side simulation driver tests
 * (sw/sim/, against a C model of the IP) and in the Vitis bare-metal
 * application on the board. It depends on nothing but <stdint.h> and the
 * frozen headers: no BSP call, no xil_io.h, no global state, and the only
 * hardware access goes through the two inline accessors in fir_driver.h.
 *
 * Register behaviour implemented here is exactly docs/register_map.md.
 *==========================================================================*/

#include "fir_driver.h"

#ifndef NULL
#define NULL ((void *)0)
#endif

/* Poll budget for fir_run when the caller passes 0. A 256-sample block takes
 * about 266 cycles at 100 MHz (2.7 us); each poll is an AXI read of several
 * hundred nanoseconds, so a few hundred polls is already generous and a
 * million means something is wrong rather than slow. */
#define FIR_DEFAULT_MAX_POLLS 1000000u

static int fir_busy(uintptr_t base)
{
    return (fir_rd32(base, FIR_STATUS_OFFSET) & FIR_STATUS_BUSY_MSK) != 0u;
}

uint32_t fir_status(uintptr_t base)
{
    return fir_rd32(base, FIR_STATUS_OFFSET);
}

uint32_t fir_cycles(uintptr_t base)
{
    return fir_rd32(base, FIR_CYCLE_CNT_OFFSET);
}

fir_status_t fir_clear_error(uintptr_t base)
{
    fir_wr32(base, FIR_CTRL_OFFSET, FIR_CTRL_CLR_ERR_MSK);
    return FIR_OK;
}

fir_status_t fir_soft_reset(uintptr_t base)
{
    fir_wr32(base, FIR_CTRL_OFFSET, FIR_CTRL_SOFT_RESET_MSK);
    return FIR_OK;
}

fir_status_t fir_init(uintptr_t base)
{
    uint32_t id;

    (void)fir_soft_reset(base);

    id = fir_rd32(base, FIR_ID_OFFSET);
    if (id != FIR_ID_RESET) {
        return FIR_ERR_ID;
    }
    /* A soft reset must leave the IP idle and the error bit clear. */
    if (fir_rd32(base, FIR_STATUS_OFFSET) != FIR_STATUS_RESET) {
        return FIR_ERR_DEVICE;
    }
    return FIR_OK;
}

fir_status_t fir_set_coefs(uintptr_t base, const int16_t *coefs)
{
    int k;

    if (coefs == NULL) {
        return FIR_ERR_PARAM;
    }
    if (fir_busy(base)) {
        return FIR_ERR_BUSY;
    }
    for (k = 0; k < FIR_NTAPS; k++) {
        /* Only the low 16 bits are used; the cast through uint16_t makes the
         * two's complement pattern explicit rather than leaving it to the
         * sign extension of int16_t -> uint32_t. */
        fir_wr32(base, FIR_COEF_ADDR(k), (uint32_t)(uint16_t)coefs[k]);
    }
    return FIR_OK;
}

fir_status_t fir_load(uintptr_t base, const int16_t *samples, int n)
{
    int i;

    if ((samples == NULL) || (n < 1) || (n > FIR_NMAX)) {
        return FIR_ERR_PARAM;
    }
    if (fir_busy(base)) {
        return FIR_ERR_BUSY;
    }
    fir_wr32(base, FIR_N_SAMPLES_OFFSET, (uint32_t)n);
    for (i = 0; i < n; i++) {
        fir_wr32(base, FIR_IN_BUF_ADDR(i), (uint32_t)(uint16_t)samples[i]);
    }
    return FIR_OK;
}

fir_status_t fir_start(uintptr_t base)
{
    if (fir_busy(base)) {
        return FIR_ERR_BUSY;
    }
    fir_wr32(base, FIR_CTRL_OFFSET, FIR_CTRL_START_MSK);
    return FIR_OK;
}

int fir_is_done(uintptr_t base)
{
    return (fir_rd32(base, FIR_STATUS_OFFSET) & FIR_STATUS_DONE_MSK) != 0u;
}

fir_status_t fir_read(uintptr_t base, int16_t *out, int n)
{
    int i;

    if ((out == NULL) || (n < 1) || (n > FIR_NMAX)) {
        return FIR_ERR_PARAM;
    }
    for (i = 0; i < n; i++) {
        uint32_t w = fir_rd32(base, FIR_OUT_BUF_ADDR(i));
        /* The IP sign-extends to 32 bits; taking the low half back into
         * int16_t gives the same value and does not depend on it. */
        out[i] = (int16_t)(uint16_t)(w & 0xFFFFu);
    }
    return FIR_OK;
}

fir_status_t fir_run(uintptr_t base, const int16_t *in, int16_t *out, int n,
                     uint32_t max_polls)
{
    fir_status_t s;
    uint32_t polls;
    uint32_t budget = (max_polls == 0u) ? FIR_DEFAULT_MAX_POLLS : max_polls;

    s = fir_load(base, in, n);
    if (s != FIR_OK) {
        return s;
    }
    s = fir_start(base);
    if (s != FIR_OK) {
        return s;
    }

    for (polls = 0u; polls < budget; polls++) {
        uint32_t st = fir_rd32(base, FIR_STATUS_OFFSET);
        if ((st & FIR_STATUS_ERROR_MSK) != 0u) {
            return FIR_ERR_DEVICE;
        }
        if ((st & FIR_STATUS_DONE_MSK) != 0u) {
            return fir_read(base, out, n);
        }
    }
    return FIR_ERR_TIMEOUT;
}

const char *fir_strerror(fir_status_t s)
{
    switch (s) {
    case FIR_OK:          return "ok";
    case FIR_ERR_ID:      return "ID register mismatch: wrong IP or wrong base address";
    case FIR_ERR_PARAM:   return "bad argument";
    case FIR_ERR_BUSY:    return "IP is busy";
    case FIR_ERR_TIMEOUT: return "timed out waiting for done";
    case FIR_ERR_DEVICE:  return "IP reported an error (STATUS.error)";
    default:              return "unknown status";
    }
}
