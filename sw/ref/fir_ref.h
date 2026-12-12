/*============================================================================
 * fir_ref.h -- software reference for the fixed FIR kernel.
 *
 * T-1 Zynq FIR accelerator. The normative definition lives in
 * docs/kernel_definition.md; scripts/golden_model.py is the Python twin of
 * this file and sw/ref/test_fir_ref.c proves the two agree on every vector
 * in vectors/.
 *
 * The same source compiles for the host (gcc/clang) and for the Zynq
 * bare-metal application in Vitis: it uses nothing outside <stdint.h>.
 *==========================================================================*/
#ifndef FIR_REF_H_
#define FIR_REF_H_

#include <stdint.h>

#define FIR_REF_NTAPS   16
#define FIR_REF_NMAX    256
#define FIR_REF_SHIFT   15
#define FIR_REF_ROUND   0x4000          /* round half up, towards +infinity */
#define FIR_REF_GAIN_BUDGET 32768L      /* sum|h| that keeps the accumulator
                                         * inside int32 for any 16-bit input */

#ifdef __cplusplus
extern "C" {
#endif

/* Clamp to the signed 16-bit range. */
int16_t fir_ref_sat16(int64_t v);

/* Normative reference. Bit-exact with scripts/golden_model.py for every
 * input, including the blocks whose exact sum does not fit in int32.
 * Mirrors the hardware: an explicit 16-entry tap line, cleared per block.
 *   x : at least n samples      h : exactly 16 coefficients
 *   n : 1..256                  y : at least n outputs, written by the call
 */
void fir_ref_block(const int16_t *x, const int16_t *h, int n, int16_t *y);

/* The version that the Week 4 timing harness measures: identical results
 * whenever fir_ref_coefs_in_budget(h) is true, but with a 32-bit accumulator
 * and no tap-line copy, so the software side of the speed-up comparison is
 * not handicapped by arithmetic the hardware does not do either.
 */
void fir_ref_block_fast(const int16_t *x, const int16_t *h, int n, int16_t *y);

/* 1 when sum|h[k]| <= FIR_REF_GAIN_BUDGET, i.e. when fir_ref_block_fast is
 * guaranteed to agree with fir_ref_block. */
int fir_ref_coefs_in_budget(const int16_t *h);

/* 1 when this compiler shifts negative signed values arithmetically, which
 * both functions above assume. Call it once at start-up. */
int fir_ref_shift_is_arithmetic(void);

#ifdef __cplusplus
}
#endif

#endif /* FIR_REF_H_ */
