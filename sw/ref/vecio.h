/*============================================================================
 * vecio.h -- read the generated test vectors from disk.
 *
 * Host-only helper, shared by sw/ref/test_fir_ref.c and
 * sw/sim/test_driver_sim.c. Not used on the board: the Vitis application
 * takes the same vectors from the generated header vectors/fir_vectors.h,
 * which needs no filesystem.
 *==========================================================================*/
#ifndef FIR_VECIO_H_
#define FIR_VECIO_H_

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Read a .hex file of 4-digit 16-bit two's complement values, one per line.
 * Returns the number of values read, -1 if the file cannot be opened, or
 * -2 on a parse error or overflow of `max`. */
long fir_read_hex16(const char *path, int16_t *dst, long max);

/* Read vectors/<name>/<file>.hex relative to the repository root. */
long fir_read_set_file(const char *root, const char *name, const char *file,
                       int16_t *dst, long max);

#ifdef __cplusplus
}
#endif

#endif /* FIR_VECIO_H_ */
