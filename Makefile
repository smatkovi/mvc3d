CFLAGS ?= -O2 -Wall

all: mvcdump

edge264/libedge264.so.1:
	$(MAKE) -C edge264

mvcdump: mvcdump.c edge264/libedge264.so.1
	$(CC) $(CFLAGS) -o $@ $< -Iedge264 edge264/libedge264.so.1 -Wl,-rpath,'$$ORIGIN/edge264'

clean:
	rm -f mvcdump

.PHONY: all clean
