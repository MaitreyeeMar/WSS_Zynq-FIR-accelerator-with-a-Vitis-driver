# Host build of the C golden model self-test.
#   make        -- build test_fir_ref
#   make test   -- build and run it against ../../vectors
#
# The same fir_ref.c / prng.c are compiled unmodified into the Vitis
# application in Week 2; nothing here is host-only except test_fir_ref.c.

CC      ?= gcc
CFLAGS  ?= -std=c99 -O2 -Wall -Wextra -Wconversion -pedantic
ROOT    := ../..

OBJS = fir_ref.o prng.o vecio.o test_fir_ref.o

test_fir_ref: $(OBJS)
	$(CC) $(CFLAGS) -o $@ $(OBJS)

%.o: %.c
	$(CC) $(CFLAGS) -c -o $@ $<

fir_ref.o: fir_ref.h
prng.o: prng.h
vecio.o: vecio.h
test_fir_ref.o: fir_ref.h prng.h vecio.h

.PHONY: test clean
test: test_fir_ref
	./test_fir_ref $(ROOT)

clean:
	rm -f $(OBJS) test_fir_ref
