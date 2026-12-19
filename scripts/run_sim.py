#!/usr/bin/env python3
"""
Run the Verilog regression and write the logs to results/sim/.

    python scripts/run_sim.py                 # everything
    python scripts/run_sim.py --quick         # skip the 100 random blocks
    python scripts/run_sim.py --sim iverilog  # pick the simulator

Simulators:
  iverilog  -- the open-source one, used in CI and on machines without
               Vivado. This is the Day-0 simulation substitute: no board
               is involved.
  xsim      -- AMD's, for the Vivado flow in Week 3. Same testbenches, same
               vectors, same pass/fail lines.

Each testbench prints one line starting with PASS or FAIL, which is what
this script grades on; a testbench that hangs is caught by its own watchdog
and by the timeout here.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(ROOT, "build")
LOGS = os.path.join(ROOT, "results", "sim")

RTL = ["rtl/fir_bram.v", "rtl/fir_engine.v", "rtl/fir_axi_lite.v",
       "rtl/fir_accel_top.v"]

# Every vector set, in the order they are described in
# docs/kernel_definition.md section 5.
SETS = ["zeros", "impulse", "impulse_ramp", "delay15", "sat_pos_max",
        "sat_pos_safe", "sat_neg_min", "alt_max_min", "alt_cancel",
        "rounding_ties", "short_n1", "short_n17", "random_sim"]


def set_meta(name: str):
    with open(os.path.join(ROOT, "vectors", name, "meta.json"),
              encoding="utf-8") as f:
        m = json.load(f)
    return m["n_samples"], m["blocks"]


def run(argv, log_path, timeout=1800):
    """Run a command from the repository root, tee into a log, return output."""
    t0 = time.time()
    try:
        proc = subprocess.run(argv, cwd=ROOT, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, timeout=timeout)
        out = proc.stdout.decode("utf-8", "replace")
        rc = proc.returncode
    except subprocess.TimeoutExpired:
        out = f"TIMEOUT after {timeout}s\n"
        rc = 124
    out += f"\n[{time.time() - t0:.1f}s, exit {rc}]\n"
    os.makedirs(os.path.dirname(log_path), exist_ok=True)
    with open(log_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("$ " + " ".join(argv) + "\n")
        f.write(out)
    return rc, out


def compile_iverilog(name, sources, results):
    out_vvp = os.path.join(BUILD, name + ".vvp")
    argv = ["iverilog", "-g2012", "-Irtl", "-Itb", "-o", out_vvp] + sources
    rc, out = run(argv, os.path.join(LOGS, name + "_compile.log"))
    if rc != 0:
        print(f"  COMPILE FAILED: {name}")
        print("    " + "\n    ".join(out.strip().splitlines()[:25]))
        results.append((name + " (compile)", False))
        return None
    # iverilog warnings are worth seeing even when it succeeds
    warn = [l for l in out.splitlines() if "warning" in l.lower()]
    if warn:
        print(f"  {name}: {len(warn)} compiler warning(s), see the log")
    return out_vvp


def grade(label, out, results):
    passed = any(l.startswith("PASS") for l in out.splitlines())
    failed = any(l.startswith("FAIL") for l in out.splitlines())
    ok = passed and not failed
    results.append((label, ok))
    for line in out.splitlines():
        if line.startswith("PASS") or line.startswith("FAIL"):
            print("    " + line)
    if not passed and not failed:
        print(f"    {label}: no PASS or FAIL line -- the testbench did not "
              f"reach its summary")
    return ok


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sim", default="iverilog", choices=["iverilog", "xsim"])
    ap.add_argument("--quick", action="store_true",
                    help="skip random_sim, the 100-block set")
    ap.add_argument("--only", default=None, help="run one vector set only")
    args = ap.parse_args()

    if args.sim == "xsim":
        print("xsim support is the Week 3 Vivado flow; not wired up yet.")
        return 2

    if shutil.which("iverilog") is None or shutil.which("vvp") is None:
        print("iverilog / vvp not found.")
        print("  Ubuntu or WSL:  sudo apt install -y iverilog")
        print("  This is the only thing the Verilog regression needs; it does")
        print("  not need Vivado or a board.")
        return 2

    os.makedirs(BUILD, exist_ok=True)
    os.makedirs(LOGS, exist_ok=True)
    results = []

    sets = [args.only] if args.only else list(SETS)
    if args.quick and "random_sim" in sets:
        sets.remove("random_sim")

    # ---- 1. the engine on its own -------------------------------------
    print("engine testbench (tb_fir_engine)")
    vvp = compile_iverilog("tb_fir_engine",
                           ["rtl/fir_engine.v", "tb/tb_fir_engine.v"], results)
    if vvp:
        for name in sets:
            n, blocks = set_meta(name)
            rc, out = run(["vvp", vvp, f"+set=vectors/{name}",
                           f"+n={n}", f"+blocks={blocks}"],
                          os.path.join(LOGS, f"tb_fir_engine_{name}.log"))
            grade(f"engine/{name}", out, results)

    # ---- 2. the whole IP through AXI4-Lite -----------------------------
    print("full IP testbench (tb_fir_accel_top)")
    vvp = compile_iverilog("tb_fir_accel_top",
                           RTL + ["tb/tb_fir_accel_top.v"], results)
    if vvp:
        for name in sets:
            n, blocks = set_meta(name)
            rc, out = run(["vvp", vvp, f"+set=vectors/{name}",
                           f"+n={n}", f"+blocks={blocks}"],
                          os.path.join(LOGS, f"tb_fir_accel_top_{name}.log"))
            grade(f"top/{name}", out, results)

    # ---- 3. protocol and corner cases ----------------------------------
    print("protocol testbench (tb_fir_axi_proto)")
    vvp = compile_iverilog("tb_fir_axi_proto",
                           RTL + ["tb/tb_fir_axi_proto.v"], results)
    if vvp:
        rc, out = run(["vvp", vvp],
                      os.path.join(LOGS, "tb_fir_axi_proto.log"))
        grade("protocol", out, results)

    # ---- summary --------------------------------------------------------
    print()
    print("=" * 72)
    bad = [name for name, ok in results if not ok]
    for name, ok in results:
        print(f"  {name:<28} {'pass' if ok else 'FAIL'}")
    print("=" * 72)
    print(f"{len(results) - len(bad)}/{len(results)} passed; "
          f"logs in results/sim/")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
