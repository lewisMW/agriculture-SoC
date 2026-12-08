# The OpenFrame boot ROM (of_boot.c). Makes of_bootrom.hex, one byte per line,
# the form nanosoc_tech's bootrom target takes as BOOTROM_HEX:
#   make -C nanosoc/nanosoc_tech ASIC=yes NODE=SKY130 BOOTROM_ADDRW=9 \
#        BOOTROM_HEX=<build directory>/of_bootrom.hex bootrom
# (../../Cadence/scripts/run_flow.sh does both). Variables:
#   OF_CLK_HZ      the system clock in Hz, for UART2's 38,400 baud (default 10 MHz)
#   OF_IMEM_BYTES  the largest program the loader accepts (default 4096)
#   OUT            where to build (default: here)
#
# The ROM becomes logic in the chip, so what is synthesised has to be the image
# that was reviewed and simulated. of_bootrom.ref holds that image's sha256, its
# size, and the compiler and settings it was built with.
#   make check   builds, then fails unless of_bootrom.bin is that image
#   make ref     builds, then writes of_bootrom.ref from the result: only when
#                the source has changed on purpose, with the change reviewed
# The image is rebuilt every time: it depends on the two variables, on the CMSIS
# headers and on the compiler, none of which make can see change.
NANOSOC_TECH  ?= $(SOCLABS_NANOSOC_TECH_DIR)
CMSIS          = $(NANOSOC_TECH)/software/cmsis
OUT           ?= .
OF_CLK_HZ     ?= 10000000
OF_IMEM_BYTES ?= 4096
CC      = arm-none-eabi-gcc
CFLAGS  = -mthumb -mcpu=cortex-m0 -Os -ffreestanding -nostdlib -nostartfiles \
          -ffunction-sections -fdata-sections -Wall -Wextra -DCORTEX_M0 \
          -DOF_CLK_HZ=$(OF_CLK_HZ)u -DOF_IMEM_BYTES=$(OF_IMEM_BYTES)u \
          -I $(CMSIS)/Device/ARM/CMSDK_CM0/Include -I $(CMSIS)/CMSIS/Include
LDFLAGS = -Wl,--gc-sections -Wl,-T,of_boot.ld -Wl,-Map,$(OUT)/of_bootrom.map
REF     = of_bootrom.ref
# what was built, in the reference file's form (the sha256 line first)
BUILT   = sha256 $$(sha256sum < $(OUT)/of_bootrom.bin | cut -d' ' -f1)\nbytes $$(wc -c < $(OUT)/of_bootrom.bin)\ncompiler $$($(CC) --version | head -1)\nOF_CLK_HZ $(OF_CLK_HZ)\nOF_IMEM_BYTES $(OF_IMEM_BYTES)\n

.PHONY: all check ref clean FORCE
all: $(OUT)/of_bootrom.hex
FORCE:

$(OUT)/of_bootrom.hex: FORCE
	@mkdir -p $(OUT)
	$(CC) $(CFLAGS) of_boot_start.c of_boot.c $(LDFLAGS) -o $(OUT)/of_bootrom.elf
	arm-none-eabi-objdump -d $(OUT)/of_bootrom.elf > $(OUT)/of_bootrom.lst
	arm-none-eabi-objcopy -O binary $(OUT)/of_bootrom.elf $(OUT)/of_bootrom.bin
	od -v -A n -t x1 --width=1 $(OUT)/of_bootrom.bin > $(OUT)/of_bootrom.hex
	@wc -c $(OUT)/of_bootrom.bin

check: $(OUT)/of_bootrom.hex
	@printf "$(BUILT)" > $(OUT)/of_bootrom.built
	@if [ "$$(head -1 $(OUT)/of_bootrom.built)" = "$$(head -1 $(REF))" ]; then \
	    echo "boot ROM: the reference image ($$(head -1 $(REF)))"; \
	else \
	    echo "ERROR: the boot ROM built here is not the reference image ($(REF))."; \
	    echo "  built here   |   reference"; \
	    paste -d'|' $(OUT)/of_bootrom.built $(REF) | sed 's/|/   |   /; s/^/  /'; \
	    exit 1; \
	fi

ref: $(OUT)/of_bootrom.hex
	@printf "$(BUILT)" > $(REF)
	@cat $(REF)

clean:
	rm -f $(OUT)/of_bootrom.elf $(OUT)/of_bootrom.lst $(OUT)/of_bootrom.bin $(OUT)/of_bootrom.hex $(OUT)/of_bootrom.map
