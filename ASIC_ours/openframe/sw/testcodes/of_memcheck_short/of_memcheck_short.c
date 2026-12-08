/*
 * of_memcheck_short.c -- ../of_memcheck with OF_MEMCHECK_SHORT: for runs with the
 * netlist's delays (every step on the first and the last 4 words of each region,
 * step 8 on the first 4 words of each expansion RAM, no sum of the image).
 * See ../of_memcheck.
 */
#define OF_MEMCHECK_SHORT
#include "../of_memcheck/of_memcheck.c"
