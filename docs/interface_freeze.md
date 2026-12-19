# Interface freeze record -- v1.1

**Project:** T-1, Zynq FIR accelerator with a Vitis driver

This is the list of frozen files, with the SHA-256 of each. Both members sign this page; the hashes say precisely what they signed.

Hashes are taken over the file content with line endings normalised to LF, so
they are the same on Windows and on Linux. `.gitattributes` checks every text
file out as LF as well, so `sha256sum` agrees with the table below.

Regenerate or verify with:

```
python scripts/freeze_record.py           # write
python scripts/freeze_record.py --check   # verify (part of week1_check.py)
```

## What the freeze covers

* The kernel: data formats, the exact arithmetic, rounding, saturation, and
  the four clarifications C1 to C4 in `kernel_definition.md`.
* The register map: every offset, bit field, reset value and access rule, in
  three places that `scripts/check_register_map.py` keeps identical.
* The driver API: the function list and signatures the Vitis application and
  the simulation tests both call.
* The golden models and the test vectors they generate.

## What it does not cover

The RTL bodies, the driver implementation, the block design, the constraints
and everything measured later. Those change freely; the interface does not.

## Frozen files

| File | SHA-256 | What it fixes |
|---|---|---|
| `docs/kernel_definition.md` | `8afab6ca33ad8c543340f26fcd6673b9e7a4a4accf4627156a1badc2decc59ca` | Kernel definition and the four clarifications |
| `docs/register_map.md` | `d54802ad576b38211d84656daa159387c3d6b44c2b35924b7e834ad23cf8ed7e` | AXI4-Lite register map, normative |
| `rtl/fir_regs.vh` | `76a16562e73260df446223a1f3b962a9d701bcf817e6d09d71b9423700a5b484` | Register map, RTL view |
| `sw/driver/fir_regs.h` | `4822dd568c97f432c77240e25305cbee675e726c2e378dc63ae9e1218f8e76a8` | Register map, software view |
| `sw/driver/fir_driver.h` | `1d90a9e04376f9cb532a5a0d7450fa8adbef9160b2c439b03c6ed9dfb1d8df26` | Driver API |
| `scripts/golden_model.py` | `13dde17f2db4b0ab5a43f263600b77131e970c7481e231eacc8d566f6e89a694` | Python golden model |
| `sw/ref/fir_ref.h` | `dcf6159b60371d20208dd77fe115dda8f7c855390bd19b600d8580733183afde` | C golden model, interface |
| `sw/ref/fir_ref.c` | `53de6ca84ad276603c566b4f59daa6f8c69ca4e1e64ee30b14ac7da736eab61e` | C golden model |
| `sw/ref/prng.h` | `ba323e6ee2bd897c93fbf504162370d79cd844e8203fff67aa27a9de921dade2` | Shared PRNG, interface |
| `sw/ref/prng.c` | `33e8ab9410526a545d4e3644b9be094f584bc53ca29a85cd8995a403e1bc14ab` | Shared PRNG |
| `vectors/manifest.json` | `c323e7c0f842c3c6eb632173c5a1bb7d51411e566a2ae3e382b767f53e4e880f` | Hashes of every generated test vector |

## Version history

| Version | What changed | Why |
|---|---|---|
| 1.0 | First freeze: kernel definition with clarifications C1 to C4, the register map in three places, the driver API, the golden models and the vectors. | End of Week 1. |
| 1.1 | `sw/driver/fir_driver.h` gains an optional `FIR_MMIO_HOOK` compile-time indirection around the two register accessors. Nothing else changed: no offset, no bit field, no reset value, no function signature, and `fir_driver.c` is byte-identical between the host-test build and the board build. | The simulation driver tests need a model of the IP that reacts to a register write before the driver's next read. The first attempt modelled the window as shared memory with a background thread; it raced with the driver's first status read and returned the previous run's results. Routing the two accessors into a synchronous model removes the race, and lets the model enforce rules plain memory cannot, such as rejecting a configuration write while busy. |

## Reopening the freeze

1. Write the change and the reason in the change log of
   `docs/register_map.md` or `docs/kernel_definition.md`, with a new version
   number.
2. Update every copy: document, `rtl/fir_regs.vh`, `sw/driver/fir_regs.h`,
   the models, and regenerate `vectors/`.
3. Run `python scripts/week1_check.py`; it must pass before the change is
   pushed.
4. Regenerate this record and have both members sign it again.

A change that skips step 3 is the pitfall the brief warns about: a register
map that no longer matches the RTL or the driver, discovered during
integration.

## Sign-off

| Role | Name | Signature | Date |
|---|---|---|---|
| Member A, hardware | _______________ | _______________ | __________ |
| Member B, software | _______________ | _______________ | __________ |

Commit hash of the signed version: `________________`
