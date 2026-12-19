# Day-0 check log (Week 1, days 1 to 2)

Both members do this independently on their own machine; tool installs fail
in different ways on different machines, and the point is to find that out in
week 1 rather than in week 3. **If a step fails, tell the mentor the same
day.**

Fill in the status and the evidence column as you go, commit this file, and
do not mark a row done without the evidence named.

**Status.** The board half is still not started: no board has been confirmed,
so steps 2 to 7 below are unfilled. The **software substitute is done and
logged** -- see the section at the end, and the dated public run of it in
`.github/workflows/ci.yml`. It is a substitute for the *Day-0* confidence that
the toolchain and the software agree; it is not a substitute for the brief's
AXI-verification-IP fallback, which reports cycle counts and needs the RTL.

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

# Software substitute for the Day-0 check (done, 19 December 2026)

No board has been confirmed, and no member has Vivado or Vitis installed, so
steps 2 to 7 cannot be attempted. What *can* be established on day 0 without
any of that is the other thing the Day-0 check is for: that the repository
builds and runs from a clean checkout on a machine that is not ours, that the
three statements of the register map agree, and that the software half of the
project is consistent with itself. That is what this section records.

**What this is not.** The project brief's fallback for having no board is to
"use AXI verification IP in simulation and report cycle counts instead of
wall-clock speed-up". That fallback needs the RTL, which is Member A's half
and is not in this repository (see the README's "Scope"), so no cycle count
appears below. Any cycle number for this design is Member A's to measure and
report, and the Week 3 AMD AXI Verification IP run still has to happen on a
machine with Vivado.

## What was run

```
python3 scripts/week1_check.py    # register map, vectors, freeze record, C model
make -C sw/ref test               # the C golden model against the committed vectors
make -C sw/sim test               # the unmodified driver against the C model of the IP
```

Every one of these runs on each push through `.github/workflows/ci.yml`, on a
GitHub-hosted `ubuntu-latest` runner that starts from a fresh `git clone` and
has none of our local state -- which is the part that makes it evidence. Each
suite is then run a second time in the same workflow under a different
compiler (clang) with the address and undefined-behaviour sanitizers enabled
and warnings promoted to errors.

## Results

| Check | What it covers | Result |
|---|---|---|
| `scripts/check_register_map.py` | the register map in the document, in `rtl/fir_regs.vh` and in `sw/driver/fir_regs.h`, compared symbol by symbol | 10 symbols agree |
| `scripts/gen_vectors.py --check` | the committed vectors are exactly what the generator produces today | 62 files up to date |
| `scripts/check_vectors.py` | every vector recomputed by a separately written reference, plus analytic properties | 28,291 checks pass |
| `scripts/freeze_record.py --check` | the SHA-256 of every frozen interface file still matches the record | v1.1 verified |
| `sw/ref` self-test | the C golden model against all 13 committed vector sets | 56,165 checks pass |
| `sw/sim` driver tests | the unmodified driver against a C model of the IP that enforces the register map's rules | 28,319 checks pass |
| Driver dual build | `fir_driver.c` compiled unmodified for both the board and the simulation hook, under `c99`/`c11`/`c17` and two compilers, `-Werror` | 12 builds, all clean |
| Second build | all of the above under clang, `-Werror`, ASan and UBSan | clean |

What is *measured* here, as opposed to asserted, is narrow and worth stating
plainly: that a fresh clone reproduces the committed vectors bit for bit, and
that two independently written models in two languages plus a third reference
in Python agree on all 13 sets. No timing, no resource and no power number in
this repository is measured. The ones in `fir_engine_sketch.md` are labelled
as estimates and are still estimates.

## What this found

The sanitizer and second-compiler build was added while writing this section
and found nothing, which is a weak result worth reporting as weak: the C here
is small and index-heavy rather than pointer-heavy, so there was not much for
it to find. The checks that have actually caught mistakes in this repository
are the cross-checks, and they are listed in `docs/ai_use.md` section 3 with
the bugs each one caught -- including two the vectors caught in the models
themselves, and one in RTL that has since been removed from this repository.

## What the substitute does not cover

* Anything about the real device: timing closure, utilization, power.
* Anything about the hardware. The driver tests prove the driver obeys the
  register map as *written*; if the hardware disagrees with the document,
  every test here still passes.
* AXI protocol compliance in any formal sense. Week 3, with AMD's AXI
  Verification IP.
* The processor side: cache settings, the global timer, real bus latency.
  Every end-to-end timing number still needs the board.
* Steps 1 to 7 above. None of them is attempted; none of them is ticked.
