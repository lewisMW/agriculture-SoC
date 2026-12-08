# Boot ROM of the open SoC.
#   make          build build/bootrom{,_2blk}.{elf,bin,lst}, then bootrom.hex, bootrom_2blk.hex
#                 and ../../rtl/opensoc_bootrom.v (both images; OPENSOC_RAM_2BLK picks the second)
#   make check    rebuild into build/ and compare with the checked-in hex files and ROM module
#   make clean    remove build/
# The two images differ only in the largest program the ROM accepts from the
# flash: the RAM of the build (8 kbyte, or 4 kbyte with two blocks).
# Toolchain: clang + ld.lld with the RISC-V target (e.g. conda-forge clang, lld,
# llvm-tools), found in PATH or in $(TOOLCHAIN)/bin.
TOOLCHAIN ?=
BIN       := $(if $(TOOLCHAIN),$(TOOLCHAIN)/bin/,)
CC        := $(BIN)clang
OBJCOPY   := $(BIN)llvm-objcopy
OBJDUMP   := $(BIN)llvm-objdump
PYTHON    ?= python3
ARCH      := --target=riscv32-unknown-elf -march=rv32imc_zicsr_zifencei -mabi=ilp32
CFLAGS    := $(ARCH) -nostdlib -ffreestanding -fuse-ld=lld -Wl,--no-relax -Wl,-T,bootrom.ld -Wl,--build-id=none
ROMV      := ../../rtl/opensoc_bootrom.v

all: bootrom.hex bootrom_2blk.hex $(ROMV)

build/bootrom.elf: bootrom.S bootrom.ld
	mkdir -p build
	$(CC) $(CFLAGS) -o $@ bootrom.S

build/bootrom_2blk.elf: bootrom.S bootrom.ld
	mkdir -p build
	$(CC) $(CFLAGS) -DRAM_MAX_BYTES=4096 -o $@ bootrom.S

build/%.bin: build/%.elf
	$(OBJCOPY) -O binary $< $@
	$(OBJDUMP) -d $< > build/$*.lst

build/bootrom.hex build/bootrom_2blk.hex build/opensoc_bootrom.v: build/bootrom.bin build/bootrom_2blk.bin mkrom.py
	$(PYTHON) mkrom.py build/bootrom.bin build/bootrom_2blk.bin build/bootrom.hex build/bootrom_2blk.hex build/opensoc_bootrom.v

bootrom.hex: build/bootrom.hex
	cp $< $@

bootrom_2blk.hex: build/bootrom_2blk.hex
	cp $< $@

$(ROMV): build/opensoc_bootrom.v
	cp $< $@

check: build/bootrom.hex build/bootrom_2blk.hex build/opensoc_bootrom.v
	cmp build/bootrom.hex bootrom.hex
	cmp build/bootrom_2blk.hex bootrom_2blk.hex
	cmp build/opensoc_bootrom.v $(ROMV)
	@echo "bootrom check: the checked-in images and ROM module match the source"

clean:
	rm -rf build

.PHONY: all check clean
