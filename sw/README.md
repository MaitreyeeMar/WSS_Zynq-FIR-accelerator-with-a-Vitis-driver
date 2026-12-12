# sw/ -- software

| Directory | Contents | Week |
|---|---|---|
| `driver/` | `fir_regs.h` (register map, software view) and `fir_driver.h` (API). Both frozen in Week 1. `fir_driver.c` is Week 2. | 1, 2 |
| `ref/` | The C golden model (`fir_ref.*`), the shared PRNG (`prng.*`) and the host self-test (`test_fir_ref.c`). | 1 |
| `app/` | The Vitis bare-metal application: vector runs, the 1000-block check, and the timing harness. | 2 to 4 |

## Running the C self-test on a host

```
make -C sw/ref test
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
