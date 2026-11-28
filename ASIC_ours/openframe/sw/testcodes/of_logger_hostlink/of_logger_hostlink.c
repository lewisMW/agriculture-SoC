/*
 * of_logger_hostlink.c -- the board-mode simulation's negative test: of_logger
 * printing the way the test programs do, through UartStdOutInit() and
 * UartPutc(). Those send every character to the host link's stream port. On the
 * board, with no host, no character ever leaves it and the program waits for
 * ever in its first UartPutc(): nothing is printed and no sample is ever read.
 * (UartStdOutInit() also changes UART2's divider at once, which cuts the boot
 * ROM's last line short.)
 *
 * sim/run_board_sim.sh must report this program as FAIL (run it with
 * EXPECT_FAIL=1). Under the SoC Labs testbench, which has a host, it prints.
 */
#define OF_LOGGER_HOSTLINK
#define OF_LOGGER_RTC_PRESCALE 2500u
#include "../of_logger/of_logger.c"
