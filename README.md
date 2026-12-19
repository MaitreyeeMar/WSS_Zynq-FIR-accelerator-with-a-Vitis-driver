# T-1: Zynq FIR accelerator with a Vitis driver

A 16-tap fixed-point FIR filter in the programmable logic of a Zynq-7000,
driven from the ARM core over AXI4-Lite, with a Vitis driver and an honest
measurement of what the accelerator actually buys.

SSA IIT Bombay winter project T-1. Team of 2.

## Scope of this repository

This repository holds the **software half of the project, Member B's work**,
plus the interface documents both members own jointly. The hardware half --
the FIR engine RTL, the AXI4-Lite slave, the Verilog testbenches and their
simulation logs -- is **Member A's (Yugratna's) work and is committed by him
under his own account**, so that each half of the submission is visibly the
work of the member responsible for it.

What that means for reading this repository: every claim below is about
software, and the hardware claims that were briefly made here in an earlier
commit have been removed along with the files, rather than left standing
without their evidence. The frozen interface -- the register map as a Verilog
header in [`rtl/fir_regs.vh`](rtl/fir_regs.vh), the same map as a C header in
[`sw/driver/fir_regs.h`](sw/driver/fir_regs.h), and the engine sketch in
[`docs/fir_engine_sketch.md`](docs/fir_engine_sketch.md) -- stays here because
both members agreed and signed it; the Verilog header is the contract the
hardware must meet, not an implementation of it.

## Running everything

```
python scripts/week1_check.py     # register map, vectors, freeze record, C model
make -C sw/ref test               # the C golden model against the committed vectors
make -C sw/sim test               # the unmodified driver against a C model of the IP
```

No board, no Vivado, no numpy, no pip install. Python 3.8+ and the standard
library for the first; `gcc` or `clang` and `make` for the other two. All of
them run on every push, in
[`.github/workflows/ci.yml`](.github/workflows/ci.yml) -- twice, the second
time under clang with the address and undefined-behaviour sanitizers and
`-Werror` -- so the state of the repository is a dated public log rather than
a claim in this file. The same workflow also compiles `fir_driver.c`
unmodified for both the board and the simulation hook, under three language
standards and two compilers, which is the "same unmodified driver source"
acceptance criterion checked rather than asserted.

Last full run (CI 50454405822, 19 December 2026): **5/5 Week 1 checks, 28,291
vector checks, 56,165 C golden-model checks and 28,319 driver checks, all
passing**, plus 12 clean driver builds, under gcc 15.2 and clang 21.1 with
`-Wall -Wextra -Wconversion -pedantic -Werror` and no warnings, and a second
pass of both C suites under AddressSanitizer and UndefinedBehaviorSanitizer.

On plain Windows there is no C compiler, so the C steps report *skipped*
rather than pretending to pass. Run them inside WSL:

```
wsl -d Ubuntu -- bash -lc "cd '/mnt/d/SEM 5/WSS' && make -C sw/sim test"
```

## Status: end of Week 2

| Deliverable | Owner | Week | State |
|---|---|---|---|
| Kernel definition, with the ambiguities resolved in writing | both | 1 | [`docs/kernel_definition.md`](docs/kernel_definition.md) -- complete, **awaiting signatures** |
| AXI4-Lite register map | both | 1 | [`docs/register_map.md`](docs/register_map.md) -- complete, **awaiting signatures** |
| Register map as RTL and C headers, machine-checked against the document | both | 1 | [`rtl/fir_regs.vh`](rtl/fir_regs.vh), [`sw/driver/fir_regs.h`](sw/driver/fir_regs.h) -- passing |
| Interface freeze record (now v1.1) | both | 1 | [`docs/interface_freeze.md`](docs/interface_freeze.md) -- generated, **awaiting signatures** |
| FIR engine sketch, ports frozen | A | 1 | [`docs/fir_engine_sketch.md`](docs/fir_engine_sketch.md) -- complete |
| Test vectors | B | 1 | [`vectors/`](vectors/) -- 13 sets, 28291 checks |
| Python and C golden models | B | 1 | [`scripts/golden_model.py`](scripts/golden_model.py), [`sw/ref/`](sw/ref/) -- 56165 C checks pass |
| **C software reference** | B | 2 | [`sw/ref/fir_ref.c`](sw/ref/fir_ref.c) -- complete; compiled by two compilers, no warnings |
| **Driver** | B | 2 | [`sw/driver/fir_driver.c`](sw/driver/fir_driver.c) -- complete against the frozen API |
| **Simulation driver tests** | B | 2 | [`sw/sim/`](sw/sim/) -- the unmodified driver against a C model of the IP |
| FIR engine RTL, AXI4-Lite slave, testbenches, simulation logs | A | 2 | **not in this repository** -- see "Scope" above |
| Day-0 check | both | 1 | [`docs/day0_check.md`](docs/day0_check.md) -- software substitute done and logged; the board half still needs a board |
| Vitis application, block design, bitstream | A and B | 3 | not started; needs Vivado, Vitis and a board |
| Timing, resources, power, speed-up measurements | A and B | 4 | not started |

## The kernel

```
acc[i] = sum over k = 0..15 of h[k] * x[i-k]      x[m] = 0 for m < 0
y[i]   = sat16( ( acc[i] + 0x4000 ) >> 15 )
```

16-bit signed samples, Q1.15 coefficients, blocks of up to 256 samples, the
filter state cleared at the start of every block. The four places where that
wording admits two readings -- accumulator overflow, rounding direction,
coefficient gain, block boundaries -- are settled in
[`docs/kernel_definition.md`](docs/kernel_definition.md) section 3, because
the RTL, the C reference and the Python model have to agree bit for bit and
cannot each guess.

The one worth reading is C1: with maximum input and maximum coefficients the
exact sum is about 2^34, eight times larger than `INT32_MAX`, so "the sum is
held in 32 bits" cannot mean a register that wraps. It is read as *clamp, not
wrap* -- and that turns out to change no output at all, because any sum large
enough to reach the int32 boundary has already saturated the 16-bit output.

## Layout

```
docs/       kernel definition, register map, engine sketch, Day-0 log, freeze record
rtl/        fir_regs.vh -- the frozen register map as a Verilog header
vectors/    generated test vectors, one directory per set, plus a C header
sw/driver/  the driver: frozen headers (fir_regs.h, fir_driver.h) and fir_driver.c
sw/ref/     C golden model, shared PRNG, hex vector reader, host self-test
sw/sim/     C model of the IP, and the driver tests that run against it
scripts/    golden model, vector generator, the checkers
results/    logs, reports, plots (Weeks 1 to 4)
report/     the final three-page report (Week 4)
```

## How the driver is tested without hardware

The driver source that will run on the board is the source that is tested
here -- not a copy, not a rewrite. The single difference is a compile-time
hook. [`sw/driver/fir_driver.h`](sw/driver/fir_driver.h) defines the two
register accessors as inline memory-mapped loads and stores normally, and
leaves them as plain declarations when `FIR_MMIO_HOOK` is defined:

```c
#ifdef FIR_MMIO_HOOK
uint32_t fir_rd32(uintptr_t base, uint32_t offset);
void     fir_wr32(uintptr_t base, uint32_t offset, uint32_t value);
#else
static inline uint32_t fir_rd32(uintptr_t base, uint32_t offset)
{ return *(volatile uint32_t *)(base + offset); }
...
#endif
```

`sw/sim` compiles [`fir_driver.c`](sw/driver/fir_driver.c) with that macro and
links it against [`sw/sim/fir_sim_dev.c`](sw/sim/fir_sim_dev.c), a C model of
the IP that answers those two calls. The model is not a block of memory: it
enforces the register map's rules, so the tests can check behaviour that
memory could never show -- a write to a configuration register while the core
is busy is *rejected and sets the sticky error bit*, `START` while busy is
rejected, `N_SAMPLES` out of range is rejected, `OUT_BUF` reads sign-extend,
`CTRL` and `IN_BUF` read back zero, and `BUSY` stays set for a few polls so
that the driver's wait loop genuinely runs instead of finding `DONE` already
set on the first read.

This is the honest limit of it: the model implements the register map as
*written*, so these tests prove the driver obeys the contract, and prove
nothing about whether the hardware obeys it. That second half is Member A's
testbenches against the same vectors, and ultimately the board.

## Verification layers

Three, so that a mistake has to be made the same way more than once to
survive:

1. **The generator** writes `vectors/` from `scripts/golden_model.py`.
2. **`scripts/check_vectors.py`** reads the committed files back and
   recomputes every one of them with a *separately written* reference --
   zero-padded direct convolution and floor division, instead of a tap line
   and an arithmetic shift -- then checks analytic properties that use no
   model at all: the impulse response equals the coefficients exactly, the
   delay set really delays, the alternating set saturates in both directions,
   the cancelling set sits at exactly -8, ties round towards +infinity.
3. **`scripts/check_register_map.py`** parses the document, the Verilog
   header and the C header and compares all three, which is the acceptance
   criteria's table cross-check done by a program rather than by eye.

The C reference in `sw/ref` is then a fourth, independently written model in
a different language, and `sw/sim` checks the driver against the register map
rather than against memory.

## Honesty about what is not verified yet

* **Nothing has been synthesised, and the RTL is not here.** Utilization,
  timing closure and power are still the Week 1 estimates in
  `docs/fir_engine_sketch.md`, labelled as estimates.
* **Nothing has run on a board.** No board has been confirmed. The Day-0
  software substitute is done and logged, but every wall-clock number, the
  cache setting and the real AXI latency still need hardware.
* **The driver has never driven real hardware**, only a C model of the
  register map. If the hardware and the model disagree, these tests pass and
  the board fails; that is what Week 3 is for.
* **The Vitis application does not exist yet.** It needs Vitis and the
  exported hardware platform from Member A, neither of which we have. The
  driver it will call is finished and tested.
* The AXI protocol checking is done by **our own** code, not by AMD's AXI
  Verification IP, which has assertions ours does not. That run is Week 3.
* Section 11 of the engine sketch writes the Week 4 predictions down in
  advance, including the prediction that the end-to-end speed-up will be
  **below 1**, so that the measurements can contradict them.
* AI assistance is recorded in [`docs/ai_use.md`](docs/ai_use.md), including
  what it wrote and the limits of the checks.

## Division of work

| Member A, hardware | Member B, software |
|---|---|
| FIR engine RTL, AXI4-Lite slave, self-checking simulation, block design, constraints, bitstream, timing and utilization | Golden model and vector generator, C software reference, driver and Vitis application, timing harness and statistics |

Both members sign the kernel definition, the register map and the freeze
record, and both must be able to explain the whole project in the demo.

## Schedule

| When | What |
|---|---|
| Week 1, days 1-2 | Install, Day-0 check, AXI4-Lite reading |
| Week 1, days 3-5 | Kernel definition, register map, engine sketch, golden model and vectors. Interface freeze; mentor checkpoint 1 -- done |
| Week 2 | **Member B: C reference, driver, simulation driver tests -- done.** Member A: engine and slave RTL with all vector sets passing in simulation -- in his repository half |
| Week 3 | Block design, constraints, bitstream, Vitis application, same driver on the board; 1000-block test; timing closure at 100 MHz |
| Week 4 | Measurements, resources and power; rebuild from a fresh clone; report and demo |
