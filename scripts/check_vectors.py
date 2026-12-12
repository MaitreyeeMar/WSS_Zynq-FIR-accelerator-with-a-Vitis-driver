#!/usr/bin/env python3
"""
Verify everything under vectors/ -- the files as committed, not the
generator's memory of them.

Three independent layers:

 1. An *independently written* reference (zero-padded direct convolution,
    floor division instead of a shift) recomputes every expected.hex from the
    committed coefs.hex and input.hex. A typo shared with the generator would
    have to be made twice, in two different formulations, to slip through.
 2. Analytic properties that do not use either model at all: the impulse
    response equals the coefficients, the delay set really delays, the
    saturation sets really saturate, ties round towards +infinity, and so on.
 3. The manifest hashes match the files on disk.

    python scripts/check_vectors.py
"""

from __future__ import annotations

import hashlib
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from golden_model import NTAPS, from_hex16                     # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VEC = os.path.join(ROOT, "vectors")

INT16_MIN, INT16_MAX = -32768, 32767
INT32_MIN, INT32_MAX = -(1 << 31), (1 << 31) - 1

problems: list[str] = []
checks = 0


def fail(msg: str) -> None:
    problems.append(msg)


def load_hex(path: str):
    with open(path, "r", encoding="utf-8") as f:
        return [from_hex16(line) for line in f if line.strip()]


# -- layer 1: an independent reference ---------------------------------------

def reference(x, h, n):
    """Same kernel, deliberately different code: no tap-line state, explicit
    zero padding, floor division rather than an arithmetic shift."""
    out = []
    for i in range(n):
        acc = 0
        for k in range(NTAPS):
            j = i - k
            if j >= 0:
                acc += h[k] * x[j]
        if acc > INT32_MAX:
            acc = INT32_MAX
        if acc < INT32_MIN:
            acc = INT32_MIN
        q = (acc + 16384) // 32768          # floor division == arithmetic >>15
        out.append(max(INT16_MIN, min(INT16_MAX, q)))
    return out


def check_set(name, blocks=1):
    global checks
    d = os.path.join(VEC, name)
    meta = json.load(open(os.path.join(d, "meta.json"), encoding="utf-8"))
    h_all = load_hex(os.path.join(d, "coefs.hex"))
    x_all = load_hex(os.path.join(d, "input.hex"))
    y_all = load_hex(os.path.join(d, "expected.hex"))

    if meta["blocks"] != blocks:
        fail(f"{name}: meta says {meta['blocks']} blocks, checker expects {blocks}")
        return None
    n = meta["n_samples"]
    if len(h_all) != NTAPS * blocks:
        fail(f"{name}: coefs.hex has {len(h_all)} values, expected {NTAPS * blocks}")
        return None
    if len(x_all) != n * blocks or len(y_all) != n * blocks:
        fail(f"{name}: input/expected have {len(x_all)}/{len(y_all)} values, "
             f"expected {n * blocks}")
        return None
    for v in h_all + x_all + y_all:
        if not (INT16_MIN <= v <= INT16_MAX):
            fail(f"{name}: value {v} outside the 16-bit range")
            return None

    bad = 0
    for b in range(blocks):
        h = h_all[b * NTAPS:(b + 1) * NTAPS]
        x = x_all[b * n:(b + 1) * n]
        y = y_all[b * n:(b + 1) * n]
        got = reference(x, h, n)
        checks += n
        for i, (a, e) in enumerate(zip(got, y)):
            if a != e:
                if bad < 3:
                    fail(f"{name}: block {b} sample {i}: file {e}, independent "
                         f"reference {a}")
                bad += 1
    if bad:
        fail(f"{name}: {bad} samples disagree with the independent reference")
    return h_all, x_all, y_all, n


# -- layer 2: analytic properties --------------------------------------------

def check_properties():
    global checks

    h, x, y, n = check_set("zeros")
    checks += 1
    if any(v != 0 for v in y):
        fail("zeros: output is not all zeros")

    h, x, y, n = check_set("impulse")
    checks += 1
    if x[0] != 32767 or any(v != 0 for v in x[1:]):
        fail("impulse: input is not a single scaled impulse")
    if any(abs(y[k] - h[k]) > 1 for k in range(NTAPS)):
        fail("impulse: the first 16 outputs do not reproduce the coefficients")
    if any(v != 0 for v in y[NTAPS:]):
        fail("impulse: the response does not die after 16 samples")

    h, x, y, n = check_set("impulse_ramp")
    checks += 1
    want = [64 * (k + 1) for k in range(NTAPS)] + [0] * (n - NTAPS)
    if y != want:
        fail("impulse_ramp: output is not the exact ramp 64,128,...,1024,0,...")

    h, x, y, n = check_set("delay15")
    checks += 1
    if any(v != 0 for v in y[:15]):
        fail("delay15: output before 15 samples is not zero")
    if any(abs(y[i] - x[i - 15]) > 1 for i in range(15, n)):
        fail("delay15: output is not x[n-15] to within one LSB")

    h, x, y, n = check_set("sat_pos_max")
    checks += 1
    if any(v != 32767 for v in y[1:]):
        fail("sat_pos_max: outputs after the first do not all saturate high")
    if json.load(open(os.path.join(VEC, "sat_pos_max", "meta.json"),
                      encoding="utf-8"))["accumulator_fits_int32"]:
        fail("sat_pos_max: this set is supposed to exceed int32 (clarification C1)")

    h, x, y, n = check_set("sat_pos_safe")
    checks += 1
    if not json.load(open(os.path.join(VEC, "sat_pos_safe", "meta.json"),
                          encoding="utf-8"))["accumulator_fits_int32"]:
        fail("sat_pos_safe: this set is supposed to stay inside int32")
    if y[-1] != 32767:
        fail("sat_pos_safe: steady state does not saturate high")

    h, x, y, n = check_set("sat_neg_min")
    checks += 1
    meta = json.load(open(os.path.join(VEC, "sat_neg_min", "meta.json"),
                          encoding="utf-8"))
    if meta["accumulator_min"] != INT32_MIN:
        fail(f"sat_neg_min: steady-state accumulator is {meta['accumulator_min']}, "
             f"expected exactly INT32_MIN")
    if y[-1] != -32768:
        fail("sat_neg_min: steady state does not saturate low")

    h, x, y, n = check_set("alt_max_min")
    checks += 1
    if not all(y[i] == (32767 if i % 2 == 0 else -32768) for i in range(2, n)):
        fail("alt_max_min: outputs do not alternate between both saturation limits")

    h, x, y, n = check_set("alt_cancel")
    checks += 1
    # Every full tap line holds eight +32767 and eight -32768 samples, so the
    # sum of the window is always -8 and the accumulator is always
    # 32767 * -8 = -262136, giving (-262136 + 16384) >> 15 = -8 exactly, for
    # both phases. A sign error turns this into a saturating output.
    if set(y[NTAPS:]) != {-8}:
        fail(f"alt_cancel: steady state is {sorted(set(y[NTAPS:]))}, expected "
             f"exactly -8 on every sample")

    h, x, y, n = check_set("rounding_ties")
    checks += 1
    # h[0] = 0.5 only, so y[i] should be floor((x[i] + 1) / 2): ties up.
    want = [(x[i] + 1) // 2 for i in range(n)]
    if y != want:
        fail("rounding_ties: ties do not round towards +infinity")

    h, x, y, n = check_set("short_n1")
    checks += 1
    if n != 1 or len(y) != 1:
        fail("short_n1: not a one-sample block")

    h, x, y, n = check_set("short_n17")
    checks += 1
    if n != 17:
        fail("short_n17: not a 17-sample block")

    res = check_set("random_sim", blocks=100)
    checks += 1
    if res is not None:
        h_all, x_all, _y, n = res
        for b in range(100):
            hb = h_all[b * NTAPS:(b + 1) * NTAPS]
            g = sum(abs(c) for c in hb)
            if g > 32768:
                fail(f"random_sim: block {b} has coefficient gain {g} > 32768, "
                     f"so its accumulator is not provably inside int32")
                break


def check_prng_files():
    global checks
    from golden_model import PRNG_SEED, Xorshift32, random_block, fir_block

    stream = [int(line, 16) for line in
              open(os.path.join(VEC, "prng", "stream_u32.txt"), encoding="utf-8")
              if line.strip()]
    rng = Xorshift32(PRNG_SEED)
    checks += len(stream)
    for i, want in enumerate(stream):
        got = rng.next_u32()
        if got != want:
            fail(f"prng: stream word {i} is {want:#010x} in the file, "
                 f"{got:#010x} from the model")
            break
    if len(set(stream)) != len(stream):
        fail("prng: the pinned stream repeats a value within 32 draws")

    rng = Xorshift32(PRNG_SEED)
    for b in range(2):
        h, x = random_block(rng, 256)
        y = fir_block(x, h, 256)
        fh = load_hex(os.path.join(VEC, "prng", f"block{b}_coefs.hex"))
        fx = load_hex(os.path.join(VEC, "prng", f"block{b}_input.hex"))
        fy = load_hex(os.path.join(VEC, "prng", f"block{b}_expected.hex"))
        checks += 3
        if h != fh or x != fx or y != fy:
            fail(f"prng: block{b} files do not match the model")

    # The first two PRNG blocks must be the first two random_sim blocks.
    rs_h = load_hex(os.path.join(VEC, "random_sim", "coefs.hex"))[:2 * NTAPS]
    p0 = load_hex(os.path.join(VEC, "prng", "block0_coefs.hex"))
    p1 = load_hex(os.path.join(VEC, "prng", "block1_coefs.hex"))
    checks += 1
    if rs_h != p0 + p1:
        fail("prng: block0/block1 are not the first two blocks of random_sim")


def check_manifest():
    global checks
    man = json.load(open(os.path.join(VEC, "manifest.json"), encoding="utf-8"))
    for rel, info in man["files"].items():
        path = os.path.join(ROOT, rel)
        checks += 1
        try:
            with open(path, "r", encoding="utf-8", newline="") as f:
                text = f.read().replace("\r\n", "\n").replace("\r", "\n")
        except FileNotFoundError:
            fail(f"manifest: {rel} is listed but missing")
            continue
        digest = hashlib.sha256(text.encode("utf-8")).hexdigest()
        if digest != info["sha256"]:
            fail(f"manifest: {rel} hash mismatch")


def main() -> int:
    check_properties()
    check_prng_files()
    check_manifest()

    if problems:
        print("VECTOR CHECK FAILED")
        for p in problems:
            print("  " + p)
        return 1
    print(f"vectors OK: {checks} checks, 13 sets + the PRNG pinning, "
          f"recomputed by an independent reference and by analytic properties")
    return 0


if __name__ == "__main__":
    sys.exit(main())
