/*
 * of_logger_expram.c -- ../of_logger for a chip whose data memory does not work. The same logger, linked with
 * ../../openframe_expram.ld: data and bss in expansion RAM L (0x80000000), the stack in expansion RAM H (0x90000000),
 * code, constants and initialised data within the instruction memory's lower 2 kbyte, so it also runs with the upper
 * block dead. Build: LINKER_SCRIPT=<that script> (sim/run_gl_sim.sh: OF_LD=<that script>); with any other script
 * the link fails (__of_expram_ld below). The boot ROM cannot start it on such a chip (its own stack is in the data
 * memory): a debug probe does, without the ROM (../../openocd_openframe.tcl, of_start_romless; ../../../BOARD.md,
 * "A chip whose memories do not work"). A reset runs the ROM again, which stops: start it again with the probe.
 *
 * Size: the C library's exit() is replaced by the one below (the logger never returns from main); that drops exit and
 * the library's 96-byte reentrancy block, about 150 bytes. With the logger of 11 Dec (rtc_prescale written, status
 * bits 4 and 6, the SysTick wake-up) the code and initialised data fill the 2 kbyte exactly (2,036 + 12 bytes).
 */
extern const char __of_expram_ld[];         /* defined only by openframe_expram.ld */
#define OF_LOGGER_EXIT                      /* ../of_logger: this file's exit() in place of its own */

void exit(int code)
{
    (void)code;
    __asm__ volatile ("" : : "r" (__of_expram_ld));
    for (;;)
        ;
}

#include "../of_logger/of_logger.c"
