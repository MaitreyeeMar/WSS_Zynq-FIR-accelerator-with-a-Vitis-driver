# Day-0 check log (Week 1, days 1 to 2)

Both members do this independently on their own machine; tool installs fail
in different ways on different machines, and the point is to find that out in
week 1 rather than in week 3. **If a step fails, tell the mentor the same
day.**

Fill in the status and the evidence column as you go, commit this file, and
do not mark a row done without the evidence named.

**Status.** The board half is still not started: no board has been confirmed,
so steps 2 to 7 below are unfilled. The **simulation substitute is done and
logged** -- see section "Simulation substitute" at the end, and the committed
logs in `results/sim/`.

| Member | Name | Machine / OS | Vivado + Vitis version | Board |
|---|---|---|---|---|
| A (hardware) | _________ | _________ | _________ | _________ |
| B (software) | _________ | _________ | _________ | _________ |

## Steps

| # | Step | Evidence to record | A | B |
|---|---|---|---|---|
| 1 | Vivado and Vitis installed, licence covers the device (check before installing: the free edition does not cover every part) | version string, device family installed | ☐ | ☐ |
| 2 | The I-2 Day-0 check, on a Zynq board | as defined in I-2 | ☐ | ☐ |
| 3 | Vitis builds and runs hello-world on the board's processor, printing on the serial console | a copy of the console output, pasted into `results/day0/` | ☐ | ☐ |
| 4 | A stock AXI IP from the Vivado catalogue connects in a block design and the processor reads one of its registers | the value read, and the address the address editor assigned | ☐ | ☐ |
| 5 | Confirm the board and part number, and that `FCLK_CLK0` is at 100 MHz | part number, e.g. `xc7z010clg400-1`, and the clock setting | ☐ | ☐ |
| 6 | Confirm the DSP slice and block RAM counts of the part | from the Vivado device view: DSP48E1 count, BRAM count | ☐ | ☐ |
| 7 | Read the timer frequency out of the BSP rather than assuming it | the BSP constant and its value | ☐ | ☐ |

Steps 5 to 7 are not in the brief's Day-0 list. They are here because three
later decisions depend on them: the parallel 16-multiplier engine needs step
6 (see `fir_engine_sketch.md` section 10), the cycle-to-microsecond
conversion needs step 7, and the 100 MHz timing target needs step 5.

## Evidence

Paste console output, screenshots and version strings under `results/day0/`
and link them here:

* Member A: _____________________
* Member B: _____________________

## Problems found

| Date | Who | What failed | What fixed it (or: still open, mentor told on ___) |
|---|---|---|---|
|  |  |  |  |

## Risk register opened on day 0

| Risk | Status | Response |
|---|---|---|
| Board availability (the main risk in the brief) | unknown until step 2 | Without a board: simulate with AMD's AXI Verification IP and report cycle counts instead of wall-clock speed-up. The RTL, vectors, driver and simulation work are unaffected. |
| Device short of DSP slices | unknown until step 6 | Sequential engine with 8 multipliers; see the table in `fir_engine_sketch.md` section 10. Below 8 multipliers the 3x compute speed-up criterion cannot be met, so tell the mentor. |
| Free-edition licence does not cover the device | unknown until step 1 | Raise it on day 1. |


---

# Simulation substitute (done, 19 December 2026)

The project brief's fallback for no board is to "use AXI verification IP in
simulation and report cycle counts instead of wall-clock speed-up". This is
that path, taken with Icarus Verilog so that it runs on any machine and in
CI, with no Vivado licence and no hardware. The AMD AXI Verification IP run
still has to happen in Week 3 on a machine with Vivado; what is replaced here
is the *Day-0* confidence that the toolchain, the IP and the software agree,
not the Week 3 protocol sign-off.

## What was run

```
python3 scripts/run_sim.py        # logs land in results/sim/
make -C sw/sim test               # the driver against the C model of the IP
python3 scripts/week1_check.py    # register map, vectors, freeze, C model
```

Every one of these runs on each push through `.github/workflows/ci.yml`, so
the result is dated and public rather than a claim in a document.

## Results

Run 50449906919, 19 December 2026, Icarus Verilog 12.0 on ubuntu-latest.
Logs are committed under `results/sim/`.

| Testbench | What it covers | Result |
|---|---|---|
| `tb_fir_engine` | the engine alone, all 13 vector sets, including 100 random blocks | 13/13 pass |
| `tb_fir_accel_top` | the whole IP through AXI4-Lite, the same 13 sets, driven with the exact register sequence the driver uses | 13/13 pass |
| `tb_fir_axi_proto` | reset values, reserved offsets, sign extension, N_SAMPLES range checking, start while busy, config writes while busy, soft reset, done cleared by the next start, a one-sample block, and OKAY on every access | 34/34 checks pass |
| `sw/sim` driver tests | the unmodified driver against a synchronous C model of the IP | 28,319 checks pass |
| `scripts/week1_check.py` | register map cross-check, vector regeneration and verification, freeze record, C golden model | 5/5 pass |

Measured, not estimated:

| Quantity | Measured | Where |
|---|---|---|
| Cycles for a 256-sample block | **266** (`CYCLE_CNT`) | every `tb_fir_accel_top` log |
| Cycles for a 1-sample block | **11** | `results/sim/tb_fir_axi_proto.log` |
| Compute time at 100 MHz | **2.66 us** | 266 cycles / 100 MHz |
| AXI4-Lite responses | every access answered OKAY | the BFM fails the run on anything else |

## What this found

The first full-IP run failed on seven of the thirteen sets. The slave was
indexing the coefficient registers with `woff[5:2]`, forgetting that the
`COEF` window starts at `0x010`, so `COEF[k]` landed at internal index
`(k + 4) mod 16` and every coefficient set reached the engine rotated by 12.

It is worth recording which tests did *not* catch it:

* the engine testbench, because it is handed the coefficients directly;
* the protocol testbench's coefficient readback, because the read was wrong
  in exactly the same way as the write;
* all six vector sets whose coefficients are constant, because a rotation of
  a constant vector is the same vector.

`impulse` and `impulse_ramp` caught it at once, and the one-sample block made
it unambiguous: a single input of 32767 through `h[0] = -54` came back as
449, which is `h[3]`. That is precisely the job `impulse_ramp` was added for
in Week 1.

## What the substitute does not cover

* Anything about the real device: timing closure, utilization, power.
* AXI protocol *compliance* in the formal sense. The BFM is ours; AMD's AXI
  Verification IP has assertions ours does not. Week 3.
* The processor side: cache settings, the global timer, real bus latency.
  Every end-to-end timing number still needs the board.
