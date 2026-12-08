/*
 * of_logger_xip.c -- ../of_logger run straight from the board's flash (execute in place), for a chip whose
 * instruction memory does not work. The same logger, linked with ../../openframe_xip.ld: code and constants in the
 * flash from 0x2010 (bus address 0x70002010, through the flash read block), data and bss in expansion RAM L, the
 * stack in expansion RAM H. It polls the sensing peripheral's FIFO and uses no interrupt: the processor's vectors
 * stay the boot ROM's while a program runs from the flash.
 *
 * Build: LINKER_SCRIPT=<that script>. Into the flash: mkflashimg.py [ORDINARY] --xip <this program>, or
 * flashprog.py [ORDINARY] --xip <this program>. The boot ROM starts it where it would otherwise stop: when the
 * instruction memory does not hold what was copied into it, or the flash has no good ordinary image and the memory
 * no program.
 */
#define OF_LOGGER_POLL
#include "../of_logger_expram/of_logger_expram.c"
