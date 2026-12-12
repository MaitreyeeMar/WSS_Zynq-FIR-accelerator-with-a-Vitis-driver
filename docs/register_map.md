# AXI4-Lite register map -- interface freeze v1.0

**Project:** T-1, Zynq FIR accelerator with a Vitis driver
**Status:** frozen at the end of Week 1. After the freeze, any change needs a
new version number, a new row in the change log, and both signatures again.

This document is normative. `rtl/fir_regs.vh` and `sw/driver/fir_regs.h` are
the machine-readable copies of the symbol table below, and
`scripts/check_register_map.py` fails if any of the three disagree on an
offset, a word count or a reset value.

---

## 1. Slave window

| Property | Value |
|---|---|
| Interface | AXI4-Lite slave, 32-bit data, 12-bit address (4 KB window) |
| Clock | single clock, `s_axi_aclk`, target 100 MHz |
| Reset | `s_axi_aresetn`, active low, asynchronous assert / synchronous release |
| Base address | assigned by the Vivado address editor (typically `0x43C0_0000`); software only ever sees a base pointer |
| Endianness | little endian, all accesses are naturally aligned 32-bit words |

## 2. Register map

| Offset | Name | Access | Meaning |
|---|---|---|---|
| `0x000` | `CTRL` | W | bit 0 start (self-clearing), bit 1 soft reset (self-clearing), bit 2 clear error (self-clearing) |
| `0x004` | `STATUS` | R | bit 0 busy, bit 1 done (cleared by the next start), bit 2 error (sticky) |
| `0x008` | `N_SAMPLES` | RW | samples in the block, 1 to 256, default 256 |
| `0x00C` | `ID` | R | constant `0x46495231` = ASCII `"FIR1"`, identifies the IP and its version |
| `0x010`-`0x04C` | `COEF[0..15]` | RW | one coefficient per 32-bit word, low 16 bits used, sign-extended on read |
| `0x050` | `CYCLE_CNT` | R | clock cycles of the most recent run (see 2.5) |
| `0x054` | `IRQ_EN` | RW | reserved for the stretch goal; reads 0 and ignores writes in v1.0 |
| `0x058` | `IRQ_STATUS` | R | reserved for the stretch goal; reads 0 and ignores writes in v1.0 |
| `0x05C`-`0x3FC` | reserved | - | reads 0, writes ignored |
| `0x400`-`0x7FC` | `IN_BUF[0..255]` | W | one input sample per word, low 16 bits used |
| `0x800`-`0xBFC` | `OUT_BUF[0..255]` | R | one output sample per word, sign-extended to 32 bits |
| `0xC00`-`0xFFC` | reserved | - | reads 0, writes ignored |

Two rows are additions to the map printed in the project brief, and both were
agreed before any RTL was written:

* `CYCLE_CNT` at `0x050`. The brief's measurement table requires "a counter in
  the IP, readable by software"; the brief's map has nowhere to read it.
* `IRQ_EN` / `IRQ_STATUS` at `0x054` / `0x058`. Reserved now, unimplemented in
  v1.0, so that the optional completion interrupt does not force a map change
  after integration starts. Reading them in v1.0 returns 0.

### 2.1 `CTRL` (`0x000`, write)

| Bits | Name | Behaviour |
|---|---|---|
| 0 | `START` | Begins a run if the IP is idle. Ignored if busy, and then sets `STATUS.error`. Self-clearing: the register always reads 0. |
| 1 | `SOFT_RESET` | Aborts any run, clears the tap line, `STATUS`, `CYCLE_CNT` and all coefficients, and restores `N_SAMPLES` to 256. Buffer contents are left as they were. Self-clearing. |
| 2 | `CLR_ERR` | Clears `STATUS.error`. Self-clearing. |
| 31:3 | reserved | Written values ignored. |

If several bits are written in the same word, they take effect in the order
soft reset, clear error, start.

### 2.2 `STATUS` (`0x004`, read)

| Bits | Name | Behaviour |
|---|---|---|
| 0 | `BUSY` | 1 from the cycle a start is accepted until the last output word has been written to `OUT_BUF`. |
| 1 | `DONE` | Set when a run finishes. Cleared by the next accepted start and by soft reset. Not cleared by reading `STATUS`. |
| 2 | `ERROR` | Sticky protocol error. Set by: a start while busy; a write to `N_SAMPLES`, `COEF[k]` or `IN_BUF[i]` while busy; a write of 0 or of a value above 256 to `N_SAMPLES`. Cleared only by `CTRL.CLR_ERR` or soft reset. |
| 31:3 | reserved | Read 0. |

The brief defines bit 2 as "start while busy". v1.0 widens it to any
configuration write that the IP had to ignore, so that a driver bug cannot
pass silently. This is a superset: every condition the brief names still sets
the bit.

### 2.3 `N_SAMPLES` (`0x008`, read/write)

Block length *n*, 1 to 256. Writes while busy, and writes outside the range,
are ignored and set `STATUS.error`; the previous value is kept. For *n* < 256
the driver writes only `IN_BUF[0..n-1]` and reads only `OUT_BUF[0..n-1]`; the
rest of both buffers keeps whatever it held.

### 2.4 `COEF[k]` (`0x010` + 4k, read/write)

`COEF[k]` holds *h*[*k*], the coefficient that multiplies *x*[*n*-*k*]. The low
16 bits are used; the upper 16 are ignored on write and are the sign extension
of bit 15 on read. Reset value 0 for all 16.

### 2.5 `CYCLE_CNT` (`0x050`, read)

Free-running count of `s_axi_aclk` cycles, cleared when a start is accepted and
frozen when `BUSY` falls. While busy it reads the running count; after `DONE`
it reads the length of the last run, which is the hardware compute time in
cycles. Saturates at `0xFFFFFFFF` rather than wrapping. This is the number the
Week 4 compute-time measurement divides by the clock frequency.

### 2.6 `IN_BUF[i]` (`0x400` + 4i, write) and `OUT_BUF[i]` (`0x800` + 4i, read)

`IN_BUF` is write only: reads return 0. `OUT_BUF` is read only: writes are
ignored. Both windows are block RAM and are **not** cleared by reset or by
soft reset, so software must write all *n* input words before every run.
`OUT_BUF[i]` reads as the 16-bit output sample sign-extended to 32 bits.

Accesses to either window while `BUSY` is set are ignored (writes also set
`STATUS.error`), because the engine owns the second port of both buffers for
the duration of a run.

## 3. Access rules that both sides implement

1. **Full-word accesses only.** The IP ignores `WSTRB` and always writes the
   whole 32-bit word. The driver only ever issues aligned 32-bit accesses with
   `WSTRB = 0xF`. Byte and half-word writes are not supported and are not
   tested. (This is the "write strobes" pitfall in the brief, settled in
   writing before the RTL exists.)
2. **Never `DECERR`.** Every address inside the 4 KB window answers `OKAY`.
   Reserved offsets read 0 and ignore writes, so a stray access cannot hang
   the processor.
3. **One outstanding transaction.** The slave accepts one read and one write at
   a time, as AXI4-Lite allows; `AWREADY`/`WREADY` and `ARREADY` are asserted
   only when the slave can complete the access.
4. **Read latency.** Buffer reads come from block RAM and arrive one cycle
   after the address is registered, so the read channel holds `RVALID` low for
   that cycle instead of returning stale data. Scalar register reads answer in
   the same cycle but use the identical handshake path.
5. **No access while busy**, except `STATUS` and `CYCLE_CNT`, which are
   readable at any time.

## 4. Expected software sequence

```
fir_init:        write CTRL.SOFT_RESET, read ID, compare with 0x46495231
fir_set_coefs:   write COEF[0..15]
fir_load:        write N_SAMPLES, then IN_BUF[0..n-1]
fir_start:       write CTRL.START
fir_is_done:     read STATUS, test DONE
fir_read:        read OUT_BUF[0..n-1], sign-extend
```

AXI4-Lite transactions for one 256-sample `fir_run`: 16 coefficient writes,
1 `N_SAMPLES` write, 256 input writes, 1 start write, at least 1 status read,
256 output reads. 531 transactions to move 512 payload bytes. That count is the
explanation the Week 4 report owes for the gap between the compute-only and
the end-to-end speed-up.

## 5. Machine-checked symbol table

`scripts/check_register_map.py` parses the rows below and compares them with
`rtl/fir_regs.vh` and `sw/driver/fir_regs.h`. Symbol `FIR_X` corresponds to
`FIR_X_OFFSET`, `FIR_X_WORDS` and `FIR_X_RESET` in both headers; a reset of
`undefined` means neither header may define `FIR_X_RESET`.

| Symbol | Offset | Words | Access | Reset |
|---|---|---|---|---|
| `FIR_CTRL` | `0x000` | 1 | W | `0x00000000` |
| `FIR_STATUS` | `0x004` | 1 | R | `0x00000000` |
| `FIR_N_SAMPLES` | `0x008` | 1 | RW | `0x00000100` |
| `FIR_ID` | `0x00C` | 1 | R | `0x46495231` |
| `FIR_COEF` | `0x010` | 16 | RW | `0x00000000` |
| `FIR_CYCLE_CNT` | `0x050` | 1 | R | `0x00000000` |
| `FIR_IRQ_EN` | `0x054` | 1 | RW | `0x00000000` |
| `FIR_IRQ_STATUS` | `0x058` | 1 | R | `0x00000000` |
| `FIR_IN_BUF` | `0x400` | 256 | W | undefined |
| `FIR_OUT_BUF` | `0x800` | 256 | R | undefined |

## 6. Change log

| Version | Date | Change | Signed |
|---|---|---|---|
| 1.0 | (fill in at the freeze meeting) | First frozen map: brief's map plus `CYCLE_CNT` and the reserved interrupt registers. | see below |

## 7. Sign-off

Both members sign that this document, `rtl/fir_regs.vh` and
`sw/driver/fir_regs.h` describe the same interface, and that no offset, bit
field or reset value changes without a new version row above.

| Role | Name | Signature | Date |
|---|---|---|---|
| Member A, hardware | _______________ | _______________ | __________ |
| Member B, software | _______________ | _______________ | __________ |

Record the commit hash of the signed version here: `________________`
