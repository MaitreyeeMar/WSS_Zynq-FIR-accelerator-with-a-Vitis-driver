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

It reads `vectors/` and checks the C reference against the golden outputs,
checks the fast (int32) reference against the normative one, and checks that
the C xorshift32 matches the stream pinned in `vectors/prng/`.

## Driver reuse

The acceptance criteria require the same driver source, unmodified, to pass
the simulation tests and run on the board. That is why `fir_driver.h` takes a
base address rather than reading a BSP constant, keeps `volatile` inside two
inline accessors, and depends on nothing but `<stdint.h>`.
