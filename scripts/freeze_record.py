#!/usr/bin/env python3
"""
Generate (or verify) docs/interface_freeze.md: the record of exactly which
bytes were frozen at the end of Week 1.

    python scripts/freeze_record.py           # write the record
    python scripts/freeze_record.py --check   # fail if it is stale

Signing a document is only meaningful if it is clear what was signed. The
hashes below pin the frozen files; if one of them changes, this record no
longer matches and the freeze has to be reopened deliberately, with a new
version row and both signatures, rather than by accident.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "interface_freeze.md")

FROZEN = [
    ("docs/kernel_definition.md", "Kernel definition and the four clarifications"),
    ("docs/register_map.md",      "AXI4-Lite register map, normative"),
    ("rtl/fir_regs.vh",           "Register map, RTL view"),
    ("sw/driver/fir_regs.h",      "Register map, software view"),
    ("sw/driver/fir_driver.h",    "Driver API"),
    ("scripts/golden_model.py",   "Python golden model"),
    ("sw/ref/fir_ref.h",          "C golden model, interface"),
    ("sw/ref/fir_ref.c",          "C golden model"),
    ("sw/ref/prng.h",             "Shared PRNG, interface"),
    ("sw/ref/prng.c",             "Shared PRNG"),
    ("vectors/manifest.json",     "Hashes of every generated test vector"),
]

VERSION = "1.1"

CHANGES = """
## Version history

| Version | What changed | Why |
|---|---|---|
| 1.0 | First freeze: kernel definition with clarifications C1 to C4, the register map in three places, the driver API, the golden models and the vectors. | End of Week 1. |
| 1.1 | `sw/driver/fir_driver.h` gains an optional `FIR_MMIO_HOOK` compile-time indirection around the two register accessors. Nothing else changed: no offset, no bit field, no reset value, no function signature, and `fir_driver.c` is byte-identical between the host-test build and the board build. | The simulation driver tests need a model of the IP that reacts to a register write before the driver's next read. The first attempt modelled the window as shared memory with a background thread; it raced with the driver's first status read and returned the previous run's results. Routing the two accessors into a synchronous model removes the race, and lets the model enforce rules plain memory cannot, such as rejecting a configuration write while busy. |
"""

HEADER = """# Interface freeze record -- v1.1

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
"""

FOOTER = """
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
"""


def sha256_lf(path: str) -> str:
    """SHA-256 of the file with line endings normalised to LF, so the record
    is the same on Windows and on Linux however the clone was checked out."""
    with open(path, "rb") as f:
        data = f.read()
    data = data.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
    return hashlib.sha256(data).hexdigest()


def build() -> str:
    rows = []
    for rel, what in FROZEN:
        digest = sha256_lf(os.path.join(ROOT, rel))
        rows.append(f"| `{rel}` | `{digest}` | {what} |")
    return HEADER + "\n".join(rows) + "\n" + CHANGES + FOOTER


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()

    text = build()
    if args.check:
        try:
            with open(OUT, "r", encoding="utf-8", newline="") as f:
                on_disk = f.read().replace("\r\n", "\n").replace("\r", "\n")
        except FileNotFoundError:
            print("docs/interface_freeze.md is missing; run "
                  "'python scripts/freeze_record.py'")
            return 1
        if on_disk != text:
            print("docs/interface_freeze.md is STALE: a frozen file changed.")
            print("Either revert the change or reopen the freeze deliberately")
            print("(see the end of that document), then regenerate it with")
            print("  python scripts/freeze_record.py")
            return 1
        print(f"interface freeze record up to date ({len(FROZEN)} files)")
        return 0

    with open(OUT, "w", encoding="utf-8", newline="") as f:
        f.write(text)
    print(f"wrote docs/interface_freeze.md ({len(FROZEN)} files)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
