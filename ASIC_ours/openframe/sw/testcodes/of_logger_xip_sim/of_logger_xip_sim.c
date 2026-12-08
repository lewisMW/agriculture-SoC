/*
 * of_logger_xip_sim.c -- ../of_logger_xip for simulation: the RTC's prescaler at 5000 (a "second" is 1 ms of the
 * chip's time, as in ../of_logger_sim). sim/run_board_sim.sh runs it from the flash (XIP_TEST=, or FLASH=xip).
 */
#define OF_LOGGER_RTC_PRESCALE 5000u
#include "../of_logger_xip/of_logger_xip.c"
