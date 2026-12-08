/*
 * of_logger_expram_sim.c -- ../of_logger_expram for simulation: the RTC's prescaler at 5000 (a "second" is 1 ms of
 * the chip's time, as in ../of_logger_sim). sim/run_board_sim.sh runs it with ROMLESS=1 (a start without the boot ROM,
 * the data memory and the instruction memory's upper block dead; it links with ../../openframe_expram.ld by default).
 */
#define OF_LOGGER_RTC_PRESCALE 5000u
#include "../of_logger_expram/of_logger_expram.c"
