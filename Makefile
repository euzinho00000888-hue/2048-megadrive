AS      = vasmm68k_mot
ASFLAGS = -Fbin -m68000 -no-opt -quiet

all: build/2048.bin

build/2048.bin: src/main.asm
	mkdir -p build
	$(AS) $(ASFLAGS) -o build/raw.bin src/main.asm
	cp build/raw.bin $@
	truncate -s 131072 $@
	rm build/raw.bin

clean:
	rm -rf build
