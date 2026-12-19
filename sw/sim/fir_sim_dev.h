/*============================================================================
 * fir_sim_dev.h -- synchronous C model of the FIR accelerator.
 *
 * Used by the simulation driver tests. The driver under test is the
 * unmodified sw/driver/fir_driver.c, compiled from exactly the source and
 * headers the Vitis application uses; the only difference is that the test
 * build defines FIR_MMIO_HOOK, so the driver's two register accessors land
 * in this model instead of in real memory-mapped I/O. Everything above those
 * two accessors -- the register sequence, the polling, the sign extension,
 * the error handling -- is the real driver.
 *
 * The model implements docs/register_map.md synchronously, so there is no
 * thread and no race: a write takes effect before the driver's next access,
 * exactly as the hardware's does.
 *
 * It models: the ID register, soft reset, start / busy / done, CTRL bits
 * self-clearing, STATUS.error for a start while busy, for a configuration
 * write while busy and for an out-of-range N_SAMPLES, N_SAMPLES range
 * checking, write-only IN_BUF, read-only sign-extended OUT_BUF, reserved
 * offsets reading zero, and CYCLE_CNT.
 *
 * It does not model the AXI4-Lite protocol at all -- there is no bus here.
 * Handshakes, wait states and the one-cycle block RAM read latency can only
 * be verified in Verilog, against the real slave; that is Member A's
 * testbenches, and it is not done in this repository.
 *==========================================================================*/
#ifndef FIR_SIM_DEV_H_
#define FIR_SIM_DEV_H_

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FIR_SIM_WORDS (4096u / 4u)

typedef struct {
    uint32_t regs[FIR_SIM_WORDS];   /* the 4 KB window, as the model sees it */
    uint32_t busy_polls;            /* status reads left before done         */
    uint32_t busy_polls_cfg;        /* how many to load on each start        */
    uint32_t runs;                  /* blocks computed                       */
    uint32_t reads;                 /* register reads serviced               */
    uint32_t writes;                /* register writes serviced              */
    int      valid;                 /* magic, so a stray base is detected    */
} fir_sim_dev_t;

/* Reset the model and return the base address to hand to the driver. */
uintptr_t fir_sim_dev_create(fir_sim_dev_t *dev);

/* Symmetry with the threaded version; nothing to free. */
void fir_sim_dev_destroy(fir_sim_dev_t *dev);

#ifdef __cplusplus
}
#endif

#endif /* FIR_SIM_DEV_H_ */
