# C65 MegaNet chat client
#   make        build/meganet.prg (and its symbol and listing files)
#   make run    start it on the C65 (c65 run)
ACME ?= acme
SRC  = $(wildcard src/*.asm)

build/meganet.prg: $(SRC)
	@mkdir -p build
	$(ACME) -f cbm -l build/meganet.sym -r build/meganet.lst -o $@ src/main.asm

run: build/meganet.prg
	c65 run build/meganet.prg

clean:
	rm -rf build

.PHONY: run clean
