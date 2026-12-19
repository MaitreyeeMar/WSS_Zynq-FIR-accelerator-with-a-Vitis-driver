# FIR engine sketch (Member A, Week 1)

Design intent for the hardware, written in Week 1 before the RTL so that the
register map freeze was made with a real implementation in mind.

**Status.** This document is design intent only. The RTL it describes is
Member A's Week 2 deliverable and is committed in his half of the submission,
not here (see the README's "Scope"), so **every number in this document is an
estimate or a prediction** -- cycle counts included. Resource, timing and
power numbers additionally need Vivado, in Weeks 3 and 4. The ports and the
register map in sections 6 and 7 are frozen and are the part the hardware is
held to; `rtl/fir_regs.vh` in this repository is their machine-readable form.

Companion documents: [`kernel_definition.md`](kernel_definition.md) (what the
hardware must compute) and [`register_map.md`](register_map.md) (how software
reaches it).

---

## 1. Target and budget

| Item | Value | Note |
|---|---|---|
| Device | Zynq-7000, XC7Z010 or XC7Z020 | confirm in the Day-0 check |
| DSP slices available | 80 (XC7Z010) / 220 (XC7Z020) | 16 needed, so either is fine |
| Block RAM available | 60 x 18Kb / 280 x 18Kb | 2 needed |
| Clock | 100 MHz from `FCLK_CLK0` | one clock domain, no CDC |
| Reset | `s_axi_aresetn`, active low | asynchronous assert, synchronous release |

A 16-multiplier design fits comfortably on both parts, so the parallel
architecture below is the plan of record and the sequential fallback in
section 10 is kept only as a risk response.

## 2. Top level

```
                 AXI4-Lite (32-bit, 4 KB window)
                              |
          +-------------------v---------------------+
          |            fir_axi_lite                 |
          |  address decode, register file,         |
          |  buffer windows, handshakes             |
          +--+------------+----------------+--------+
             |            |                |
   CTRL/STATUS/N/      port A of         port A of
   COEF/CYCLE_CNT      IN_BUF (W)        OUT_BUF (R)
             |            |                |
             |    +-------v------+   +-----v--------+
             |    |   IN_BUF     |   |   OUT_BUF    |
             |    | 256 x 16 bit |   | 256 x 16 bit |
             |    | true dual pt |   | true dual pt |
             |    +-------+------+   +-----^--------+
             |            | port B              | port B
   start/busy/done/       | (read)              | (write)
   n_samples/coefs        |                     |
          +--v------------v---------------------+--+
          |              fir_engine                |
          |  tap line, 16 multipliers, 36-bit      |
          |  adder tree, clamp / round / saturate, |
          |  control FSM, cycle counter            |
          +----------------------------------------+
```

Both buffers are true dual-port block RAM: port A belongs to the AXI side,
port B to the engine. Software may not touch a buffer while `STATUS.busy` is
set (the slave ignores such accesses and sets `STATUS.error`), so the two
ports never contend for the same word.

## 3. Datapath

```
 in_data (16b)
     |
     v
 +---------+   tap[0..15], 16 x 16-bit shift register, cleared on start
 | tap line|---+----+----+-- ... --+
 +---------+   |    |    |         |
               v    v    v         v
 coef[k] --> [ x ][ x ][ x ] ... [ x ]     16 DSP48E1, 16x16 signed
               |    |    |         |        products p[k], 32-bit signed
               v    v    v         v        (|p| <= 2^30)
             +----------------------+
             |  registered adder    |  L1: 8 adders, 33-bit
             |  tree, 4 levels      |  L2: 4 adders, 34-bit
             |  36-bit at the root  |  L3: 2 adders, 35-bit
             +----------+-----------+  L4: 1 adder,  36-bit
                        |
                        v  acc, 36-bit signed, exact
              clamp to signed 32-bit        <- clarification C1
                        |
                        v
                   + 0x4000                 <- done in 36 bits, cannot wrap
                        |
                        v
               arithmetic >> 15
                        |
                        v
                  saturate to 16            <- clamp to -32768 .. 32767
                        |
                        v
                   out_data (16b)
```

Widths follow from the kernel: each product is at most 2^30 in magnitude
(32768 x 32768), so sixteen of them reach 2^34 and the root of the tree needs
36 bits including the sign. That is exactly `FIR_ACC_WIDTH` in
`rtl/fir_regs.vh`, and it is why the hardware never has to wrap: the clamp to
32 bits happens once, on an exact sum.

`tap[k]` holds `x[n-k]`, and `coef[k]` is `COEF[k]`, so tap *k* meets
coefficient *k*: no reversal anywhere. The `impulse_ramp` vector exists to
catch this if it is got wrong.

## 4. Pipeline

| Stage | What happens | Register |
|---|---|---|
| S0 | engine drives `in_addr` for sample *i* | address register |
| S1 | block RAM returns `in_data` (one-cycle latency) | BRAM output register |
| S2 | tap line shifts, the new sample enters `tap[0]` | tap line |
| S3 | 16 multiplies | DSP `M` register |
| S4..S7 | adder tree levels 1 to 4 | one register per level |
| S8 | clamp, round, shift, saturate | output register |
| S9 | write `out_data` to `OUT_BUF` port B | BRAM write |

Latency L = 9 cycles from issuing an address to the output word landing.
Throughput is one sample per clock: the tap line advances every cycle.

Cycles for a block of *n* samples:

```
cycles  =  n  +  10      (n in RUN, 9 draining the pipeline, 1 in FINISH)
        =  266           for a full 256-sample block
```

At 100 MHz that would be **2.66 us** of compute. This is still a *prediction*
in this document, not a measurement: the implementation and its simulation
logs are Member A's half and are not in this repository, so nothing here
entitles us to quote a measured `CYCLE_CNT`. The number to compare against is
whatever Member A's testbenches report; if his engine spends a handshake
cycle this sketch does not, the count will differ by one or two and the
sketch is what was wrong.

## 5. Control FSM

| State | Meaning | Leaves when | Next |
|---|---|---|---|
| `IDLE` | waiting; `busy = 0` | `start` pulse and `1 <= N_SAMPLES <= 256` | `RUN` |
| `RUN` | issuing addresses 0..n-1, one per cycle | the last address has been issued | `DRAIN` |
| `DRAIN` | no new addresses; the pipeline empties | L cycles have passed | `FINISH` |
| `FINISH` | last word written to `OUT_BUF` | always, after one cycle | `IDLE` |

On entering `RUN`: the tap line is cleared (clarification C4), `CYCLE_CNT` is
cleared, `DONE` is cleared, `busy` is raised.
On `FINISH`: `busy` falls, `DONE` rises, `CYCLE_CNT` freezes.
A `start` while `busy` does not disturb the run; it only sets `STATUS.error`.
`SOFT_RESET` returns to `IDLE` from any state.

Note that `RUN` and `DRAIN` are a counter and a comparison, not a stall
mechanism: there is no back-pressure anywhere in the engine, which is what
keeps the cycle count predictable.

## 6. AXI4-Lite slave

Five independent channels, one outstanding transaction in each direction.

Write path:

```
AW/W accepted together -> decode address -> update register or buffer word
                       -> BVALID with OKAY
```

Read path, with the pitfall the brief warns about:

```
AR accepted -> register the address
            -> if it addresses a buffer: wait one cycle for block RAM
            -> drive RDATA, raise RVALID, wait for RREADY
```

The one-cycle wait is a state, not an assumption. Returning `RDATA` in the
same cycle as a buffer read address is the classic way to get every output
word shifted by one, so the read FSM holds `RVALID` low until the block RAM
data is actually valid. Scalar registers could answer sooner but take the
same path, so there is one timing behaviour to verify rather than two.

Rules the slave enforces, all from `register_map.md` section 3:

* every address in the 4 KB window answers `OKAY`, so a stray access can never
  hang the processor;
* reserved offsets read 0 and ignore writes;
* `WSTRB` is ignored, the full 32-bit word is written;
* writes to `N_SAMPLES`, `COEF` or `IN_BUF` while busy are ignored and set
  `STATUS.error`;
* `STATUS` and `CYCLE_CNT` are readable at any time, including while busy.

`AWREADY`/`WREADY`/`ARREADY` are only asserted when the slave can complete the
access, and `VALID` is never made to depend combinatorially on `READY`. Before
the board, the slave is driven by AMD's AXI Verification IP in simulation, so
a handshake bug shows up as a failing testbench and not as a hung processor.

## 7. Module list

The implementation of the first four is Member A's deliverable and is not in
this repository; only the shared header is, because it is part of the frozen
interface. The file names are the ones the sketch assumes, so that the
freeze record and this document still describe the same thing.

| Module | File | Contents | Here? |
|---|---|---|---|
| `fir_accel_top` | `rtl/fir_accel_top.v` | the IP: slave + buffers + engine | no, Member A |
| `fir_axi_lite` | `rtl/fir_axi_lite.v` | channels, decode, register file | no, Member A |
| `fir_engine` | `rtl/fir_engine.v` | tap line, multipliers, tree, FSM | no, Member A |
| `fir_bram` | `rtl/fir_bram.v` | inferred true dual-port 256 x 16 RAM | no, Member A |
| (shared) | `rtl/fir_regs.vh` | offsets, bit positions, kernel constants | **yes, frozen** |

Coefficients cross from the slave to the engine as one flattened
`16 x 16 = 256`-bit bus, which keeps the port list Verilog-2001 clean and
avoids a second clock-domain-free handshake; they are only read while the
engine is idle.

## 8. Estimated resources

Estimates for the plan of record, to be replaced by the Vivado utilization
report in Week 4:

| Resource | Estimate | Where it goes |
|---|---|---|
| DSP48E1 | 16 | one per tap |
| BRAM18 | 2 | `IN_BUF`, `OUT_BUF` (4096 bits each, one 18Kb block each) |
| LUT | 800 to 1200 | 15 tree adders (~540), AXI slave and decode (~300), FSM and counters (~100) |
| FF | 1000 to 1500 | tap line (256), tree pipeline (~550), registers and counters (~200) |
| Estimated power | well under 1 W of PL dynamic power at 100 MHz | report the Vivado number, not this guess |

## 9. Timing closure plan (100 MHz)

10 ns is a loose target for this datapath. The likely critical paths are the
36-bit root adder of the tree and the read-data multiplexer across the whole
4 KB window. Both are registered at their ends, so the plan is simply:

1. one pipeline register per tree level from the start, rather than adding
   them after a failing run;
2. let Vivado infer the DSP `M` register (do not write `(a*b)+c` in one
   combinational expression);
3. register the AXI read data path once before `RDATA`;
4. constrain only what exists: a single `create_clock` on the PS clock, and
   `check_timing` must report no unconstrained paths.

If the root adder ever becomes the critical path, the fallback is the DSP48E1
`PCOUT -> PCIN` cascade (a systolic chain of 16 DSPs, no fabric adder tree),
which trades a few cycles of latency for a path that never leaves the DSP
column.

## 10. Fallback: fewer multipliers

Only if the device turns out to be short of DSP slices. With *m* multipliers
the engine takes `ceil(16/m)` cycles per output:

| m | Cycles per block (n = 256) | At 100 MHz | Compute speed-up vs an estimated 10 us of software |
|---|---|---|---|
| 16 | ~267 | 2.7 us | ~4x |
| 8 | ~525 | 5.3 us | ~2x |
| 4 | ~1040 | 10.4 us | ~1x |
| 1 | ~4110 | 41 us | below 1 |

The acceptance criterion is a compute speed-up of at least 3, so anything
below 8 multipliers fails it. This is the real reason the parallel design is
the plan of record, and it is worth saying out loud now rather than
discovering it in Week 4.

## 11. Predictions to be tested in Week 4

Written down now so that the measurements can contradict them.

| Quantity | Prediction | Basis |
|---|---|---|
| Hardware compute | ~267 cycles, 2.67 us | section 4, n + 10 cycles plus one handshake. To be confirmed against Member A's `CYCLE_CNT`. |
| Software reference | 8 to 15 us per block | 4096 multiply-accumulates on a 650-667 MHz Cortex-A9, caches on |
| Compute-only speed-up | 3x to 6x | the two above |
| End-to-end speed-up | **below 1** | 531 AXI4-Lite transactions move 512 payload bytes; the 256 output reads are non-posted and each stalls the processor |

The last line is the point of the exercise. If the end-to-end measurement
comes out above 1 it is the measurement that should be doubted first.

## 12. Open questions for the Week 2 kick-off

1. Which board, and is `FCLK_CLK0` left at 100 MHz? (Day-0 check.)
2. Infer the block RAM from an array, or instantiate `xpm_memory_tdpram`?
   Inference first; instantiate only if inference fails.
3. Does `CYCLE_CNT` count from the accepted start or from the first address?
   Decision: from the accepted start, so it includes the start handshake and
   matches what the driver can observe.
4. Stretch goal interrupt: wire the `IRQ_*` registers in Week 4 only if the
   core measurements are complete.
