// bfs.cpp: exhaustive comparison of the reachable states of the product of
// FSM/wrapper_control_2.v (u1) and FSM/wrapper_control.v (u2; "v1core" in the
// messages). Both are module wrapper_control_2; the makefile builds renamed
// copies, wc_2026 and wc_v1core (prod.sv). Every reachable product state
// is reached by replaying its input path from reset; from it every input
// combination (sample_trig, fifo_full, adc_valid) and an asynchronous reset are
// applied, and the eight outputs are compared before the edge.
//   mode 0: fifo_full may rise only in the cycle after a write (the wrapper's
//           FIFO is filled only by this FSM): no difference allowed anywhere.
//   mode 1: fifo_full free: stop at the first cycle in which fifo_full is high
//           in the write state (the documented difference) and require
//           agreement everywhere before it.
#include "Vprod.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <unordered_map>
#include <cstdint>
struct Node { uint64_t key; int parent; uint8_t in; };
static Vprod* m;
static void step_inputs(int in) { m->sample_trig = in & 1; m->fifo_full = (in >> 1) & 1; m->adc_valid = (in >> 2) & 1; }
static void reset_model() { m->clk = 0; m->rstn = 1; step_inputs(0); m->eval(); m->rstn = 0; m->eval(); m->rstn = 1; m->eval(); }
static void clk_cycle() { m->clk = 1; m->eval(); m->clk = 0; m->eval(); }
static uint8_t ffp, wrp;   // environment: fifo_full and write of the last cycle
static uint64_t key() {
    uint64_t k = 0;
    k |= (uint64_t)(m->s1 & 7);
    k |= (uint64_t)(m->c1 & 0x1ffff) << 3;
    k |= (uint64_t)(m->f1 & 31) << 20;
    k |= (uint64_t)(m->s2 & 31) << 25;
    k |= (uint64_t)(m->c2 & 0x1ffff) << 30;
    k |= (uint64_t)(m->f2 & 31) << 47;
    k |= (uint64_t)(ffp & 1) << 52;
    k |= (uint64_t)(wrp & 1) << 53;
    return k;
}
static std::vector<Node> nodes;
static void goto_node(int i) {
    std::vector<uint8_t> path;
    for (int j = i; nodes[j].parent >= 0; j = nodes[j].parent) path.push_back(nodes[j].in);
    reset_model(); ffp = 0; wrp = 0;
    for (int p = (int)path.size() - 1; p >= 0; --p) {
        step_inputs(path[p]); m->eval();
        uint8_t w = m->w1;
        clk_cycle();
        ffp = (path[p] >> 1) & 1; wrp = w;
    }
}
static int depth(int i) { int d = 0; for (int j = i; nodes[j].parent >= 0; j = nodes[j].parent) d++; return d; }
static void trace(int i) {
    std::vector<int> p; for (int j = i; j >= 0; j = nodes[j].parent) p.push_back(j);
    for (int q = (int)p.size() - 1; q >= 0; --q) {
        uint64_t k = nodes[p[q]].key;
        printf("   s1=%d c1=%d f1=%02x | s2=%d c2=%d f2=%02x  (input trig/full/valid=%d%d%d)\n",
               (int)(k & 7), (int)((k >> 3) & 0x1ffff), (int)((k >> 20) & 31), (int)((k >> 25) & 31),
               (int)((k >> 30) & 0x1ffff), (int)((k >> 47) & 31), nodes[p[q]].in & 1, (nodes[p[q]].in >> 1) & 1, (nodes[p[q]].in >> 2) & 1);
    }
}
int main(int argc, char** argv) {
    int mode = argc > 1 ? atoi(argv[1]) : 0;
    Verilated::commandArgs(argc, argv);
    m = new Vprod;
    reset_model(); ffp = 0; wrp = 0;
    uint64_t k0 = key();
    std::unordered_map<uint64_t, int> seen;
    nodes.push_back({k0, -1, 0}); seen[k0] = 0;
    long mism = 0, rel = 0, stops = 0, steps = 0, maxd = 0;
    for (size_t i = 0; i < nodes.size(); ++i) {
        for (int in = 0; in < 9; ++in) {
            goto_node((int)i);
            if (in == 8) {   // asynchronous reset from this state
                m->rstn = 0; m->eval();
                bool ok = (m->w1 == m->w2) && (m->en1 == m->en2) && (m->ff1 == m->ff2) && (m->to1 == m->to2)
                          && !m->w1 && !m->en1 && !m->ff1 && !m->to1;
                ffp = 0; wrp = 0;
                if (!ok || key() != k0) { if (mism++ < 5) { printf("RESET MISMATCH from node %zu\n", i); trace((int)i); } }
                continue;
            }
            int full = (in >> 1) & 1;
            if (mode == 0 && full && !ffp && !wrp) continue;     // FIFO: only a write fills it
            step_inputs(in); m->eval(); steps++;
            if (m->w1 != m->w2 || m->en1 != m->en2 || m->ff1 != m->ff2 || m->to1 != m->to2) {
                if (mism++ < 5) { printf("OUTPUT MISMATCH at node %zu input %d: 2026 %d%d%d%d v1core %d%d%d%d\n", i, in,
                       m->w1, m->en1, m->ff1, m->to1, m->w2, m->en2, m->ff2, m->to2); trace((int)i); }
                continue;
            }
            bool post_full = (m->s2 == 5) && full;                // write state with the FIFO full
            uint8_t w = m->w1;
            clk_cycle();
            ffp = full; wrp = w;
            if (mode == 1 && post_full) { stops++; continue; }
            uint64_t k = key();
            // the correspondence: same state (the 2026 encoding), counter and registers
            if (m->s1 != m->s2v || m->c1 != m->c2 || m->f1 != m->f2) { if (rel++ < 5) { printf("RELATION BROKEN after node %zu input %d\n", i, in); trace((int)i); } }
            if (!seen.count(k)) { seen[k] = (int)nodes.size(); nodes.push_back({k, (int)i, (uint8_t)in}); }
        }
        if ((i & 0xffff) == 0 && i) { fprintf(stderr, "  ... %zu of %zu states\n", i, nodes.size()); }
    }
    for (size_t i = 0; i < nodes.size(); ++i) { long d = 0; for (long j = (long)i; nodes[j].parent >= 0; j = nodes[j].parent) d++; if (d > maxd) maxd = d; }
    printf("=== BFS mode %d: %zu reachable product states (depth %ld), %ld input steps, %ld output mismatches, %ld relation breaks, %ld stops at FIFO-full-in-write ===\n",
           mode, nodes.size(), maxd, steps, mism, rel, stops);
    delete m;
    return (mism || rel) ? 1 : 0;
}
