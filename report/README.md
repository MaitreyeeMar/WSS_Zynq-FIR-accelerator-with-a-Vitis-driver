# report/ -- the final report (Week 4)

Three pages or fewer, following the outline in the project brief:

1. Kernel definition and architecture.
2. Register map and driver API.
3. Verification results, simulation and board.
4. Timing, resources, power.
5. Speed-up measurements, and the explanation of the gap between the
   compute-only and the end-to-end numbers.
6. What failed and what we learned; who did what.

The honest version of section 5 is the one that earns the marks: the
end-to-end speed-up is predicted to come out below 1 (see
`docs/fir_engine_sketch.md` section 11), and the report explains that with
the transaction count from `docs/register_map.md` section 4 -- 531 AXI4-Lite
transactions to move 512 bytes of payload.
