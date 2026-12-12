# T-1: Zynq FIR accelerator with a Vitis driver

A 16-tap fixed-point FIR filter in the programmable logic of a Zynq-7000,
driven from the ARM core over AXI4-Lite, with a Vitis driver and an honest
measurement of what the accelerator actually buys.

SSA IIT Bombay winter project T-1. Team of 2.

## One command

```
python scripts/week1_check.py
```

Standard-library Python 3.8+, no board, no Vivado, no numpy. It checks the
register map against both headers, regenerates and re-verifies every test
vector, verifies the interface freeze record, and builds and runs the C
golden model when a C compiler is present.

On plain Windows there is usually no C compiler, so the last step reports
*skipped* rather than pretending to pass. Either run the same command inside
WSL, or build just the C part there:

```
wsl -d Ubuntu -- bash -lc "cd '/mnt/d/SEM 5/WSS' && make -C sw/ref test"
```

Last full run: all five checks pass, 28291 Python checks and 56165 C checks,
gcc 15.2 with `-Wall -Wextra -Wconversion -pedantic` and no warnings.

## Status: end of Week 1 (interface freeze)

| Deliverable | State |
|---|---|
| Kernel definition, with the ambiguities resolved in writing | [`docs/kernel_definition.md`](docs/kernel_definition.md) -- complete, awaiting signatures |
| AXI4-Lite register map | [`docs/register_map.md`](docs/register_map.md) -- complete, awaiting signatures |
| Register map as RTL and C headers, machine-checked against the document | [`rtl/fir_regs.vh`](rtl/fir_regs.vh), [`sw/driver/fir_regs.h`](sw/driver/fir_regs.h) -- checked, passing |
| Driver API | [`sw/driver/fir_driver.h`](sw/driver/fir_driver.h) -- frozen; implementation is Week 2 |
| FIR engine sketch | [`docs/fir_engine_sketch.md`](docs/fir_engine_sketch.md) -- complete |
| Python golden model | [`scripts/golden_model.py`](scripts/golden_model.py) -- complete and exercised |
| C golden model and shared PRNG | [`sw/ref/`](sw/ref/) -- complete; compiles clean and passes 56165 checks |
| Test vectors | [`vectors/`](vectors/) -- 13 sets generated and verified, 28291 checks |
| Interface freeze record | [`docs/interface_freeze.md`](docs/interface_freeze.md) -- generated, awaiting signatures |
| Day-0 check | [`docs/day0_check.md`](docs/day0_check.md) -- **template only; needs the board** |
| RTL | [`rtl/`](rtl/) -- `fir_bram.v` complete; engine and slave are port-frozen sketches for Week 2 |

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
rtl/        fir_regs.vh (frozen), fir_bram.v (done), engine and slave sketches
tb/         testbenches (Week 2)
vectors/    generated test vectors, one directory per set, plus a C header
sw/driver/  register map and driver API headers (frozen), driver (Week 2)
sw/ref/     C golden model, shared PRNG, host self-test
scripts/    golden model, vector generator, the checkers
results/    logs, reports, plots (Weeks 1 to 4)
report/     the final three-page report (Week 4)
```

## Verification, Week 1

Three layers, so that a mistake has to be made the same way more than once to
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

## Honesty about what is not verified yet

* `rtl/fir_engine.v` and `rtl/fir_axi_lite.v` are sketches: ports and
  behaviour are frozen, the bodies are Week 2 and will not synthesise as they
  stand.
* `docs/day0_check.md` is an unfilled template. It needs the board, and the
  board has not been confirmed.
* Every number in `docs/fir_engine_sketch.md` is an estimate, labelled as
  one. Section 11 writes the Week 4 predictions down in advance, including
  the prediction that the end-to-end speed-up will be **below 1**, so that
  the measurements can contradict them.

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
| Week 1, days 3-5 | **Kernel definition, register map, engine sketch, golden model and vectors -- this commit.** Interface freeze; mentor checkpoint 1 |
| Week 2 | Engine and slave RTL with all vector sets passing in simulation; C reference, driver, simulation driver tests |
| Week 3 | Block design, constraints, bitstream, same driver on the board; 1000-block test; timing closure at 100 MHz |
| Week 4 | Measurements, resources and power; rebuild from a fresh clone; report and demo |
