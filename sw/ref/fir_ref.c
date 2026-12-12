#include "fir_ref.h"

int16_t fir_ref_sat16(int64_t v)
{
    if (v > 32767)  return (int16_t)32767;
    if (v < -32768) return (int16_t)(-32768);
    return (int16_t)v;
}

int fir_ref_shift_is_arithmetic(void)
{
    const int64_t neg64 = -1;
    const int32_t neg32 = -1;
    return ((neg64 >> 1) == -1) && ((neg32 >> 1) == -1);
}

int fir_ref_coefs_in_budget(const int16_t *h)
{
    int32_t sum = 0;
    int k;
    for (k = 0; k < FIR_REF_NTAPS; k++) {
        int32_t c = (int32_t)h[k];
        sum += (c < 0) ? -c : c;
    }
    return (sum <= FIR_REF_GAIN_BUDGET) ? 1 : 0;
}

void fir_ref_block(const int16_t *x, const int16_t *h, int n, int16_t *y)
{
    int16_t state[FIR_REF_NTAPS];      /* state[k] = x[n-k] */
    int i, k;

    for (k = 0; k < FIR_REF_NTAPS; k++) {
        state[k] = 0;                  /* the filter state is cleared per block,
                                        * which is also x[m] = 0 for m < 0 */
    }

    for (i = 0; i < n; i++) {
        int64_t acc = 0;

        for (k = FIR_REF_NTAPS - 1; k > 0; k--) {
            state[k] = state[k - 1];
        }
        state[0] = x[i];

        for (k = 0; k < FIR_REF_NTAPS; k++) {
            acc += (int64_t)h[k] * (int64_t)state[k];
        }

        /* Clarification C1: the sum never wraps. Clamping it to int32 here is
         * what the 36-bit hardware adder tree plus its final clamp does, and
         * it is unobservable at the output: any |acc| above 2^31 already
         * saturates y to +-32767. */
        if (acc > (int64_t)INT32_MAX) acc = (int64_t)INT32_MAX;
        if (acc < (int64_t)INT32_MIN) acc = (int64_t)INT32_MIN;

        y[i] = fir_ref_sat16((acc + FIR_REF_ROUND) >> FIR_REF_SHIFT);
    }
}

void fir_ref_block_fast(const int16_t *x, const int16_t *h, int n, int16_t *y)
{
    int i, k;

    for (i = 0; i < n; i++) {
        int32_t acc = 0;
        int kmax = (i < FIR_REF_NTAPS - 1) ? i : FIR_REF_NTAPS - 1;

        /* Samples before the start of the block are zero, so the taps that
         * would reach them are simply not accumulated. */
        for (k = 0; k <= kmax; k++) {
            acc += (int32_t)h[k] * (int32_t)x[i - k];
        }

        /* Under the gain budget |acc| <= 2^30, so acc + 0x4000 cannot
         * overflow int32. */
        y[i] = fir_ref_sat16((int64_t)((acc + FIR_REF_ROUND) >> FIR_REF_SHIFT));
    }
}
