# sw/ -- software

| Directory | Contents | Week |
|---|---|---|
| `driver/` | `fir_regs.h` (register map, software view) and `fir_driver.h` (API), both frozen in Week 1; `fir_driver.c`, the driver itself. | 1, 2 |
| `ref/` | The C golden model (`fir_ref.*`), the shared PRNG (`prng.*`), the hex vector reader (`vecio.*`) and the host self-test (`test_fir_ref.c`). | 1 |
| `sim/` | A C model of the IP (`fir_sim_dev.*`) and the tests that run the **unmodified** driver against it (`test_driver_sim.c`). | 2 |
| `app/` | The Vitis bare-metal application: vector runs, the 1000-block check, and the timing harness. Not started -- it needs Vitis and the exported hardware platform. | 3 to 4 |

## Running the tests on a host

```
make -C sw/ref test     # the C golden model against the committed vectors
make -C sw/sim test     # the unmodified driver against the C model of the IP
```

On Windows there is normally no `gcc`, so run it inside WSL instead (the
repository is reachable from there under `/mnt/<drive>`):

```
wsl -d Ubuntu -- bash -lc "cd '/mnt/d/SEM 5/WSS' && make -C sw/ref test"
```

If WSL is not installed: `wsl --install -d Ubuntu`, then
`sudo apt install build-essential`. MSYS2 or w64devkit work too; the code is
plain C99 and needs no libraries beyond the standard one. Vitis is not a
substitute here -- the self-test reads `vectors/` from a filesystem, which
the bare-metal target does not have, so the host build is the one that
proves the C model before it ever reaches the board.

It reads `vectors/` and checks the C reference against the golden outputs,
checks the fast (int32) reference against the normative one, and checks that
the C xorshift32 matches the stream pinned in `vectors/prng/`.

## Driver reuse

The acceptance criteria require the same driver source, unmodified, to pass
the simulation tests and run on the board. That is why `fir_driver.h` takes a
base address rather than reading a BSP constant, keeps `volatile` inside two
inline accessors, and depends on nothing but `<stdint.h>`.

It is checked rather than asserted. CI compiles `fir_driver.c` -- one file,
no `#ifdef` in the `.c` at all -- for both targets under three language
standards and two compilers with warnings as errors:

```
gcc -std=c99 -Wall -Wextra -Wconversion -pedantic -Werror -I sw/driver \
    -c sw/driver/fir_driver.c                      # the board build
gcc ... -DFIR_MMIO_HOOK -c sw/driver/fir_driver.c  # the simulation build
```

The only difference between the two is which definition of `fir_rd32` and
`fir_wr32` the header hands it: the memory-mapped inline accessors, or
external declarations that `sw/sim/fir_sim_dev.c` satisfies. The board build
is the default, so forgetting the macro gives real MMIO rather than a silent
simulation.
