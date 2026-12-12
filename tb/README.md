# tb/ -- testbenches

Empty until Week 2. What lands here, and what each file must do:

| File | Purpose |
|---|---|
| `tb_fir_engine.v` | Self-checking testbench for the engine alone. Reads `vectors/<set>/coefs.hex`, `input.hex` and `expected.hex` with `$readmemh`, drives the engine, compares every output word, and prints one `PASS`/`FAIL` line per set plus a final count. Must exit non-zero on any mismatch so the xsim log is evidence rather than decoration. |
| `tb_fir_axi_lite.v` | The slave against AMD's AXI Verification IP: handshakes, the one-cycle block RAM read latency, reserved offsets reading 0, `STATUS.error` on a start while busy, and never a `DECERR`. This is the testbench that stops a hung processor on the board. |
| `tb_fir_accel_top.v` | The whole IP, driven through the AXI VIP by the same sequence the driver performs, for all 13 vector sets including the 100 random blocks. |

Vector sets to run, from `docs/kernel_definition.md` section 5: `zeros`,
`impulse`, `impulse_ramp`, `delay15`, `sat_pos_max`, `sat_pos_safe`,
`sat_neg_min`, `alt_max_min`, `alt_cancel`, `rounding_ties`, `short_n1`,
`short_n17`, `random_sim` (100 blocks).

`random_sim` holds 100 blocks concatenated: 16 coefficient words per block in
`coefs.hex`, 256 input and 256 expected words per block in the other two
files.
