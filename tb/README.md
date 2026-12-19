# tb/ -- testbenches

Written in Week 2. Run them all with `python scripts/run_sim.py`; the logs
land in `results/sim/` and the same command runs in CI on every push.

| File | Purpose |
|---|---|
| `tb_fir_engine.v` | Self-checking testbench for the engine alone. Reads `vectors/<set>/coefs.hex`, `input.hex` and `expected.hex` with `$readmemh`, drives the engine, compares every output word, and prints one `PASS`/`FAIL` line per set plus a final count. Must exit non-zero on any mismatch so the xsim log is evidence rather than decoration. |
| `tb_fir_axi_proto.v` | Protocol and corner cases through our own AXI4-Lite master BFM (`axi_master_tasks.vh`): reset values, reserved offsets reading 0, sign extension, `N_SAMPLES` range checking, `STATUS.error` on a start while busy and on a configuration write while busy, soft reset, done cleared by the next start, a one-sample block, and OKAY on every access. This is the testbench that stops a hung processor on the board. AMD's AXI Verification IP, which has assertions ours does not, is run in Week 3 on a machine with Vivado. |
| `tb_fir_accel_top.v` | The whole IP, driven through the BFM by exactly the sequence the driver performs, for all 13 vector sets including the 100 random blocks. |

Vector sets to run, from `docs/kernel_definition.md` section 5: `zeros`,
`impulse`, `impulse_ramp`, `delay15`, `sat_pos_max`, `sat_pos_safe`,
`sat_neg_min`, `alt_max_min`, `alt_cancel`, `rounding_ties`, `short_n1`,
`short_n17`, `random_sim` (100 blocks).

`random_sim` holds 100 blocks concatenated: 16 coefficient words per block in
`coefs.hex`, 256 input and 256 expected words per block in the other two
files.


## Status

All 27 runs pass: 13 vector sets through `tb_fir_engine`, the same 13 through
`tb_fir_accel_top`, and 34 checks in `tb_fir_axi_proto`. See
`docs/day0_check.md` for what the first full-IP run found.
