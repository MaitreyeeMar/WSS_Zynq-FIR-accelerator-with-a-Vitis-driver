# Simulation driver tests: the unmodified driver against the C model of the IP.
#   make        -- build
#   make test   -- build and run against ../../vectors
#
# FIR_MMIO_HOOK is the only thing that differs from the board build: it makes
# the driver's two register accessors resolve to the model in fir_sim_dev.c
# instead of to memory-mapped I/O. fir_driver.c itself is compiled from the
# identical source.

CC       ?= gcc
CFLAGS   ?= -std=c99 -O2 -Wall -Wextra -Wconversion -pedantic
CPPFLAGS += -I../driver -I../ref -DFIR_MMIO_HOOK
ROOT     := ../..

OBJS = test_driver_sim.o fir_sim_dev.o fir_driver.o fir_ref.o vecio.o

test_driver_sim: $(OBJS)
	$(CC) $(CFLAGS) -o $@ $(OBJS)

%.o: %.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -c -o $@ $<

fir_driver.o: ../driver/fir_driver.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -c -o $@ $<

fir_ref.o: ../ref/fir_ref.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -c -o $@ $<

vecio.o: ../ref/vecio.c
	$(CC) $(CFLAGS) $(CPPFLAGS) -c -o $@ $<

test_driver_sim.o: test_driver_sim.c fir_sim_dev.h
fir_sim_dev.o: fir_sim_dev.c fir_sim_dev.h

.PHONY: test clean
test: test_driver_sim
	./test_driver_sim $(ROOT)

clean:
	rm -f *.o test_driver_sim
