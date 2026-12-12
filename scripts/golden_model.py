"""
T-1 Zynq FIR accelerator -- Python golden model.

Normative definition of the fixed kernel (see docs/kernel_definition.md).
Pure standard library: no numpy/scipy, so a fresh clone runs it with any
CPython 3.8+.

    y[n] = sat16( ( sum_{k=0..15} h[k]*x[n-k] + 0x4000 ) >> 15 )

with x[m] = 0 for m < 0, the filter state cleared at the start of every
block, the sum formed without wrap-around (clarification C1 in
docs/kernel_definition.md), >> an arithmetic (floor) shift, and sat16
clamping to [-32768, 32767].
"""

from __future__ import annotations

# ---------------------------------------------------------------- constants

NTAPS = 16              # fixed by the kernel definition
NMAX = 256              # maximum block length
SHIFT = 15              # output right shift (Q1.15 coefficients)
ROUND = 1 << (SHIFT - 1)  # 0x4000, round-half-up
INT16_MIN, INT16_MAX = -32768, 32767
INT32_MIN, INT32_MAX = -(1 << 31), (1 << 31) - 1
# Coefficient gain budget: sum|h[k]| <= 2^15 guarantees |acc| <= 2^30, i.e.
# an accumulator that cannot overflow int32 under any 16-bit input.
GAIN_BUDGET = 1 << 15

ID_VALUE = 0x46495231   # "FIR1" -- value of the ID register


# ------------------------------------------------------------- small helpers

def sat16(v: int) -> int:
    """Clamp to the signed 16-bit range."""
    if v > INT16_MAX:
        return INT16_MAX
    if v < INT16_MIN:
        return INT16_MIN
    return v


def clamp32(v: int) -> int:
    """Clamp to the signed 32-bit range (the accumulator width)."""
    if v > INT32_MAX:
        return INT32_MAX
    if v < INT32_MIN:
        return INT32_MIN
    return v


def check_int16(values, what: str) -> None:
    for i, v in enumerate(values):
        if not (INT16_MIN <= v <= INT16_MAX):
            raise ValueError(f"{what}[{i}] = {v} is not a signed 16-bit value")


def to_hex16(v: int) -> str:
    """Signed 16-bit value as 4 lowercase hex digits (two's complement)."""
    return f"{v & 0xFFFF:04x}"


def from_hex16(s: str) -> int:
    v = int(s, 16) & 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def sign_extend16(v: int) -> int:
    """Low 16 bits of a 32-bit word, sign-extended -- the OUT_BUF read rule."""
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


# -------------------------------------------------------------- the kernel

def fir_block(x, h, n: int = None, trace: bool = False):
    """Filter one block. Returns the list of n output samples.

    x : input samples, signed 16-bit, at least n of them
    h : exactly 16 coefficients, signed 16-bit, Q1.15
    n : block length, 1..256 (default: len(x))
    trace: also return the per-sample exact accumulator values
    """
    if n is None:
        n = len(x)
    if not (1 <= n <= NMAX):
        raise ValueError(f"block length {n} outside 1..{NMAX}")
    if len(x) < n:
        raise ValueError("input shorter than the block length")
    if len(h) != NTAPS:
        raise ValueError(f"expected {NTAPS} coefficients, got {len(h)}")
    check_int16(x[:n], "x")
    check_int16(h, "h")

    # state[k] holds x[n-k]; cleared at the start of every block, which is
    # also what gives x[m] = 0 for m < 0.
    state = [0] * NTAPS
    out = []
    accs = []
    for i in range(n):
        state = [x[i]] + state[:NTAPS - 1]
        acc = 0
        for k in range(NTAPS):
            acc += h[k] * state[k]          # exact, arbitrary precision
        accs.append(acc)
        acc32 = clamp32(acc)                # clarification C1: no wrap-around
        out.append(sat16((acc32 + ROUND) >> SHIFT))
    return (out, accs) if trace else out


def acc_range(x, h, n: int = None):
    """(smallest, largest) exact accumulator value reached by this block."""
    _, accs = fir_block(x, h, n, trace=True)
    return min(accs), max(accs)


def max_abs_acc(x, h, n: int = None) -> int:
    """Largest |accumulator| reached by this block."""
    lo, hi = acc_range(x, h, n)
    return max(abs(lo), abs(hi))


def acc_fits_int32(x, h, n: int = None) -> bool:
    """True when every accumulator of this block is representable in int32,
    i.e. when even a naive 32-bit wrapping implementation would agree with
    the golden model on this block."""
    lo, hi = acc_range(x, h, n)
    return INT32_MIN <= lo and hi <= INT32_MAX


def gain(h) -> int:
    """sum |h[k]| -- the coefficient gain budget (see GAIN_BUDGET)."""
    return sum(abs(c) for c in h)


# ------------------------------------------------- coefficient construction

def scale_to_budget(raw, budget: int = GAIN_BUDGET):
    """Scale a raw coefficient vector so that sum|h| <= budget.

    Integer-only and truncating toward zero, so the identical arithmetic can
    be written in C for the on-board test (see sw/ref/prng.c).
    """
    s = gain(raw)
    if s <= budget:
        return list(raw)
    out = []
    for c in raw:
        mag = (abs(c) * budget) // s        # truncation toward zero
        out.append(-mag if c < 0 else mag)
    assert gain(out) <= budget
    check_int16(out, "h")
    return out


def lowpass_coefs(fc: float = 0.25, budget: int = GAIN_BUDGET):
    """16-tap Hamming-windowed low-pass, quantised to Q1.15.

    This is the reference coefficient set used by the deterministic vectors
    and by the timing measurements, so that every run filters the same thing.
    """
    import math
    taps = []
    for k in range(NTAPS):
        m = k - (NTAPS - 1) / 2.0
        sinc = 2.0 * fc if m == 0 else math.sin(2.0 * math.pi * fc * m) / (math.pi * m)
        win = 0.54 - 0.46 * math.cos(2.0 * math.pi * k / (NTAPS - 1))
        taps.append(sinc * win)
    total = sum(taps)
    taps = [t / total for t in taps]                       # unity DC gain
    q = [int(math.floor(t * 32768 + 0.5)) for t in taps]   # round half up
    q = [max(INT16_MIN, min(INT16_MAX, c)) for c in q]
    return scale_to_budget(q, budget)


# --------------------------------------------------------------- the PRNG
# xorshift32, used to generate the 1000 on-board random blocks without
# storing them. The C implementation in sw/ref/prng.c must produce the
# identical stream; vectors/prng/ pins the first values down.

PRNG_SEED = 0x13579BDF


class Xorshift32:
    def __init__(self, seed: int = PRNG_SEED):
        if seed & 0xFFFFFFFF == 0:
            raise ValueError("xorshift32 seed must not be zero")
        self.state = seed & 0xFFFFFFFF

    def next_u32(self) -> int:
        x = self.state
        x ^= (x << 13) & 0xFFFFFFFF
        x ^= x >> 17
        x ^= (x << 5) & 0xFFFFFFFF
        self.state = x & 0xFFFFFFFF
        return self.state

    def next_i16(self) -> int:
        """Low 16 bits of the next word, interpreted as signed."""
        return sign_extend16(self.next_u32())


def random_block(rng: Xorshift32, n: int = NMAX):
    """One (coefficients, samples) pair, in the frozen draw order:
    16 coefficient draws, then n sample draws."""
    raw = [rng.next_i16() for _ in range(NTAPS)]
    h = scale_to_budget(raw)
    x = [rng.next_i16() for _ in range(n)]
    return h, x
