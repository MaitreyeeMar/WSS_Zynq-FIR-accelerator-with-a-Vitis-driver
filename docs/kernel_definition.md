# Kernel definition -- interface freeze v1.0

**Project:** T-1, Zynq FIR accelerator with a Vitis driver
**Status:** frozen at the end of Week 1, together with
[`register_map.md`](register_map.md). Changing anything here invalidates every
vector in `vectors/`, so it needs a new version row and both signatures.

The kernel is fixed by the project brief so that results are comparable
between teams. This document does not change it; it writes down exactly what
the fixed kernel means in the four places where the brief leaves room for two
readings, so that the RTL, the C reference and the Python model cannot drift
apart.

---

## 1. Data

| Quantity | Type | Notes |
|---|---|---|
| Input samples `x[n]` | signed 16-bit integers | -32768 to 32767 |
| Coefficients `h[k]`, k = 0..15 | signed 16-bit, Q1.15 | `h[k]` multiplies `x[n-k]`; 0x8000 = -1.0, 0x7FFF = +0.999969 |
| Output samples `y[n]` | signed 16-bit integers | same scale as the input |
| Taps | 16 | fixed |
| Block length `n` | 1 to 256 | 256 unless stated; register `N_SAMPLES` |

Samples carried over AXI4-Lite occupy the low 16 bits of a 32-bit word. The
upper 16 bits are ignored on write and are the sign extension of bit 15 on
read.

## 2. The kernel

For a block of `n` samples, with the filter state cleared before the first
sample:

```
acc[i] = sum over k = 0..15 of h[k] * x[i-k]          x[m] = 0 for m < 0
y[i]   = sat16( ( acc[i] + 0x4000 ) >> 15 )
```

where

* `>>` is an **arithmetic** right shift, equivalently floor division by 32768,
  so it rounds towards minus infinity before saturation;
* `sat16(v)` clamps to -32768 .. 32767;
* `acc[i]` is formed **without wrap-around** -- see clarification C1.

Because `h[k]` is Q1.15 and `x` is an integer, each product is the sample
scaled by 2^15; the `>> 15` brings the result back to the input scale and the
`+0x4000` is half an output LSB, so the shift rounds rather than truncates.

### Worked example

`h[0] = 0x4000` (exactly 0.5), all other coefficients 0, `x = [1, -1, 2, -2]`:

| i | `x[i]` | `acc[i]` | `acc+0x4000` | `>> 15` | `y[i]` |
|---|---|---|---|---|---|
| 0 | 1 | 16384 | 32768 | 1 | 1 |
| 1 | -1 | -16384 | 0 | 0 | 0 |
| 2 | 2 | 32768 | 49152 | 1 | 1 |
| 3 | -2 | -32768 | -16384 | -1 | -1 |

Every one of these is an exact half-LSB tie, which is why `rounding_ties` is
one of the committed vector sets: it is the cheapest way to catch an
implementation that rounds half away from zero or truncates.

## 3. Clarifications agreed before any code was written

### C1. "The sum is held in 32 bits" means no wrap-around

The brief says the sum is held in 32 bits. Taken literally as a 32-bit
two's complement register that wraps, the kernel would be ill-defined for
exactly the vector set the brief asks for: with maximum constant input and
maximum coefficients the exact sum is

```
16 * 32767 * 32767 = 17 178 820 624  ~=  2^34
```

which is eight times larger than `INT32_MAX`. A wrapping accumulator turns the
intended saturation into an arbitrary number.

**Agreed reading: the sum is formed exactly and is then clamped, not wrapped,
to the signed 32-bit range before the rounding and shift.**

This costs nothing and is not a change in observable behaviour, because the
clamp can never be seen at the output:

* `y` saturates high as soon as `acc >= 1 073 692 672` (= 2^30 - 49152);
* `y` saturates low as soon as `acc <= -1 073 725 441` (= -(2^30 - 16383)).

Both thresholds are about 2^30, so **every** accumulator value big enough to
reach the int32 boundary has already saturated the output. Clamping at 2^31
and carrying full precision give identical outputs for all inputs; only
wrap-around differs.

Implementations:

* Hardware: the adder tree is 36 bits wide (`FIR_ACC_WIDTH`), which is exact
  for 16 products of magnitude up to 2^30 (worst case 2^34, plus a sign bit),
  then clamps to 32 bits.
* C and Python: accumulate in 64-bit / arbitrary precision, then clamp.
* The timing version `fir_ref_block_fast()` uses a plain `int32_t`
  accumulator, which is safe only under C3 and is checked against the
  normative version on every vector.

Two committed vector sets pin this down from both sides: `sat_pos_max`
(accumulator 2^34, outside int32) and `sat_pos_safe` (accumulator 2147418112,
just inside int32, output still saturated).

### C2. Rounding direction

`+0x4000` followed by an arithmetic shift rounds **half up, towards positive
infinity**: +1 becomes 1 but -1 becomes 0. It is not round-half-away-from-zero
and not round-to-even. In C, `>>` on a negative signed value is only
implementation-defined, so `fir_ref_shift_is_arithmetic()` checks the compiler
at start-up rather than trusting it.

### C3. Coefficient gain budget

Randomly generated coefficient sets are scaled so that

```
sum over k of |h[k]|  <=  32768
```

With 16-bit inputs this bounds `|acc|` by 2^30, which

* keeps the accumulator inside int32, so a 32-bit implementation is provably
  correct on every random block, and
* makes the fast software reference valid, so the Week 4 speed-up compares
  like with like.

The budget is a property of the *random* sets only. The deterministic
saturation sets deliberately break it, which is their job.
`fir_ref_coefs_in_budget()` and `golden_model.gain()` test it, and
`check_vectors.py` re-checks every random block.

### C4. Block boundaries

The tap line is cleared at the start of every block. The first output of a
block therefore uses one real sample and fifteen zeros; the response is fully
settled from sample 15 onwards. There is no sample history between blocks,
which is what makes a block reproducible on its own and lets the on-board test
run a thousand of them independently.

For `n < 256` only `IN_BUF[0..n-1]` is written and only `OUT_BUF[0..n-1]` is
read; the remaining buffer words keep whatever they held and are not part of
the comparison.

## 4. Reference coefficient set

A 16-tap Hamming-windowed low-pass with cutoff 0.25 of the sample rate,
normalised to unity DC gain and quantised to Q1.15
(`golden_model.lowpass_coefs()`):

```
h = [  -54,   -93,   214,   449,  -854, -1565,  3090, 10062,
     10062,  3090, -1565,  -854,   449,   214,   -93,   -54]
sum|h| = 32762   (inside the C3 budget)
```

This set is used by the deterministic vectors that are not about saturation,
and by every timing measurement, so that software and hardware always filter
the same thing.

## 5. Vector sets

Generated by `scripts/gen_vectors.py` into `vectors/`, one directory per set,
with `coefs.hex`, `input.hex`, `expected.hex` and `meta.json`. All files hold
4-digit lowercase hex, one 16-bit two's complement value per line, directly
readable by `$readmemh`.

| Set | n | What it is for |
|---|---|---|
| `zeros` | 256 | Output must be all zeros. |
| `impulse` | 256 | Scaled impulse, reference coefficients: the first 16 outputs reproduce `h`, checking tap ordering. |
| `impulse_ramp` | 256 | Impulse into `h[k] = 64(k+1)`: the output is *exactly* 64, 128, ... 1024, so a reversed tap line is unmistakable. |
| `delay15` | 256 | Only `h[15]` non-zero: a 15-sample delay, checking the far end of the tap line. |
| `sat_pos_max` | 256 | Maximum constant input, maximum coefficients: output saturation *and* clarification C1 (accumulator 2^34). |
| `sat_pos_safe` | 256 | Output saturation with the accumulator just inside int32. |
| `sat_neg_min` | 256 | Steady-state accumulator exactly `INT32_MIN`; negative saturation. |
| `alt_max_min` | 256 | Alternating +32767 / -32768 with alternating-sign maximum coefficients: saturation in both directions on alternate samples. |
| `alt_cancel` | 256 | The same input with all-positive coefficients: the window always sums to -8, so the output is exactly -8 in steady state. The opposite failure mode to `alt_max_min`. |
| `rounding_ties` | 256 | Every sample is an exact half-LSB tie; fixes C2. |
| `short_n1` | 1 | Shortest legal block. |
| `short_n17` | 17 | One more than the tap count: the tap line fills exactly once. |
| `random_sim` | 100 x 256 | General correctness in simulation. |
| `prng` | - | Pins the xorshift32 stream and its first two blocks, so the C generator used for the 1000 on-board blocks can be proved identical to the Python one before the board run. |

The 1000 on-board blocks are **not** stored. Both sides regenerate them from
the same xorshift32 (`x ^= x<<13; x ^= x>>17; x ^= x<<5`, seed `0x13579BDF`),
drawing 16 coefficient words then 256 sample words per block, with the integer
coefficient scaling of C3. `vectors/prng/` makes that reproducible rather than
a promise.

## 6. Models and checks

| File | Role |
|---|---|
| `scripts/golden_model.py` | Normative Python model and vector generator. |
| `sw/ref/fir_ref.c` / `.h` | C reference; the same source runs on the host and on the Zynq. |
| `sw/ref/prng.c` / `.h` | C side of the shared PRNG. |
| `sw/ref/test_fir_ref.c` | Checks the C reference and PRNG against `vectors/`. |
| `scripts/check_vectors.py` | Recomputes every committed vector with an *independently written* reference and checks analytic properties. |
| `scripts/week1_check.py` | Runs everything above that does not need a board. |

## 7. Sign-off

Both members sign that this is the kernel their code implements.

| Role | Name | Signature | Date |
|---|---|---|---|
| Member A, hardware | _______________ | _______________ | __________ |
| Member B, software | _______________ | _______________ | __________ |

| Version | Date | Change |
|---|---|---|
| 1.0 | (fill in at the freeze meeting) | First frozen definition, with clarifications C1 to C4. |
