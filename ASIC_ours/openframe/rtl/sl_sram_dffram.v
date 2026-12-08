//-----------------------------------------------------------------------------
// sl_sram for the OpenFrame wrapper: DFFRAM macros in place of the OpenRAM SRAM,
// and flip-flops in place of any of the DFFRAM macros.
//
// Same module name and ports as nanosoc/asic_lib_tech/sram/SKY130/verilog/sl_sram.v.
// It is read after that file (Cadence/inputs/custom_hdl_file_list.tcl), so it is
// the definition synthesis keeps. ChipFoundry does not accept OpenRAM macros;
// the blocks are the pre-hardened DFFRAM blocks it distributes (OL-DFFRAM,
// Apache-2.0, fetched by ../fetch_dffram.sh): standard cells only, latch storage,
// one read/write port, synchronous read like an SRAM. The flip-flop memory
// (sl_sram_ff, at the end of this file) has the same pins and behaves the same.
//
// AW is the region's address width in bytes and selects the memory:
//   AW 12   4 kbyte    instruction memory: 2 x DFFRAM512x32, ADDR[11] picks one
//   AW 11   2 kbyte    DFFRAM512x32 (no region of the chip)
//   AW 10   1 kbyte    data memory: DFFRAM256x32
//   AW  9   512 byte   expansion RAM L and H: DFFRAM128x32 each
// Any other AW instantiates a module that does not exist, which stops
// elaboration: a region must not silently get a memory of another size (the
// OpenRAM wrapper put one 8 kbyte macro behind a 16 kbyte region and dropped
// the top address bit).
//
// After a rising edge with EN0 low the 256-word macro and the repository's
// 512-word macro hold Do0 (their output register is clock-gated); the 128-word
// macro and the RELEASED 512-word macro (DFFRAM512x32 v1.0.1, config.tcl's
// of_dffram512 release) give 0. In a write cycle every macro's Do0 is the word
// as written. (Each macro's gate netlist against sim/dffram_pg_models.v, which
// models exactly this.) This wrapper relies on neither: the bus bridge only
// looks at RDATA in the cycle after a read. Shown so far, when this was
// written, by runs in which a block's read data was made garbage: after every
// write cycle of every block, and after every idle edge of every block, this
// design's of_mem_test passes at RTL; after every write cycle of expansion
// RAM L, build 7's passes at RTL and on build 7's netlist. Not yet shown on a
// netlist of this design, nor with delays.
//
// Hardening switches. Each is a parameter of sl_sram that no instance overrides;
// its value is the `define below, the one place where it is set (synthesis
// defines nothing; a simulation may give +define+OF_HARDEN_<X>=<n>, which
// sim/run_gl_sim.sh does for HARDEN="<X>=<n> ..."). At 0 the memory is built
// exactly as before. The pre-hardened blocks carry process-antenna violations
// inside (the 256-word block's worst ratio is 4.5 times the limit, the 128-word
// block's 1.5 times), and each memory is a single point of failure of the boot
// or of a program; a flip-flop memory is ordinary placed and routed logic.
//
//   OF_HARDEN_DMEM_128   1: the data memory's block part is two DFFRAM128x32
//                        (g_1k.u_ram_lo: words 0-127, g_1k.u_ram_hi: 128-255)
//                        in place of one DFFRAM256x32 (g_1k.u_ram). One
//                        difference at the pins: after a cycle with CS low the
//                        128-word block's Do0 is 0, where the 256-word block
//                        holds its last word.
//   OF_HARDEN_DMEM_FF    bytes of the 1 kbyte data memory that are flip-flops,
//                        from the TOP down (the stack starts at the top):
//                           0  none
//                         256  the top quarter (g_1k.u_ff, 64 words)
//                         512  the upper half  (g_1k.u_ff, 128 words; with
//                              OF_HARDEN_DMEM_128 there is then no g_1k.u_ram_hi)
//                        1024  all of it (g_1k.u_ff, 256 words): no block
//   OF_HARDEN_IMEM_FF    bytes of the 4 kbyte instruction memory that are
//                        flip-flops, from the BOTTOM up (a program starts at 0):
//                           0  none
//                        2048  the lower half (g_4k.u_ff_lo in place of
//                              g_4k.u_ram_lo): the boot ROM's copy and check of
//                              a program of at most 2 kbyte, and the program,
//                              never read a DFFRAM block
//                        4096  all of it (g_4k.u_ff_lo and g_4k.u_ff_hi): no block
//   OF_HARDEN_EXPRAM_FF  bytes of EACH 512 byte expansion RAM that are
//                        flip-flops: 0, or 512 (g_512.u_ff): no block. One
//                        switch for both: they are two instances of this
//                        module with the same AW.
//   OF_HARDEN_FF_CG      how a flip-flop memory's bytes are written:
//                           1  a clock gate (sky130_fd_sc_hd__dlclkp_1) for each
//                              word and byte lane, plain flops behind it
//                           0  flops with a write enable on the one clock
//   OF_HARDEN_FF_SCAN    are the flip-flop memories on the scan chains:
//                           0  no: the scan set-up keeps every flop of them out
//                              (Cadence/scripts/dft_setup.tcl), the clock gates
//                              are sky130_fd_sc_hd__dlclkp_1. The chip as built
//                              until now.
//                           1  yes: each clock gate is the library's gate with
//                              a test-enable pin (sky130_fd_sc_hd__sdlclkp_1:
//                              the pin SCE is ORed with the write enable in
//                              front of the latch). In this file every such
//                              pin of an array is on one net, held at 0 through
//                              the array's cell g_te.u_te; the scan set-up puts
//                              the chip's scan-enable signal on that cell's
//                              input (the signal the scan flops' SCE pins are
//                              on, which is 0 whenever the chip is not in scan
//                              mode) and lets the storage flops become scan
//                              flops. With the pin at 0 the gate is dlclkp_1's
//                              function exactly. At 1 every gate is open: each
//                              clock edge then writes the data bus into every
//                              word (in a scan shift: moves the chain on by one).
// Any other value of a byte count stops elaboration.
//-----------------------------------------------------------------------------
`ifndef OF_HARDEN_DMEM_128
`define OF_HARDEN_DMEM_128 1
`endif
`ifndef OF_HARDEN_DMEM_FF
`define OF_HARDEN_DMEM_FF 1024
`endif
`ifndef OF_HARDEN_IMEM_FF
`define OF_HARDEN_IMEM_FF 0
`endif
`ifndef OF_HARDEN_EXPRAM_FF
`define OF_HARDEN_EXPRAM_FF 0
`endif
`ifndef OF_HARDEN_FF_CG
`define OF_HARDEN_FF_CG 1
`endif
`ifndef OF_HARDEN_FF_SCAN
`define OF_HARDEN_FF_SCAN 0
`endif

module sl_sram #(
  parameter AW = 13,
  parameter OF_HARDEN_DMEM_128  = `OF_HARDEN_DMEM_128,
  parameter OF_HARDEN_DMEM_FF   = `OF_HARDEN_DMEM_FF,
  parameter OF_HARDEN_IMEM_FF   = `OF_HARDEN_IMEM_FF,
  parameter OF_HARDEN_EXPRAM_FF = `OF_HARDEN_EXPRAM_FF,
  parameter OF_HARDEN_FF_CG     = `OF_HARDEN_FF_CG,
  parameter OF_HARDEN_FF_SCAN   = `OF_HARDEN_FF_SCAN
 )
 (
  `ifdef POWER_PINS
  inout  wire          VDD,
  inout  wire          VSS,
  `endif
  input  wire          CLK,
  input  wire [AW-1:2] ADDR,
  input  wire [31:0]   WDATA,
  input  wire [3:0]    WREN,     // byte write enables, active high
  input  wire          CS,
  output wire [31:0]   RDATA
  );

localparam CG = OF_HARDEN_FF_CG;
localparam SC = OF_HARDEN_FF_SCAN;
localparam FA = (OF_HARDEN_DMEM_FF == 512) ? 7 : 6;    // AW 10 with a block and flip-flops: address bits of the flip-flop part

generate
    // ---------------------------------------------------------------- 4 kbyte
    if (AW == 12 && OF_HARDEN_IMEM_FF == 4096) begin : g_4k
        // two halves of flip-flops, built and selected as the two macros are
        wire        hi = ADDR[11];
        reg         hi_q;
        wire [31:0] do_lo, do_hi;
        always @(posedge CLK) if (CS) hi_q <= hi;
        sl_sram_ff #(.AW(9), .CG(CG), .SCAN(SC)) u_ff_lo (.CLK(CLK), .WE0(WREN), .EN0(CS & ~hi), .A0(ADDR[10:2]), .Di0(WDATA), .Do0(do_lo));
        sl_sram_ff #(.AW(9), .CG(CG), .SCAN(SC)) u_ff_hi (.CLK(CLK), .WE0(WREN), .EN0(CS &  hi), .A0(ADDR[10:2]), .Di0(WDATA), .Do0(do_hi));
        assign RDATA = hi_q ? do_hi : do_lo;
    end else if (AW == 12 && OF_HARDEN_IMEM_FF == 2048) begin : g_4k
        // lower 2 kbyte flip-flops, upper 2 kbyte one macro
        wire        hi = ADDR[11];
        reg         hi_q;
        wire [31:0] do_lo, do_hi;
        always @(posedge CLK) if (CS) hi_q <= hi;
        sl_sram_ff #(.AW(9), .CG(CG), .SCAN(SC)) u_ff_lo (.CLK(CLK), .WE0(WREN), .EN0(CS & ~hi), .A0(ADDR[10:2]), .Di0(WDATA), .Do0(do_lo));
        DFFRAM512x32 u_ram_hi (.CLK(CLK), .WE0(WREN), .EN0(CS &  hi), .A0(ADDR[10:2]), .Di0(WDATA), .Do0(do_hi));
        assign RDATA = hi_q ? do_hi : do_lo;
    end else if (AW == 12 && OF_HARDEN_IMEM_FF == 0) begin : g_4k
        // two 2 kbyte macros; the read data comes from the one the access went to
        wire        hi = ADDR[11];
        reg         hi_q;
        wire [31:0] do_lo, do_hi;
        always @(posedge CLK) if (CS) hi_q <= hi;
        DFFRAM512x32 u_ram_lo (.CLK(CLK), .WE0(WREN), .EN0(CS & ~hi), .A0(ADDR[10:2]), .Di0(WDATA), .Do0(do_lo));
        DFFRAM512x32 u_ram_hi (.CLK(CLK), .WE0(WREN), .EN0(CS &  hi), .A0(ADDR[10:2]), .Di0(WDATA), .Do0(do_hi));
        assign RDATA = hi_q ? do_hi : do_lo;
    end else if (AW == 12) begin : g_unsupported
        sl_sram_dffram_OF_HARDEN_IMEM_FF_is_0_2048_or_4096 u_stop ();
    // ---------------------------------------------------------------- 2 kbyte
    end else if (AW == 11) begin : g_2k
        DFFRAM512x32 u_ram (.CLK(CLK), .WE0(WREN), .EN0(CS), .A0(ADDR[10:2]), .Di0(WDATA), .Do0(RDATA));
    // ---------------------------------------------------------------- 1 kbyte
    end else if (AW == 10 && OF_HARDEN_DMEM_FF == 1024) begin : g_1k
        sl_sram_ff #(.AW(8), .CG(CG), .SCAN(SC)) u_ff (.CLK(CLK), .WE0(WREN), .EN0(CS), .A0(ADDR[9:2]), .Di0(WDATA), .Do0(RDATA));
    end else if (AW == 10 && OF_HARDEN_DMEM_FF == 512 && OF_HARDEN_DMEM_128 != 0) begin : g_1k
        // lower half one 512 byte macro, upper half flip-flops
        wire        hi = ADDR[9];
        reg         hi_q;
        wire [31:0] do_lo, do_ff;
        always @(posedge CLK) if (CS) hi_q <= hi;
        DFFRAM128x32 u_ram_lo (.CLK(CLK), .WE0(WREN), .EN0(CS & ~hi), .A0(ADDR[8:2]), .Di0(WDATA), .Do0(do_lo));
        sl_sram_ff #(.AW(7), .CG(CG), .SCAN(SC)) u_ff (.CLK(CLK), .WE0(WREN), .EN0(CS & hi), .A0(ADDR[8:2]), .Di0(WDATA), .Do0(do_ff));
        assign RDATA = hi_q ? do_ff : do_lo;
    end else if (AW == 10 && OF_HARDEN_DMEM_FF == 256 && OF_HARDEN_DMEM_128 != 0) begin : g_1k
        // two 512 byte macros; the top quarter is flip-flops, and the upper
        // macro is never enabled for it (its upper 64 words are not used)
        wire        hi = ADDR[9];
        wire        ff = ADDR[9] & ADDR[8];
        reg         hi_q, ff_q;
        wire [31:0] do_lo, do_hi, do_ff;
        always @(posedge CLK) if (CS) begin hi_q <= hi; ff_q <= ff; end
        DFFRAM128x32 u_ram_lo (.CLK(CLK), .WE0(WREN), .EN0(CS & ~hi),       .A0(ADDR[8:2]), .Di0(WDATA), .Do0(do_lo));
        DFFRAM128x32 u_ram_hi (.CLK(CLK), .WE0(WREN), .EN0(CS &  hi & ~ff), .A0(ADDR[8:2]), .Di0(WDATA), .Do0(do_hi));
        sl_sram_ff #(.AW(6), .CG(CG), .SCAN(SC)) u_ff (.CLK(CLK), .WE0(WREN), .EN0(CS & ff), .A0(ADDR[7:2]), .Di0(WDATA), .Do0(do_ff));
        assign RDATA = ff_q ? do_ff : hi_q ? do_hi : do_lo;
    end else if (AW == 10 && (OF_HARDEN_DMEM_FF == 256 || OF_HARDEN_DMEM_FF == 512)) begin : g_1k
        // the 1 kbyte macro, never enabled for the top 256 or 512 bytes: flip-flops
        wire        ff = &ADDR[9:FA+2];
        reg         ff_q;
        wire [31:0] do_ram, do_ff;
        always @(posedge CLK) if (CS) ff_q <= ff;
        DFFRAM256x32 u_ram (.CLK(CLK), .WE0(WREN), .EN0(CS & ~ff), .A0(ADDR[9:2]), .Di0(WDATA), .Do0(do_ram));
        sl_sram_ff #(.AW(FA), .CG(CG), .SCAN(SC)) u_ff (.CLK(CLK), .WE0(WREN), .EN0(CS & ff), .A0(ADDR[FA+1:2]), .Di0(WDATA), .Do0(do_ff));
        assign RDATA = ff_q ? do_ff : do_ram;
    end else if (AW == 10 && OF_HARDEN_DMEM_FF == 0 && OF_HARDEN_DMEM_128 != 0) begin : g_1k
        // two 512 byte macros, as the 4 kbyte memory is built from two of 2 kbyte
        wire        hi = ADDR[9];
        reg         hi_q;
        wire [31:0] do_lo, do_hi;
        always @(posedge CLK) if (CS) hi_q <= hi;
        DFFRAM128x32 u_ram_lo (.CLK(CLK), .WE0(WREN), .EN0(CS & ~hi), .A0(ADDR[8:2]), .Di0(WDATA), .Do0(do_lo));
        DFFRAM128x32 u_ram_hi (.CLK(CLK), .WE0(WREN), .EN0(CS &  hi), .A0(ADDR[8:2]), .Di0(WDATA), .Do0(do_hi));
        assign RDATA = hi_q ? do_hi : do_lo;
    end else if (AW == 10 && OF_HARDEN_DMEM_FF == 0) begin : g_1k
        DFFRAM256x32 u_ram (.CLK(CLK), .WE0(WREN), .EN0(CS), .A0(ADDR[9:2]),  .Di0(WDATA), .Do0(RDATA));
    end else if (AW == 10) begin : g_unsupported
        sl_sram_dffram_OF_HARDEN_DMEM_FF_is_0_256_512_or_1024 u_stop ();
    // --------------------------------------------------------------- 512 byte
    end else if (AW == 9 && OF_HARDEN_EXPRAM_FF == 512) begin : g_512
        // (IDLE0: Do0 is 0 after a cycle with CS low, as the 128-word macro's is)
        sl_sram_ff #(.AW(7), .CG(CG), .SCAN(SC), .IDLE0(1)) u_ff (.CLK(CLK), .WE0(WREN), .EN0(CS), .A0(ADDR[8:2]), .Di0(WDATA), .Do0(RDATA));
    end else if (AW == 9 && OF_HARDEN_EXPRAM_FF == 0) begin : g_512
        DFFRAM128x32 u_ram (.CLK(CLK), .WE0(WREN), .EN0(CS), .A0(ADDR[8:2]),  .Di0(WDATA), .Do0(RDATA));
    end else if (AW == 9) begin : g_unsupported
        sl_sram_dffram_OF_HARDEN_EXPRAM_FF_is_0_or_512 u_stop ();
    end else begin : g_unsupported
        sl_sram_dffram_has_no_macro_for_this_AW u_stop ();
    end
endgenerate

endmodule

//-----------------------------------------------------------------------------
// sl_sram_ff: a memory of flip-flops with the pins of a DFFRAM block and its
// behaviour, cycle for cycle, for inputs that are steady from before the
// clock's falling edge to its rising edge (the block's latches take address,
// enables and data over that half cycle; here everything is taken at the
// rising edge, so the paths into this memory have the whole cycle):
//   - at a rising edge with EN0 high, each byte whose WE0 bit is high is
//     written, and the word addressed becomes the one Do0 shows;
//   - Do0 is that word as it is after the edge: a write returns the word as
//     written, as the block does (its latches are open while its output
//     register takes the word);
//   - with EN0 low nothing changes and Do0 holds, as the 256- and 512-word
//     blocks do; with IDLE0 1, Do0 is 0 in the cycle after EN0 was low, as
//     the 128-word block's is.
// Do0 is a multiplexer on the registered address; the storage is one flop a
// bit. With CG 1 the 8 flops of a byte are plain flops behind a clock gate of
// their own (the library's latch-and-AND cell: the enable is taken while the
// clock is low and must be steady at the rising edge, as a flop's input); with
// CG 0 they are flops with an enable on the one clock. There is no reset: like
// the block's latches the flops power up unknown, and like the block's output
// register Do0 is unknown until the first access. The memory itself is the
// instance m, so that m.RAM is the array a bench preloads, as in the block's
// simulation model. By default the flops are not on the scan chains (the blocks
// they replace are black boxes to the test patterns): the scan set-up leaves
// the instances of sl_sram_ff out (Cadence/scripts/dft_setup.tcl). With
// OF_HARDEN_FF_SCAN 1 they are (SCAN 1 here: see the switch above).
//-----------------------------------------------------------------------------
module sl_sram_ff #(
  parameter AW = 9,                     // address bits: 2**AW words of 32 bits
  parameter CG = 1,                     // 1: a clock gate per word and byte lane; 0: enable flops
  parameter SCAN = 0,                   // 1: clock gates with a test enable (OF_HARDEN_FF_SCAN)
  parameter IDLE0 = 0                   // 1: Do0 is 0 after a cycle with EN0 low; 0: it holds
 )
 (
  input  wire          CLK,
  input  wire [3:0]    WE0,
  input  wire          EN0,
  input  wire [AW-1:0] A0,
  input  wire [31:0]   Di0,
  output wire [31:0]   Do0
  );

sl_sram_ff_array #(.AW(AW), .CG(CG), .SCAN(SCAN), .IDLE0(IDLE0)) m (.CLK(CLK), .WE0(WE0), .EN0(EN0), .A0(A0), .Di0(Di0), .Do0(Do0));

endmodule

module sl_sram_ff_array #(
  parameter AW = 9,
  parameter CG = 1,
  parameter SCAN = 0,
  parameter IDLE0 = 0
 )
 (
  input  wire          CLK,
  input  wire [3:0]    WE0,
  input  wire          EN0,
  input  wire [AW-1:0] A0,
  input  wire [31:0]   Di0,
  output wire [31:0]   Do0
  );

localparam NW = 1 << AW;

reg [31:0]   RAM [0:NW-1];
reg [AW-1:0] a_q;

// (a simulation with the library's power-aware cell models gives the clock
// gates their supplies here; synthesis defines nothing and connects none)
`ifdef USE_POWER_PINS
supply1 cg_vpwr;
supply0 cg_vgnd;
`endif

always @(posedge CLK) if (EN0) a_q <= A0;

// The clock gates' test enable (OF_HARDEN_FF_SCAN 1 and clock gates): one net,
// g_te.cg_te, 0 here. Its driver is a cell of its own with one input, so that the
// scan set-up has ONE pin per array to move from the constant onto the scan enable
// (g_te.u_te/i; Cadence/scripts/dft_ffscan.tcl stops if it does not find it).
// Without the switch none of this exists.
generate
    if (CG != 0 && SCAN != 0) begin : g_te
        wire cg_te;
        sl_sram_ff_te u_te (.i(1'b0), .te(cg_te));
    end
endgenerate

genvar w, b;
generate
    for (w = 0; w < NW; w = w + 1) begin : g_w
        wire sel = EN0 & (A0 == w);
        for (b = 0; b < 4; b = b + 1) begin : g_b
            wire we = sel & WE0[b];
            if (CG != 0 && SCAN != 0) begin : g_cg
                wire gclk;
                sky130_fd_sc_hd__sdlclkp_1 u_cg (
`ifdef USE_POWER_PINS
                    .VPWR(cg_vpwr), .VGND(cg_vgnd), .VPB(cg_vpwr), .VNB(cg_vgnd),
`endif
                    .CLK(CLK), .GATE(we), .SCE(g_te.cg_te), .GCLK(gclk));
                always @(posedge gclk) RAM[w][8*b +: 8] <= Di0[8*b +: 8];
            end else if (CG != 0) begin : g_cg
                wire gclk;
                sky130_fd_sc_hd__dlclkp_1 u_cg (
`ifdef USE_POWER_PINS
                    .VPWR(cg_vpwr), .VGND(cg_vgnd), .VPB(cg_vpwr), .VNB(cg_vgnd),
`endif
                    .CLK(CLK), .GATE(we), .GCLK(gclk));
                always @(posedge gclk) RAM[w][8*b +: 8] <= Di0[8*b +: 8];
            end else begin : g_en
                always @(posedge CLK) if (we) RAM[w][8*b +: 8] <= Di0[8*b +: 8];
            end
        end
    end
endgenerate

generate
    if (IDLE0 != 0) begin : g_idle0
        reg en_q;
        always @(posedge CLK) en_q <= EN0;
        assign Do0 = en_q ? RAM[a_q] : 32'b0;
    end else begin : g_hold
        assign Do0 = RAM[a_q];
    end
endgenerate

endmodule

// The driver of an array's clock-gate test enable (see sl_sram_ff_array): the
// value of its input, which is 0 in this file.
module sl_sram_ff_te (
  input  wire i,
  output wire te
  );

assign te = i;

endmodule
