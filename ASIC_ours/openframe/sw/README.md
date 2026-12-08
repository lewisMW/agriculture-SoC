# ASIC_ours/openframe/sw

Software for the OpenFrame chip: the boot ROM (`bootrom/`), the linker script, the flash-image tool, the board UART
and small helpers. Each file describes itself in its header.

## sensing_trim.h: the ADC trim registers

`sensing_trim.h` gives the sensing peripheral's trim read-back and trim override registers (0x130 to 0x140, register
map in the header of `agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v`). It is self-contained (only `<stdint.h>`),
and every name starts with `SENSING_ADC_TRIM` or `sensing_adc_trim`, so a test includes it beside the project's own
sensing header, which has the peripheral's base address; the helpers take that base as an argument.

Each converter i (0 to 3 on this chip) has a byte lane in each register, its five-bit code in bits [8i+4:8i].
`SENSING_ADC_TRIM_LANE(v, i)` takes instance i's code out of a register value.

A firmware test uses it like this:

1. Calibrate, with the override off (0x140 bit i = 0): set the instances' bits in adc_cal (0x10C), trigger (0x108),
   wait until status (0x004) bits [3:2] read 0 (the converter idle), then clear adc_cal (it stays set otherwise, and
   every conversion calibrates again).
2. Read both codes per instance with `sensing_adc_trim_read(base, i, &a, &b)`. `b` (0x134) is the code the
   calibration found (16 after reset); `a` (0x130) is the code on the macro's other trim pin, the complement of `b`
   (5 bits). Flag the instance when `SENSING_ADC_TRIM_AT_END(b)`: a code of 0 or 31 means the calibration ran to an end
   stop and the converter's offset is outside the trim's range. (An instance held in adc_inst_rst, 0x124, also reads 31
   and 0; that is not an end stop.)
3. Override, only while the converter is idle: stop the peripheral's own polling (rtc_ctrl, 0x228, bit 0 = 0, if it is
   on), wait for status bits [3:2] = 0, then `sensing_adc_trim_override(base, i, a, b)` writes both codes into
   instance i's lane (the other lanes are kept) and sets its bit in the enable register (0x140). Read 0x130 and 0x134:
   they now show the override. `sensing_adc_trim_release(base, i)` gives the instance its calibration's codes back.
   The override registers reset to 0 and are not cleared by a calibration.

The project's shared sensing header (`nanosoc/system/testcodes/sensing_ip.h`) names the same five registers in its own
style: the fields `adc_trima`, `adc_trimb`, `adc_trima_ovr`, `adc_trimb_ovr` and `adc_trim_ovr` of
`SENSING_IP_REGS`, and the macros `SENSING_TRIM_MASK`, `SENSING_TRIM_RESET`, `SENSING_TRIM_END_LO`/`_HI`,
`SENSING_TRIM_LANE(v, i)`, `SENSING_TRIM_TO_LANE(c, i)` and `SENSING_TRIM_AT_END(c)`, with the same values as the
`SENSING_ADC_TRIM_*` ones here. A test can use either; the names do not clash, so both headers can be included.
