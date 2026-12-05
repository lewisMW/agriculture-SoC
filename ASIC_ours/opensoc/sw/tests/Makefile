# Test programs of the open SoC: run from RAM, loaded by the boot ROM from the
# board's flash. make [BUILD=dir] hello|sensing|memtest|io|irq|ramirq builds <name>.elf/.bin/.lst and
# the flash images <name>.flash.hex (and <name>.badsum.hex, a spoiled checksum)
# for the simulation's flash model.
TOOLCHAIN ?=
BIN    := $(if $(TOOLCHAIN),$(TOOLCHAIN)/bin/,)
CC     := $(BIN)clang
OBJCOPY := $(BIN)llvm-objcopy
OBJDUMP := $(BIN)llvm-objdump
PYTHON ?= python3
BUILD  ?= build
ARCH   := --target=riscv32-unknown-elf -march=rv32imc_zicsr_zifencei -mabi=ilp32
CFLAGS := $(ARCH) $(EXTRA_CFLAGS) -Os -ffreestanding -nostdlib -fno-builtin -Wall -Wextra -fuse-ld=lld \
          -Wl,-T,ram.ld -Wl,--build-id=none -Wl,--no-relax
MKIMG  := ../bootrom/mkflashimg.py

hello sensing memtest io irq ramirq: %: $(BUILD)/%.flash.hex

$(BUILD)/%.elf: %.c crt0.S ram.ld opensoc.h
	mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -o $@ crt0.S $<

$(BUILD)/%.flash.hex: $(BUILD)/%.elf $(MKIMG)
	$(OBJCOPY) -O binary $< $(BUILD)/$*.bin
	$(OBJDUMP) -d $< > $(BUILD)/$*.lst
	$(PYTHON) $(MKIMG) $(BUILD)/$*.bin $@
	$(PYTHON) $(MKIMG) $(BUILD)/$*.bin $(BUILD)/$*.badsum.hex --bad-checksum

clean:
	rm -rf build

.PHONY: hello sensing memtest io irq ramirq clean
.PRECIOUS: $(BUILD)/%.elf
