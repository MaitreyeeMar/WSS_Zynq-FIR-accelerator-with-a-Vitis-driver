# vectors/ -- generated test vectors

**Everything in this directory is generated. Do not edit a file here.**

```
python scripts/gen_vectors.py           # regenerate
python scripts/gen_vectors.py --check   # fail if the tree is stale
python scripts/check_vectors.py         # verify the files independently
```

## Format

One directory per vector set:

| File | Contents |
|---|---|
| `coefs.hex` | 16 coefficient words (16 per block for multi-block sets) |
| `input.hex` | `n` input samples (per block) |
| `expected.hex` | `n` golden outputs (per block) |
| `meta.json` | length, purpose, coefficient gain, accumulator range, how many outputs saturate |

Data files contain nothing but 4-digit lowercase hex, one 16-bit two's
complement value per line, so `$readmemh` reads them directly and a
three-line parser reads them in C or Python.

`fir_vectors.h` is the same deterministic sets as C arrays, for the Vitis
application, which has no filesystem.

`manifest.json` holds the SHA-256 of every generated file.

## Sets

See `docs/kernel_definition.md` section 5 for what each set is for. In short:
`zeros`, `impulse`, `impulse_ramp`, `delay15`, `sat_pos_max`, `sat_pos_safe`,
`sat_neg_min`, `alt_max_min`, `alt_cancel`, `rounding_ties`, `short_n1`,
`short_n17`, and `random_sim` (100 blocks).

`prng/` is not a vector set. It pins the xorshift32 stream used to regenerate
the 1000 on-board random blocks in C, so that the C generator can be proved
identical to the Python one before the board run.
