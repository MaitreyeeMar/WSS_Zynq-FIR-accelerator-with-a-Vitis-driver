#!/usr/bin/env python3
"""
Run every Week 1 check that does not need a board or Vivado.

    python scripts/week1_check.py

  1. register map: document, RTL header and driver header agree
  2. vectors/ is exactly what the generator produces
  3. every committed vector recomputed by an independent reference, plus
     analytic properties and the manifest hashes
  4. the interface freeze record still matches the frozen files
  5. the C golden model and PRNG, if a C compiler is available

Step 5 is skipped with a loud note when there is no compiler on the machine,
because a skipped check is not a passing one.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PY = sys.executable or "python"


def run(title: str, argv, cwd: str = ROOT):
    print("=" * 72)
    print(title)
    print("=" * 72)
    sys.stdout.flush()          # keep the child's output under its own heading
    try:
        proc = subprocess.run(argv, cwd=cwd)
    except OSError as exc:
        print(f"  could not run {argv[0]}: {exc}")
        return False
    print()
    return proc.returncode == 0


def main() -> int:
    results = []

    results.append(("register map cross-check",
                    run("1/5  register map: document vs RTL vs driver",
                        [PY, os.path.join("scripts", "check_register_map.py")])))

    results.append(("vectors up to date",
                    run("2/5  vectors/ matches the generator",
                        [PY, os.path.join("scripts", "gen_vectors.py"), "--check"])))

    results.append(("vectors verified",
                    run("3/5  vectors verified independently",
                        [PY, os.path.join("scripts", "check_vectors.py")])))

    results.append(("interface freeze record",
                    run("4/5  interface freeze record",
                        [PY, os.path.join("scripts", "freeze_record.py"), "--check"])))

    cc = os.environ.get("CC") or shutil.which("gcc") or shutil.which("clang")
    make = shutil.which("make") or shutil.which("mingw32-make")
    if cc and make:
        ok = run("5/5  C golden model and PRNG",
                 [make, "-C", os.path.join("sw", "ref"), "test", f"CC={cc}"])
        results.append(("C golden model", ok))
    else:
        print("=" * 72)
        print("5/5  C golden model and PRNG")
        print("=" * 72)
        missing = "a C compiler" if not cc else "make"
        print(f"  SKIPPED: {missing} is not on this machine.")
        print("  Run 'make -C sw/ref test' wherever gcc is available, or build")
        print("  sw/ref/*.c in Vitis. Until then the C reference is reviewed")
        print("  but unexecuted, and this script does not claim otherwise.")
        print()
        results.append(("C golden model", None))

    print("=" * 72)
    print("summary")
    print("=" * 72)
    failed = 0
    for name, ok in results:
        mark = {True: "pass", False: "FAIL", None: "skipped"}[ok]
        print(f"  {name:<28} {mark}")
        if ok is False:
            failed += 1
    print()
    if failed:
        print(f"{failed} check(s) failed")
        return 1
    if any(ok is None for _n, ok in results):
        print("all executed checks passed, with skips noted above")
    else:
        print("all checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
