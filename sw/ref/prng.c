#include "prng.h"

#define FIR_PRNG_NTAPS 16

void fir_rng_seed(fir_rng_t *rng, uint32_t seed)
{
    rng->state = (seed == 0u) ? FIR_PRNG_SEED : seed;
}

uint32_t fir_rng_next_u32(fir_rng_t *rng)
{
    uint32_t x = rng->state;
    x ^= (uint32_t)(x << 13);
    x ^= (uint32_t)(x >> 17);
    x ^= (uint32_t)(x << 5);
    rng->state = x;
    return x;
}

int16_t fir_rng_next_i16(fir_rng_t *rng)
{
    return (int16_t)(uint16_t)(fir_rng_next_u32(rng) & 0xFFFFu);
}

void fir_rng_scale_coefs(const int16_t *raw, int16_t *h)
{
    uint32_t sum = 0u;
    int k;

    for (k = 0; k < FIR_PRNG_NTAPS; k++) {
        int32_t c = (int32_t)raw[k];
        sum += (uint32_t)((c < 0) ? -c : c);      /* |-32768| = 32768 in int32 */
    }

    if (sum <= FIR_PRNG_GAIN_BUDGET) {
        for (k = 0; k < FIR_PRNG_NTAPS; k++) {
            h[k] = raw[k];
        }
        return;
    }

    for (k = 0; k < FIR_PRNG_NTAPS; k++) {
        int32_t  c   = (int32_t)raw[k];
        uint32_t mag = (uint32_t)((c < 0) ? -c : c);
        /* mag <= 32768 and the budget is 32768, so the product is at most
         * 2^30 and stays inside uint32. Division truncates towards zero. */
        mag = (mag * FIR_PRNG_GAIN_BUDGET) / sum;
        h[k] = (int16_t)((c < 0) ? -(int32_t)mag : (int32_t)mag);
    }
}

void fir_rng_block(fir_rng_t *rng, int16_t *h, int16_t *x, int n)
{
    int16_t raw[FIR_PRNG_NTAPS];
    int k, i;

    for (k = 0; k < FIR_PRNG_NTAPS; k++) {
        raw[k] = fir_rng_next_i16(rng);
    }
    fir_rng_scale_coefs(raw, h);

    for (i = 0; i < n; i++) {
        x[i] = fir_rng_next_i16(rng);
    }
}
