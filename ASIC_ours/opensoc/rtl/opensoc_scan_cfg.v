//-----------------------------------------------------------------------------
// opensoc_scan_cfg: scan-test mode and scan pads of the open SoC, for the scan
// insertion of the present (nanosoc) OpenFrame design used on this one
// (../../openframe/Cadence/scripts/dft_setup.tcl, ../../openframe/Cadence/inputs/
// constraints_scan.sdc, ../../openframe/signoff/run_scan_check.sh and
// ../../openframe/sim/tb_scan_gl.v, all used unchanged; ../Cadence/scripts/
// dft_setup.tcl says how). In that design the same job is done by the SoC
// project's configuration block, which cannot be used here; this block gives the
// scan flow the same pads, the same entry into scan mode and hookup pins of the
// same kind.
//
// Pads (wrapper GPIO numbers, as in the present design):
//   18 TEST   held high through reset: the chip enters scan mode when its reset
//             is released (cfg_scan), and stays in it until the next reset
//   19 SE     shift enable, effective only in scan mode
//   24-27     scan inputs  (chains 0-3)
//   0, 7-9    scan outputs (chains 0-3), driven by the wrapper in scan mode
//
// Scan mode (cfg_scan) is cleared asynchronously by the raw reset (the reset
// pad, the frame's power-on reset, FLASH_PROG) and set, if TEST was high, at the
// clock edge after the wrapper's held reset (nrst_hold) releases the chip; TEST
// is taken through a two-flop synchroniser. So every reset with TEST low returns
// the chip to its function, and a level on TEST changes nothing in between.
// This block is kept out of the scan chains (dft_setup.tcl: dft_dont_scan); its
// flop cfg_scan_reg is the one constraints_scan.sdc and the equivalence check
// hold at 1 or 0.
//
// The debug logic after a scan test. The debug module and the JTAG transport are
// reset by the frame's power-on reset only (opensoc.v), so that a debugger stays
// connected through the reset pad and FLASH_PROG. A scan test leaves their flops
// with whatever was shifted in (a halt request, ndmreset, hartreset ...), and the
// usual way out of scan mode is the reset pad, which would keep that state and
// could stop the chip from booting. So scan_seen is set in scan mode and cleared
// only once the chip has come out of a reset with scan mode off (or by the
// power-on reset); soc_scan_seen high with soc_scan_mode low resets the debug
// logic (the wrapper gates u_soc's por_n with it). In scan mode itself, and in a
// chip that never entered it, the debug logic's reset is the power-on reset alone,
// as before.
//
// Hookup pins for the scan insertion (instance u_scan_cfg in the wrapper):
//   soc_scan_mode      the test-mode signal (TEST)
//   soc_scan_enable    the shift enable (SE)
//   soc_scan_in[i]     where chain i's scan input enters the design
//   soc_scan_out[i]    where chain i's scan output leaves it (tied low in the RTL;
//                      the scan insertion connects the chain's last flop here)
// and, not for the scan insertion:
//   soc_scan_seen      scan mode has been on since the last power-on reset or the
//                      last release of the chip's reset with scan mode off
//-----------------------------------------------------------------------------
`default_nettype none

module opensoc_scan_cfg #(
    parameter N = 4                      // scan chains
) (
    input  wire         clk,             // the pad clock (GPIO 38), also the scan clock
    input  wire         nrst_raw,        // raw reset, active low, asynchronous
    input  wire         porb_n,          // the frame's power-on reset, active low
    input  wire         rst_released,    // the held reset: 1 once the chip is out of reset
    input  wire         pad_test_i,      // GPIO 18
    input  wire         pad_se_i,        // GPIO 19
    input  wire [N-1:0] pad_scan_in,     // GPIO 24-27
    output wire         soc_scan_mode,
    output wire         soc_scan_enable,
    output wire [N-1:0] soc_scan_in,
    input  wire [N-1:0] soc_scan_out,
    output wire [N-1:0] pad_scan_out,    // to the scan-out pads (the wrapper muxes them)
    output wire         soc_scan_seen
);

reg test_s1, test_s2;    // TEST, synchronised
reg released_q;          // rst_released at the previous edge
reg cfg_scan;            // scan mode

always @(posedge clk or negedge nrst_raw) begin
    if (!nrst_raw) begin
        test_s1    <= 1'b0;
        test_s2    <= 1'b0;
        released_q <= 1'b0;
        cfg_scan   <= 1'b0;
    end else begin
        test_s1    <= pad_test_i;
        test_s2    <= test_s1;
        released_q <= rst_released;
        if (rst_released && !released_q)
            cfg_scan <= test_s2;
    end
end

// scan mode has been on: cleared by the power-on reset, or at the first clock
// edge with the chip out of reset and scan mode off
reg scan_seen;
always @(posedge clk or negedge porb_n) begin
    if (!porb_n)
        scan_seen <= 1'b0;
    else if (cfg_scan)
        scan_seen <= 1'b1;
    else if (rst_released)
        scan_seen <= 1'b0;
end

assign soc_scan_mode   = cfg_scan;
assign soc_scan_seen   = scan_seen;
assign soc_scan_enable = cfg_scan & pad_se_i;
assign soc_scan_in     = pad_scan_in & {N{cfg_scan}};
assign pad_scan_out    = soc_scan_out;

endmodule

`default_nettype wire
