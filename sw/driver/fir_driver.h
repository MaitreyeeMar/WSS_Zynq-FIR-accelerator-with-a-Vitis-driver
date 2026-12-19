/*============================================================================
 * fir_driver.h -- driver API, frozen with the register map in Week 1.
 *
 * T-1 Zynq FIR accelerator. The same source builds for the simulation-side
 * tests and for the Vitis bare-metal application: nothing here depends on a
 * BSP. Only the register accessors touch hardware, and they are the only
 * place `volatile` appears.
 *
 * STATUS: frozen v1.1. v1.0 was the Week 1 freeze; v1.1 adds the optional
 * FIR_MMIO_HOOK compile-time indirection used only by the host-side driver
 * tests. No register offset, bit field or function signature changed.
 *==========================================================================*/
#ifndef FIR_DRIVER_H_
#define FIR_DRIVER_H_

#include <stdint.h>

#include "fir_regs.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    FIR_OK          =  0,
    FIR_ERR_ID      = -1,   /* ID register did not read 0x46495231        */
    FIR_ERR_PARAM   = -2,   /* n outside 1..256, or a null pointer        */
    FIR_ERR_BUSY    = -3,   /* the IP was busy when it should not be      */
    FIR_ERR_TIMEOUT = -4,   /* done never arrived                          */
    FIR_ERR_DEVICE  = -5    /* STATUS.error was set by the IP             */
} fir_status_t;

/* ---- raw register access ---------------------------------------------- */
/* `base` is the address the Vivado address editor assigned to the IP. The
 * driver never stores it in a global, so two instances can coexist.
 *
 * These two functions are the ONLY place the driver touches hardware. The
 * board build gets the inline memory-mapped versions. A host test build may
 * define FIR_MMIO_HOOK and supply its own pair, which lets a model of the IP
 * implement the register semantics synchronously -- see sw/sim/. Nothing
 * else in the driver changes between the two builds: fir_driver.c is
 * compiled from the identical source either way. */

#ifdef FIR_MMIO_HOOK

uint32_t fir_rd32(uintptr_t base, uint32_t offset);
void     fir_wr32(uintptr_t base, uint32_t offset, uint32_t value);

#else

static inline uint32_t fir_rd32(uintptr_t base, uint32_t offset)
{
    return *(volatile uint32_t *)(base + offset);
}

static inline void fir_wr32(uintptr_t base, uint32_t offset, uint32_t value)
{
    *(volatile uint32_t *)(base + offset) = value;
}

#endif /* FIR_MMIO_HOOK */

/* ---- the API named in the project brief -------------------------------- */

/* Record the base address, soft-reset the IP, and check the ID register.
 * Returns FIR_ERR_ID if the IP is not there or is the wrong version. */
fir_status_t fir_init(uintptr_t base);

/* Write the 16 coefficients, h[k] multiplying x[n-k]. */
fir_status_t fir_set_coefs(uintptr_t base, const int16_t *coefs);

/* Write N_SAMPLES and then the input block into IN_BUF[0..n-1]. */
fir_status_t fir_load(uintptr_t base, const int16_t *samples, int n);

/* Start the computation (CTRL.START). Does not wait. */
fir_status_t fir_start(uintptr_t base);

/* Non-zero once STATUS.done is set. */
int fir_is_done(uintptr_t base);

/* Read OUT_BUF[0..n-1], sign-extending each word to int16_t. */
fir_status_t fir_read(uintptr_t base, int16_t *out, int n);

/* load, start, poll, read. `max_polls` bounds the wait; 0 means use the
 * built-in default. Coefficients are not rewritten: call fir_set_coefs
 * first, and only again when they change. */
fir_status_t fir_run(uintptr_t base, const int16_t *in, int16_t *out, int n,
                     uint32_t max_polls);

/* ---- status helpers ---------------------------------------------------- */

uint32_t     fir_status(uintptr_t base);    /* raw STATUS                   */
uint32_t     fir_cycles(uintptr_t base);    /* CYCLE_CNT of the last run    */
fir_status_t fir_clear_error(uintptr_t base);
fir_status_t fir_soft_reset(uintptr_t base);
const char  *fir_strerror(fir_status_t s);

#ifdef __cplusplus
}
#endif

#endif /* FIR_DRIVER_H_ */
