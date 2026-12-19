# results/ -- logs, reports and plots

Nothing here is written by hand, and nothing here is edited after the fact.

| Directory | Produced in | Contents |
|---|---|---|
| `day0/` | Week 1 | Console output and version strings for `docs/day0_check.md`. |
| `sim/` | Week 2 | Verilog simulation logs. **Not in this repository:** the testbenches are Member A's half (see the README's "Scope"), so the logs are committed with them. The software half's equivalent is the CI run of `sw/ref` and `sw/sim`, which is public and dated rather than a committed file. |
| `board/` | Week 3 | Serial console log of the 1000-block run, and the timing reports. |
| `timing/` | Week 4 | 100 repeats each of software, hardware compute and hardware end-to-end; the statistics script's output and the plots. |
| `utilization/` | Week 4 | Vivado utilization and power reports. |

A measurement that is not in a committed log did not happen.
