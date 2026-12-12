# Day-0 check log (Week 1, days 1 to 2)

Both members do this independently on their own machine; tool installs fail
in different ways on different machines, and the point is to find that out in
week 1 rather than in week 3. **If a step fails, tell the mentor the same
day.**

Fill in the status and the evidence column as you go, commit this file, and
do not mark a row done without the evidence named.

**Status of this log: not started.** Nothing below has been run yet; this is
the template, committed so that the two logs have the same shape.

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
