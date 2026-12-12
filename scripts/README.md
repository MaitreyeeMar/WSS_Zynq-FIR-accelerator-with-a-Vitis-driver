# scripts/

| Script | What it does | Needs |
|---|---|---|
| `golden_model.py` | The normative Python model: the kernel, the reference coefficients, and the shared PRNG. | Python 3.8+, standard library only |
| `gen_vectors.py` | Regenerates `vectors/`. `--check` fails if the tree is stale. | as above |
| `check_vectors.py` | Recomputes every committed vector with an *independently written* reference, checks analytic properties, and verifies the manifest hashes. | as above |
| `check_register_map.py` | Proves `docs/register_map.md`, `rtl/fir_regs.vh` and `sw/driver/fir_regs.h` agree on every offset, word count and reset value. | as above |
| `freeze_record.py` | Writes or verifies `docs/interface_freeze.md`, the hash record of the frozen interface. | as above |
| `week1_check.py` | Runs all of the above, plus the C self-test when a compiler is available. | as above |
| `stats.py` | Week 4: mean and spread of the timing runs, and the plots. | not written yet |
| `rebuild.tcl` | Week 4: rebuilds the Vivado project and exports the hardware platform from a fresh clone. | not written yet |

Nothing in Week 1 needs numpy, Vivado or a board, by design: the mentor can
clone the repository and run `python scripts/week1_check.py` on any machine.
