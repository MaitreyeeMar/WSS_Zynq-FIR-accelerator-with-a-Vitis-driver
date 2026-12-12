#!/usr/bin/env python3
"""
T-1 Zynq FIR accelerator -- test-vector generator (Member B).

Writes vectors/ from the golden model in scripts/golden_model.py. Every file
under vectors/ is generated; never edit one by hand.

    python scripts/gen_vectors.py            # regenerate vectors/
    python scripts/gen_vectors.py --check    # fail if the tree is stale

Layout, one directory per vector set:

    vectors/<set>/coefs.hex      16 lines (or 16 per block), 4 hex digits
    vectors/<set>/input.hex      n lines  (or n per block)
    vectors/<set>/expected.hex   n lines  (or n per block)
    vectors/<set>/meta.json      length, purpose, accumulator range

Data files hold nothing but 4-digit lowercase hex, one 16-bit two's
complement value per line, so $readmemh reads them directly and a three-line
parser reads them in C or Python.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from golden_model import (                                   # noqa: E402
    GAIN_BUDGET, NMAX, NTAPS, PRNG_SEED, Xorshift32, acc_fits_int32,
    acc_range, fir_block, gain, lowpass_coefs, random_block, to_hex16,
)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VEC = os.path.join(ROOT, "vectors")

N_RANDOM_SIM = 100        # random blocks checked in simulation
N_RANDOM_BOARD = 1000     # random blocks checked on the board (PRNG, not stored)

REF_H = lowpass_coefs()   # reference coefficient set


# ------------------------------------------------------------------ writing

_written: dict[str, str] = {}


def normalise(text: str) -> str:
    """LF line endings, whatever the platform checked out."""
    return text.replace("\r\n", "\n").replace("\r", "\n")


def emit(relpath: str, text: str) -> None:
    """Record a file's content (written or compared later)."""
    _written[relpath.replace("\\", "/")] = text


def emit_hex(relpath: str, values) -> None:
    emit(relpath, "".join(to_hex16(v) + "\n" for v in values))


def flush(check_only: bool) -> int:
    """Write every recorded file, or compare against what is on disk."""
    stale = []
    for rel, text in sorted(_written.items()):
        path = os.path.join(ROOT, rel)
        if check_only:
            try:
                with open(path, "r", encoding="utf-8", newline="") as f:
                    on_disk = normalise(f.read())
            except FileNotFoundError:
                on_disk = None
            if on_disk != text:
                stale.append(rel)
        else:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w", encoding="utf-8", newline="") as f:
                f.write(text)
    if check_only:
        if stale:
            print("STALE (regenerate with: python scripts/gen_vectors.py)")
            for rel in stale:
                print("  " + rel)
            return 1
        print(f"vectors/ up to date ({len(_written)} files)")
        return 0
    print(f"wrote {len(_written)} files under vectors/")
    return 0


# ------------------------------------------------------------- vector sets

SETS = []     # (name, purpose, h, x, n) for the single-block sets


def add_set(name, purpose, h, x, n=None):
    n = len(x) if n is None else n
    y = fir_block(x, h, n)
    SETS.append((name, purpose, h, x[:n], y, n))

    emit_hex(f"vectors/{name}/coefs.hex", h)
    emit_hex(f"vectors/{name}/input.hex", x[:n])
    emit_hex(f"vectors/{name}/expected.hex", y)
    emit(f"vectors/{name}/meta.json", json.dumps({
        "name": name,
        "purpose": purpose,
        "blocks": 1,
        "n_samples": n,
        "n_taps": NTAPS,
        "coef_gain_sum_abs": gain(h),
        "coef_gain_budget": GAIN_BUDGET,
        "accumulator_min": acc_range(x, h, n)[0],
        "accumulator_max": acc_range(x, h, n)[1],
        "accumulator_fits_int32": acc_fits_int32(x, h, n),
        "saturated_outputs": sum(1 for v in y if v in (-32768, 32767)),
    }, indent=2) + "\n")


def build_sets():
    # ---- the five sets named in the project brief ------------------------
    add_set("zeros",
            "All-zero input: the output must be all zeros.",
            REF_H, [0] * NMAX)

    imp = [0] * NMAX
    imp[0] = 32767
    add_set("impulse",
            "Scaled unit impulse with the reference coefficients: the first "
            "16 outputs reproduce h[0..15] in order, a direct check of tap "
            "ordering.",
            REF_H, imp)

    add_set("sat_pos_max",
            "Maximum constant input with maximum coefficients. The exact sum "
            "is 16*32767*32767 and does NOT fit in int32, so this set also "
            "pins down clarification C1 (no wrap-around): every output must "
            "saturate to +32767.",
            [32767] * NTAPS, [32767] * NMAX)

    alt = [32767 if (i % 2 == 0) else -32768 for i in range(NMAX)]
    alt_h = [32767 if (k % 2 == 0) else -32767 for k in range(NTAPS)]
    add_set("alt_max_min",
            "Alternating +32767 / -32768 input with alternating-sign maximum "
            "coefficients. The signs line up so that every product has the "
            "sign of the newest sample: the output slams against +32767 and "
            "-32768 on alternate samples, which is saturation in both "
            "directions plus a full-scale sign check.",
            alt_h, alt)

    add_set("alt_cancel",
            "The same alternating input with all-positive maximum "
            "coefficients: eight products cancel eight others, so the output "
            "stays small. The opposite failure mode to alt_max_min -- a sign "
            "error here shows up as a huge output instead of a small one.",
            [32767] * NTAPS, alt)

    # (the fifth set, 100 random blocks, is built below)

    # ---- corner cases beyond random --------------------------------------
    ramp_h = [(k + 1) * 64 for k in range(NTAPS)]
    add_set("impulse_ramp",
            "Impulse into h[k] = 64*(k+1). Every output is exact "
            "(y[k] = 64*(k+1)), so a swapped or reversed tap line is "
            "unmistakable rather than merely close.",
            ramp_h, imp)

    delay_h = [0] * NTAPS
    delay_h[15] = 32767
    delay_x = [((i * 37) % 2001) - 1000 for i in range(NMAX)]
    add_set("delay15",
            "Only h[15] is non-zero: the filter is a 15-sample delay. Checks "
            "the far end of the tap line and the zeroed state at the start "
            "of a block.",
            delay_h, delay_x)

    add_set("sat_pos_safe",
            "Maximum constant input with h[k] = 0x1000: the exact sum is "
            "2147418112, just inside int32, and the output still saturates. "
            "A 32-bit implementation that wraps would still pass this set, "
            "so it separates output saturation from accumulator width.",
            [0x1000] * NTAPS, [32767] * NMAX)

    add_set("sat_neg_min",
            "Most negative constant input with h[k] = 0x1000: the steady "
            "state accumulator is exactly -2147483648 (INT32_MIN). Boundary "
            "case for the accumulator and for negative saturation.",
            [0x1000] * NTAPS, [-32768] * NMAX)

    tie_h = [0] * NTAPS
    tie_h[0] = 0x4000                      # exactly 0.5 in Q1.15
    tie_x = []
    for i in range(NMAX):
        v = (i // 2) + 1
        tie_x.append(v if i % 2 == 0 else -v)
    add_set("rounding_ties",
            "h[0] = 0.5 only, so every accumulator is an exact half LSB tie. "
            "Fixes the rounding direction: +0x4000 then an arithmetic shift "
            "rounds half up (towards +infinity), so +1 -> 1 but -1 -> 0.",
            tie_h, tie_x)

    add_set("short_n1",
            "N_SAMPLES = 1: shortest legal block, checks the length register "
            "and the pipeline drain.",
            REF_H, imp, n=1)

    add_set("short_n17",
            "N_SAMPLES = 17: one more than the tap count, so the tap line "
            "fills exactly once. Only the first 17 words of IN_BUF are "
            "written and only the first 17 of OUT_BUF are read.",
            REF_H, imp, n=17)

    # ---- 100 random blocks for simulation --------------------------------
    rng = Xorshift32(PRNG_SEED)
    all_h, all_x, all_y = [], [], []
    acc_lo, acc_hi = 0, 0
    sat_count = 0
    for _ in range(N_RANDOM_SIM):
        h, x = random_block(rng, NMAX)
        y = fir_block(x, h, NMAX)
        lo, hi = acc_range(x, h, NMAX)
        acc_lo, acc_hi = min(acc_lo, lo), max(acc_hi, hi)
        sat_count += sum(1 for v in y if v in (-32768, 32767))
        all_h += h
        all_x += x
        all_y += y
    emit_hex("vectors/random_sim/coefs.hex", all_h)
    emit_hex("vectors/random_sim/input.hex", all_x)
    emit_hex("vectors/random_sim/expected.hex", all_y)
    emit("vectors/random_sim/meta.json", json.dumps({
        "name": "random_sim",
        "purpose": ("100 random blocks, concatenated block after block: 16 "
                    "coefficient words then 256 input words and 256 expected "
                    "words per block. General correctness against the golden "
                    "model."),
        "blocks": N_RANDOM_SIM,
        "n_samples": NMAX,
        "n_taps": NTAPS,
        "prng": "xorshift32",
        "prng_seed": f"0x{PRNG_SEED:08X}",
        "coef_gain_budget": GAIN_BUDGET,
        "accumulator_min": acc_lo,
        "accumulator_max": acc_hi,
        "accumulator_fits_int32": (-(1 << 31) <= acc_lo and acc_hi <= (1 << 31) - 1),
        "saturated_outputs": sat_count,
    }, indent=2) + "\n")

    # ---- PRNG pinning for the 1000 on-board blocks -----------------------
    # The board test does not store 1000 blocks; it regenerates them with the
    # same xorshift32 in C. These files pin the stream so the C PRNG can be
    # proved bit-identical before the board run.
    rng = Xorshift32(PRNG_SEED)
    first = [rng.next_u32() for _ in range(32)]
    emit("vectors/prng/stream_u32.txt",
         "".join(f"{v:08x}\n" for v in first))

    rng = Xorshift32(PRNG_SEED)
    for b in range(2):
        h, x = random_block(rng, NMAX)
        y = fir_block(x, h, NMAX)
        emit_hex(f"vectors/prng/block{b}_coefs.hex", h)
        emit_hex(f"vectors/prng/block{b}_input.hex", x)
        emit_hex(f"vectors/prng/block{b}_expected.hex", y)
    emit("vectors/prng/meta.json", json.dumps({
        "name": "prng",
        "purpose": ("Pins the xorshift32 stream used to generate the 1000 "
                    "on-board random blocks. stream_u32.txt is the first 32 "
                    "raw 32-bit words; block0/block1 are the first two blocks "
                    "in the frozen draw order (16 coefficient draws, then 256 "
                    "sample draws). Note that block0 and block1 are also the "
                    "first two blocks of random_sim."),
        "prng": "xorshift32: x ^= x<<13; x ^= x>>17; x ^= x<<5 (32-bit)",
        "prng_seed": f"0x{PRNG_SEED:08X}",
        "board_blocks": N_RANDOM_BOARD,
        "coef_rule": ("raw[k] = sign-extended low 16 bits of the draw; if "
                      "sum|raw| > 32768 then h[k] = sign(raw[k]) * "
                      "((|raw[k]| * 32768) / sum|raw|) with integer division "
                      "truncating toward zero."),
    }, indent=2) + "\n")


# ----------------------------------------------- generated C vector header

def build_c_header():
    lines = [
        "/* GENERATED by scripts/gen_vectors.py -- do not edit.",
        " *",
        " * The deterministic vector sets as C arrays, so the Vitis",
        " * application can run them on the board without a filesystem.",
        " * The 100/1000 random blocks are not here: they are regenerated",
        " * from the xorshift32 PRNG in sw/ref/prng.c.",
        " */",
        "#ifndef FIR_VECTORS_H_",
        "#define FIR_VECTORS_H_",
        "",
        "#include <stdint.h>",
        "",
        "#define FIR_VEC_NTAPS 16",
        f"#define FIR_VEC_COUNT {len(SETS)}",
        "",
        "typedef struct {",
        "    const char     *name;",
        "    int             n_samples;",
        "    const int16_t  *coefs;    /* FIR_VEC_NTAPS entries */",
        "    const int16_t  *input;    /* n_samples entries */",
        "    const int16_t  *expected; /* n_samples entries */",
        "} fir_vector_t;",
        "",
    ]

    def arr(name, values):
        body = []
        for i in range(0, len(values), 8):
            body.append("    " + ", ".join(f"{v:6d}" for v in values[i:i + 8]) + ",")
        return [f"static const int16_t {name}[{len(values)}] = {{"] + body + ["};", ""]

    for name, _purpose, h, x, y, n in SETS:
        lines += arr(f"fir_vec_{name}_h", h)
        lines += arr(f"fir_vec_{name}_x", x)
        lines += arr(f"fir_vec_{name}_y", y)

    lines.append("static const fir_vector_t fir_vectors[FIR_VEC_COUNT] = {")
    for name, _purpose, _h, _x, _y, n in SETS:
        lines.append(f'    {{ "{name}", {n}, fir_vec_{name}_h, '
                     f"fir_vec_{name}_x, fir_vec_{name}_y }},")
    lines += ["};", "", "#endif /* FIR_VECTORS_H_ */", ""]
    emit("vectors/fir_vectors.h", "\n".join(lines))


# ------------------------------------------------------------- the manifest

def build_manifest():
    files = {}
    for rel, text in sorted(_written.items()):
        if rel.endswith("manifest.json"):
            continue
        digest = hashlib.sha256(text.encode("utf-8")).hexdigest()
        files[rel] = {"sha256": digest, "lines": text.count("\n")}
    emit("vectors/manifest.json", json.dumps({
        "generator": "scripts/gen_vectors.py",
        "golden_model": "scripts/golden_model.py",
        "note": ("SHA-256 of each file's text with LF line endings. Run "
                 "'python scripts/gen_vectors.py --check' to prove the tree "
                 "matches the model."),
        "sets": [s[0] for s in SETS] + ["random_sim", "prng"],
        "files": files,
    }, indent=2) + "\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--check", action="store_true",
                    help="do not write; fail if vectors/ is stale")
    args = ap.parse_args()

    build_sets()
    build_c_header()
    build_manifest()
    sys.exit(flush(args.check))


if __name__ == "__main__":
    main()
