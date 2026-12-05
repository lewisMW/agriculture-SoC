# Boot ROM of the open SoC.
#   make          build build/bootrom.{elf,bin,lst}, then bootrom.hex and ../../rtl/opensoc_bootrom.v
#   make check    rebuild into build/ and compare with the checked-in bootrom.hex and ROM module
#   make clean    remove build/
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

all: bootrom.hex $(ROMV)

build/bootrom.elf: bootrom.S bootrom.ld
	mkdir -p build
	$(CC) $(CFLAGS) -o $@ bootrom.S

build/bootrom.bin: build/bootrom.elf
	$(OBJCOPY) -O binary $< $@
	$(OBJDUMP) -d $< > build/bootrom.lst

build/bootrom.hex build/opensoc_bootrom.v: build/bootrom.bin mkrom.py
	$(PYTHON) mkrom.py $< build/bootrom.hex build/opensoc_bootrom.v

bootrom.hex: build/bootrom.hex
	cp $< $@

$(ROMV): build/opensoc_bootrom.v
	cp $< $@

check: build/bootrom.hex build/opensoc_bootrom.v
	cmp build/bootrom.hex bootrom.hex
	cmp build/opensoc_bootrom.v $(ROMV)
	@echo "bootrom check: the checked-in image and ROM module match the source"

clean:
	rm -rf build

.PHONY: all check clean
