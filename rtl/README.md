# rtl/

One file, and that is deliberate.

| File | What it is |
|---|---|
| `fir_regs.vh` | The AXI4-Lite register map as a Verilog header: offsets, window sizes, reset values, the `CTRL` and `STATUS` bit positions, and the kernel constants (`FIR_NTAPS`, `FIR_NMAX`, `FIR_SHIFT`, `FIR_ROUND`, `FIR_ACC_WIDTH`). |

This is **interface, not implementation.** It is one of the three places the
register map is written down -- the other two are `docs/register_map.md`,
which is normative prose, and `sw/driver/fir_regs.h`, which is the same map
for C -- and `scripts/check_register_map.py` proves all three agree on every
offset, word count and reset value. It is listed in the interface freeze
record, so changing it changes a SHA-256 in `docs/interface_freeze.md` and
both members have to re-sign.

The modules themselves -- `fir_engine`, `fir_axi_lite`, `fir_bram` and
`fir_accel_top`, whose ports are frozen in `docs/fir_engine_sketch.md`
section 6 -- are **Member A's deliverable and are committed in his half of
the submission**, not here. See the README's "Scope of this repository", and
`docs/ai_use.md` section 3A for why they were removed from this one.

They should `` `include "fir_regs.vh" `` rather than restate any constant: a
number written twice is a number that can disagree with itself, which is the
whole reason this file exists.
