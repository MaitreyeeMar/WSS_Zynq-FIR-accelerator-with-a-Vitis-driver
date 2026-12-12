/*============================================================================
 * prng.h -- xorshift32 and the frozen random-block recipe.
 *
 * The 1000 random blocks of the on-board test are not stored in the
 * repository: they are regenerated here and in scripts/golden_model.py from
 * the same seed, with the same draw order and the same integer coefficient
 * scaling, so both sides produce bit-identical blocks. vectors/prng/ pins the
 * first words and the first two blocks so that this can be proved before the
 * board run.
 *==========================================================================*/
#ifndef FIR_PRNG_H_
#define FIR_PRNG_H_

#include <stdint.h>

#define FIR_PRNG_SEED        0x13579BDFu
#define FIR_PRNG_GAIN_BUDGET 32768u      /* sum|h| cap, see docs/kernel_definition.md */

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint32_t state;
} fir_rng_t;

void     fir_rng_seed(fir_rng_t *rng, uint32_t seed);   /* seed must be non-zero */
uint32_t fir_rng_next_u32(fir_rng_t *rng);
int16_t  fir_rng_next_i16(fir_rng_t *rng);              /* low 16 bits, signed */

/* Scale raw coefficients so that sum|h| <= FIR_PRNG_GAIN_BUDGET. Integer
 * only, truncating towards zero; identical to scale_to_budget() in
 * scripts/golden_model.py. In-place safe (h may alias raw). */
void fir_rng_scale_coefs(const int16_t *raw, int16_t *h);

/* One random block in the frozen draw order: 16 coefficient draws, scaled,
 * then n sample draws. */
void fir_rng_block(fir_rng_t *rng, int16_t *h, int16_t *x, int n);

#ifdef __cplusplus
}
#endif

#endif /* FIR_PRNG_H_ */
