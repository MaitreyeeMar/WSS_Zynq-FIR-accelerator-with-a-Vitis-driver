#!/usr/bin/env python3
"""
Cross-check the three copies of the frozen register map:

    docs/register_map.md   section 5, the machine-checked symbol table
    rtl/fir_regs.vh        `define FIR_<SYM>_OFFSET / _WORDS / _RESET
    sw/driver/fir_regs.h   #define  FIR_<SYM>_OFFSET / _WORDS / _RESET

Exit status 0 when all three agree on every symbol, offset, word count and
reset value; 1 otherwise, with the mismatches listed. This is the "table
cross-check" of the acceptance criteria, run by scripts/week1_check.py.
"""

from __future__ import annotations

import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MD = os.path.join(ROOT, "docs", "register_map.md")
VH = os.path.join(ROOT, "rtl", "fir_regs.vh")
H = os.path.join(ROOT, "sw", "driver", "fir_regs.h")

UNDEF = "undefined"


def read(path: str) -> str:
    with open(path, "r", encoding="utf-8") as f:
        return f.read()


def norm_num(text: str):
    """'0x010', '12'h010', '0x00000100u', '16' -> int, or None."""
    t = text.strip().strip("`").strip()
    if t.lower() == UNDEF:
        return UNDEF
    t = re.sub(r"\s+", "", t)
    m = re.fullmatch(r"(?:\d+)'[hH]([0-9a-fA-F_]+)", t)        # 12'h010
    if m:
        return int(m.group(1).replace("_", ""), 16)
    m = re.fullmatch(r"(?:\d+)'[dD](\d+)", t)
    if m:
        return int(m.group(1))
    t = re.sub(r"[uU][lL]*$", "", t)                           # 0x100u
    if t.lower().startswith("0x"):
        return int(t, 16)
    if re.fullmatch(r"-?\d+", t):
        return int(t)
    return None


def parse_markdown():
    """Section 5 table -> {symbol: {offset, words, access, reset}}"""
    text = read(MD)
    start = text.find("## 5.")
    if start < 0:
        raise SystemExit("docs/register_map.md: section 5 not found")
    end = text.find("\n## ", start + 1)
    table = text[start:end if end > 0 else len(text)]

    out = {}
    row = re.compile(r"^\|\s*`(FIR_[A-Z0-9_]+)`\s*\|(.+)\|\s*$", re.M)
    for m in row.finditer(table):
        sym = m.group(1)
        cells = [c.strip() for c in m.group(2).split("|")]
        if len(cells) < 4:
            raise SystemExit(f"{sym}: expected 4 columns after the symbol")
        offset, words, access, reset = cells[:4]
        out[sym] = {
            "offset": norm_num(offset),
            "words": norm_num(words),
            "access": access.strip("`"),
            "reset": norm_num(reset),
        }
    if not out:
        raise SystemExit("docs/register_map.md: section 5 table is empty")
    return out


def parse_defines(path: str, pattern: str):
    """Collect FIR_<SYM>_<FIELD> defines into {symbol: {field: value}}."""
    text = read(path)
    out: dict = {}
    for m in re.finditer(pattern, text, re.M):
        name, value = m.group(1), m.group(2)
        fm = re.fullmatch(r"(FIR_[A-Z0-9_]+?)_(OFFSET|WORDS|RESET)", name)
        if not fm:
            continue
        sym, field = fm.group(1), fm.group(2).lower()
        val = norm_num(value)
        if val is None:
            raise SystemExit(f"{path}: cannot parse value of {name}: {value!r}")
        out.setdefault(sym, {})[field] = val
    return out


def parse_verilog():
    return parse_defines(VH, r"^\s*`define\s+(FIR_[A-Z0-9_]+)\s+([^/\n]+?)\s*(?://.*)?$")


def parse_c():
    return parse_defines(H, r"^\s*#define\s+(FIR_[A-Z0-9_]+)\s+([^/\n]+?)\s*(?:/\*.*)?$")


def main() -> int:
    md = parse_markdown()
    vh = parse_verilog()
    ch = parse_c()

    problems = []

    for name, table in (("rtl/fir_regs.vh", vh), ("sw/driver/fir_regs.h", ch)):
        extra = set(table) - set(md)
        missing = set(md) - set(table)
        for sym in sorted(extra):
            problems.append(f"{name}: defines {sym}_* but the document has no such symbol")
        for sym in sorted(missing):
            problems.append(f"{name}: no defines for {sym}, which the document lists")

    for sym in sorted(md):
        doc = md[sym]
        for field in ("offset", "words", "reset"):
            want = doc[field]
            for name, table in (("rtl/fir_regs.vh", vh), ("sw/driver/fir_regs.h", ch)):
                if sym not in table:
                    continue
                got = table[sym].get(field)
                if want == UNDEF:
                    if got is not None:
                        problems.append(
                            f"{sym}.{field}: document says undefined, {name} defines "
                            f"{sym}_{field.upper()} = {got:#x}")
                elif got is None:
                    problems.append(f"{sym}.{field}: {name} is missing {sym}_{field.upper()}")
                elif got != want:
                    problems.append(
                        f"{sym}.{field}: document {want:#x} vs {name} {got:#x}")

    # Derived consistency: windows must not overlap.
    spans = []
    for sym, d in md.items():
        if d["offset"] == UNDEF:
            continue
        spans.append((d["offset"], d["offset"] + 4 * d["words"], sym))
    spans.sort()
    for (lo1, hi1, s1), (lo2, hi2, s2) in zip(spans, spans[1:]):
        if hi1 > lo2:
            problems.append(f"{s1} [{lo1:#05x},{hi1:#05x}) overlaps {s2} [{lo2:#05x},{hi2:#05x})")
    if spans and spans[-1][1] > (1 << 12):
        problems.append(f"{spans[-1][2]} runs past the 4 KB window")

    if problems:
        print("REGISTER MAP MISMATCH")
        for p in problems:
            print("  " + p)
        return 1

    print(f"register map OK: {len(md)} symbols agree across "
          f"docs/register_map.md, rtl/fir_regs.vh and sw/driver/fir_regs.h")
    for sym in sorted(md, key=lambda s: md[s]["offset"]):
        d = md[sym]
        reset = "undefined" if d["reset"] == UNDEF else f"{d['reset']:#010x}"
        print(f"    {d['offset']:#05x}  {sym:<18} {d['words']:>3} word(s)  "
              f"{d['access']:<2}  reset {reset}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
