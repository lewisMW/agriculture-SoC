/*
 * of_memcheck_short.c -- ../of_memcheck with OF_MEMCHECK_SHORT: for runs with the
 * netlist's delays (every word still written and read in steps 1 to 4 and 8;
 * byte lanes on the first and last two words of each region, the write-and-
 * read-neighbours step on every fourth word, no step 5). See ../of_memcheck.
 */
#define OF_MEMCHECK_SHORT
#include "../of_memcheck/of_memcheck.c"
