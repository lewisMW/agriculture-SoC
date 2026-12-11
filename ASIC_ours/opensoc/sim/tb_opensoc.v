`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_opensoc.v -- self-checking testbench of the open SoC, from the pads of
// openframe_project_wrapper.
//
// The bench models each pad from the wrapper's configuration outputs (strong
// drive for drive mode 110, the weak 5 kohm pull for 111, nothing otherwise;
// the input buffer off gives 0), drives the 10 MHz clock and the frame's
// resets, and puts on the board side: a UART receiver on pad 6 (and an idle
// line on pad 5), the LED on pad 43, a JTAG master on pads 20-23, and the
// board's SPI flash (ASIC_ours/openframe/sim/spiflash_model.v) on pads 36-42.
//
// Tests (+test=<name>); each prints "TEST <name> PASS" or "TEST <name> FAIL"
// and the bench ends with "*** PASSED ***" or "*** FAILED ***":
//   boot        power-on reset, the 64-edge reset hold, the banner on the UART
//               pad, the LED pad high, "no image" with an erased flash, the
//               debugger wait loop.
//   jtag        boot, then over JTAG: IDCODE, DTMCS, dmstatus, halt, read a
//               register, write RAM words (first and last block) through the
//               program buffer and read them back (first and last word of the
//               RAM), resume; then a debug-module
//               system reset (ndmreset): the system restarts (banner again,
//               reset seen by the processor) and the debug link stays up;
//               "reset halt" (halt-on-reset + ndmreset: the processor stops at
//               0x0 and the ROM does not run); a program written to RAM over
//               JTAG and started there by writing dpc and resuming (it drives
//               GPIO pad 0 high and the LED).
//   sensing     a program from the flash (+flash=<hex>) runs the sensing path;
//               the bench checks its UART output (see sw/tests/sensing).
//   flash_ok    a program from the flash (+flash=<hex>) boots and prints
//               "hello from flash".
//   flash_none  no flash on the board (IO1 pulled up, nothing answers):
//               "flash: no image", debugger wait loop.
//   flash_bad   an image with a bad checksum (+flash=<hex>): "bad checksum".
//               (boot, flash_none, flash_bad: the ROM makes exactly three
//               attempts, about 20 ms apart, then waits for the debugger.)
//   flash_long  an image whose header claims one word more than the RAM of
//               the build: "bad length" (three attempts), debugger loop.
//   flash_busy  the flash answers nothing for its first 3 ms (compile with
//               +define+OF_FLASH_BUSY_NS=3000000): the first attempt fails, the
//               second boots the program ("hello from flash").
//   ramirq      a program from the flash (sw/tests/ramirq.c) runs a RAM test
//               from RAM while the bench forces the timer interrupt line high
//               in the address phase or in the wait state of RAM reads, 100
//               times; the handler must run exactly once for each.
//   memtest     a RAM test program from the flash (sw/tests/memtest.c):
//               "MEMTEST PASS".
//   io          a program from the flash (sw/tests/io.c) drives two patterns on
//               the 22 general GPIO pads (checked here pad by pad), reads a
//               pattern the bench drives on them, and echoes characters the
//               bench sends to the UART receiver (pad 5).
//   irq         a program from the flash (sw/tests/irq.c) takes the machine
//               timer interrupt, then the UART's receive interrupt (external
//               IRQ 1) for a character the bench sends: "IRQ PASS".
//   flashprog   FLASH_PROG high: the chip is held in reset, the FTDI's lines
//               reach the flash (GPIO 3 -> 39, 4 -> 40, 2 -> 41) and the flash's
//               IO1 comes back on GPIO 1 only while CSB is low; the bench reads
//               the flash's JEDEC ID through them. FLASH_PROG low again: the
//               chip boots.
// Gate level (sim/run_gl_sim.sh): with GL defined the bench makes no reference
// into the design (the netlist is flat) and leaves out the checks that need one
// (the exact 64-edge count, the RAM blocks' contents, internal resets, the
// sensing monitors); with USE_POWER_PINS it drives the wrapper's supply ports
// and ADC_VREF (both of pad 15's analog pins, analog_io[15] and
// analog_noesd_io[15]: the reference is on the one config.tcl's adc_vref_pin
// chose); with SDF_FILE it annotates the netlist, and
// with SDF_MEM_512 as well (MEM_GATES) each DFFRAM block's gate netlist with
// the block's own SDF.
// Plusargs: +flash=<hex of bytes> loads the flash model (else it is erased);
// +noflash removes the flash (CSB/IO lines unconnected, IO1 pulled up);
// +vcd=<file> dumps the wrapper's top-level signals only.
// -----------------------------------------------------------------------------
module tb_opensoc;

    localparam real CLK_HALF  = 50.0;      // 10 MHz board clock
    localparam real TCK_HALF  = 400.0;     // 1.25 MHz JTAG clock
    localparam integer UART_BIT_NS = 8700; // 10 MHz / (8 x 10.875)

    // ---- frame signals ------------------------------------------------------
    // The resets start high and fall at 1 ns, so that every flop with an
    // asynchronous reset sees the edge (a level that is low from time 0 gives
    // no event, and the JTAG TAP, which has no clock then, would stay X).
    reg porb_l   = 1'b1;
    reg resetb_l = 1'b1;
    reg clk      = 1'b0;

    wire [43:0] gpio_in;
    wire [43:0] gpio_out, gpio_oeb, gpio_inp_dis;
    wire [43:0] gpio_ib_mode_sel, gpio_vtrip_sel, gpio_slow_sel, gpio_holdover;
    wire [43:0] gpio_analog_en, gpio_analog_sel, gpio_analog_pol;
    wire [43:0] gpio_dm2, gpio_dm1, gpio_dm0;
    wire [43:0] analog_io, analog_noesd_io;

`ifdef USE_POWER_PINS
    wire vdd_1 = 1'b1, vss_0 = 1'b0;
    // ADC_VREF: a supply net of the macro, on pad 15's analog_io[15] or
    // analog_noesd_io[15] (config.tcl's adc_vref_pin): both are driven, as in the
    // present design's benches; the other one is not connected inside
    assign analog_io[15] = 1'b1;
    assign analog_noesd_io[15] = 1'b1;
`ifdef GL_SYNTH
    // the synthesis netlist has the net, but not yet on analog_io[15]
    initial force dut.ADC_VREF = 1'b1;
`endif
`endif
    openframe_project_wrapper dut (
`ifdef USE_POWER_PINS
        .vdda(vdd_1), .vdda1(vdd_1), .vdda2(vdd_1), .vssa(vss_0), .vssa1(vss_0), .vssa2(vss_0),
        .vccd(vdd_1), .vccd1(vdd_1), .vccd2(vdd_1), .vssd(vss_0), .vssd1(vss_0), .vssd2(vss_0),
        .vddio(vdd_1), .vssio(vss_0),
`endif
        .porb_h(porb_l), .porb_l(porb_l), .por_l(~porb_l),
        .resetb_h(resetb_l), .resetb_l(resetb_l), .mask_rev(32'h0),
        .gpio_in(gpio_in), .gpio_in_h(44'h0), .gpio_out(gpio_out), .gpio_oeb(gpio_oeb),
        .gpio_inp_dis(gpio_inp_dis), .gpio_ib_mode_sel(gpio_ib_mode_sel),
        .gpio_vtrip_sel(gpio_vtrip_sel), .gpio_slow_sel(gpio_slow_sel),
        .gpio_holdover(gpio_holdover), .gpio_analog_en(gpio_analog_en),
        .gpio_analog_sel(gpio_analog_sel), .gpio_analog_pol(gpio_analog_pol),
        .gpio_dm2(gpio_dm2), .gpio_dm1(gpio_dm1), .gpio_dm0(gpio_dm0),
        .analog_io(analog_io), .analog_noesd_io(analog_noesd_io),
        .gpio_loopback_one({44{1'b1}}), .gpio_loopback_zero({44{1'b0}})
    );

    // ---- pad models -----------------------------------------------------------
    wire [43:0] pad;
    genvar gi;
    generate for (gi = 0; gi < 44; gi = gi + 1) begin : g_pad
        wire [2:0] dm = {gpio_dm2[gi], gpio_dm1[gi], gpio_dm0[gi]};
        assign (strong1, strong0) pad[gi] = (gpio_oeb[gi] === 1'b0 && dm === 3'b110) ? gpio_out[gi] : 1'bz;
        assign (pull1,   pull0)   pad[gi] = (gpio_oeb[gi] === 1'b0 && dm === 3'b111) ? gpio_out[gi] : 1'bz;
        assign gpio_in[gi] = (gpio_inp_dis[gi] === 1'b1 || dm === 3'b000) ? 1'b0 : pad[gi];
    end endgenerate

    // pad 0 strongly driven high by the chip (not just its pull-up)
    wire dut_pad0_strong = (gpio_oeb[0] === 1'b0) && ({gpio_dm2[0], gpio_dm1[0], gpio_dm0[0]} === 3'b110) && (gpio_out[0] === 1'b1);

    // board side
    assign pad[38] = clk;
    reg uart_rx_drv = 1'b1;
    assign pad[5] = uart_rx_drv;
    reg tck = 1'b0, tms = 1'b1, tdi = 1'b1;
    reg jtag_connected = 1'b0;
    assign pad[20] = jtag_connected ? tck : 1'bz;
    assign pad[21] = jtag_connected ? tms : 1'bz;
    assign pad[22] = jtag_connected ? tdi : 1'bz;
    wire tdo = pad[23];
    // the board's FTDI on GPIO 2 (SDI), 3 (CSB), 4 (SCK), and FLASH_PROG on 14
    reg ftdi_connected = 1'b0, ftdi_csb = 1'b1, ftdi_sck = 1'b0, ftdi_sdi = 1'b0;
    assign pad[2] = ftdi_connected ? ftdi_sdi : 1'bz;
    assign pad[3] = ftdi_connected ? ftdi_csb : 1'bz;
    assign pad[4] = ftdi_connected ? ftdi_sck : 1'bz;
    reg flash_prog_drv = 1'b0;
    // the general GPIO pads: bit b is pad b (0-4), b + 2 (5-9), b + 14 (10-21)
    reg        gpio_drive = 1'b0;
    reg [21:0] gpio_drive_val = 22'h0;
    wire [21:0] gpio_pads;
    generate for (gi = 0; gi < 22; gi = gi + 1) begin : g_gpio
        localparam integer P = (gi < 5) ? gi : (gi < 10) ? gi + 2 : gi + 14;
        assign pad[P] = gpio_drive ? gpio_drive_val[gi] : 1'bz;
        assign gpio_pads[gi] = pad[P];
    end endgenerate
    assign pad[14] = flash_prog_drv ? 1'b1 : 1'bz;   // else the pad's pull-down
    pullup (weak1) pu_io1 (pad[42]);     // the flash's IO1 is released while CSB is high

    always #(CLK_HALF) clk = ~clk;

    // the board's flash, unless +noflash
    reg noflash;
    initial noflash = $test$plusargs("noflash");
    wire fl_csb = noflash ? 1'b1 : pad[39];
    wire fl_io1;
    spiflash_model u_flash (
        .csb(fl_csb), .clk(pad[40]), .io0(pad[41]), .io1(fl_io1), .io2(pad[36]), .io3(pad[37])
    );
    assign pad[42] = noflash ? 1'bz : fl_io1;

    // ---- bookkeeping ------------------------------------------------------------
    integer errors = 0;
    reg [8*64-1:0] testname;
    task fail(input [8*120-1:0] msg);
        begin
            $display("[%0t] ERROR: %0s", $time, msg);
            errors = errors + 1;
        end
    endtask

    // ---- UART receiver on pad 6 -----------------------------------------------
    reg [8*4096-1:0] uart_text;      // everything received, last char in [7:0]
    integer uart_count = 0;
    reg [8*256-1:0] uart_line;
    integer uart_line_len = 0;
    integer n_flash_lines = 0;       // lines starting "flash: " (one per flash attempt)
    reg [7:0] rx_byte;
    integer bi;
    initial begin
        uart_text = 0;
        uart_line = 0;
        forever begin
            @(negedge pad[6]);
            #(UART_BIT_NS / 2);
            if (pad[6] === 1'b0) begin
                for (bi = 0; bi < 8; bi = bi + 1) begin
                    #(UART_BIT_NS);
                    rx_byte[bi] = pad[6];
                end
                #(UART_BIT_NS);
                if (pad[6] !== 1'b1) fail("UART: no stop bit");
                // the text kept for wait_uart has no carriage returns ("\r" is
                // not a Verilog string escape)
                if (rx_byte != 8'h0d) begin
                    uart_text = {uart_text[8*4095-1:0], rx_byte};
                    uart_count = uart_count + 1;
                end
                if (rx_byte == 8'h0a) begin
                    $display("[%0t] UART: %0s", $time, uart_line);
                    if (uart_line_len >= 7 && ((uart_line >> (8 * (uart_line_len - 7))) & {56{1'b1}}) == "flash: ")
                        n_flash_lines = n_flash_lines + 1;
                    uart_line = 0;
                    uart_line_len = 0;
                end else if (rx_byte != 8'h0d) begin
                    uart_line = {uart_line[8*255-1:0], rx_byte};
                    uart_line_len = uart_line_len + 1;
                end
            end
        end
    end

    // wait until the UART output (without its \r characters) ends with the
// string s (up to 64 characters);
    // fail after timeout_us
    task wait_uart(input [8*64-1:0] s, input integer timeout_us);
        integer len, k;
        reg [8*64-1:0] mask;
        reg done;
        begin
            len = 0;
            for (k = 0; k < 64; k = k + 1) if (s[8*k +: 8] != 0) len = k + 1;
            mask = 0;
            for (k = 0; k < len; k = k + 1) mask[8*k +: 8] = 8'hff;
            done = ((uart_text[8*64-1:0] & mask) == (s & mask));   // already there
            if (!done)
            fork : wu
                begin
                    while (!done) begin
                        @(uart_count);
                        if ((uart_text[8*64-1:0] & mask) == (s & mask)) done = 1;
                    end
                    disable wu;
                end
                begin
                    #(timeout_us * 1000.0);
                    $display("[%0t] ERROR: timeout waiting for UART text \"%0s\"", $time, s);
                    errors = errors + 1;
                    disable wu;
                end
            join
        end
    endtask

    // ---- sensing path monitors (sensing test) -------------------------------------
    integer n_rtc_trig = 0, n_fifo_push = 0, n_sens_irq = 0;
    reg sens_irq_q = 1'b0;
`ifndef GL
    always @(posedge clk) begin
        if (dut.u_soc.u_sensing.rtc_trig === 1'b1)      n_rtc_trig  = n_rtc_trig + 1;
        if (dut.u_soc.u_sensing.fifo_write_en === 1'b1) n_fifo_push = n_fifo_push + 1;
        if (dut.u_soc.sensing_irq === 1'b1 && !sens_irq_q) n_sens_irq = n_sens_irq + 1;
        sens_irq_q <= (dut.u_soc.sensing_irq === 1'b1);
    end
`endif

    // the ROM's flash attempts so far must be n (each prints one "flash: " line)
    task check_flash_tries(input integer n);
        begin
            if (n_flash_lines != n) begin
                $display("[%0t] ERROR: %0d flash attempts reported, expected %0d", $time, n_flash_lines, n);
                errors = errors + 1;
            end else
                $display("[%0t] %0d flash attempts as expected", $time, n);
        end
    endtask

    // ---- resets -------------------------------------------------------------------
    // Power-on: porb_l and resetb_l low, the clock already running; then the
    // reset hold must take exactly 64 rising clock edges.
    integer edges_after_release;
    task power_on;
        begin
            #1;
            porb_l = 1'b0;
            resetb_l = 1'b0;
            #(1000);
`ifndef GL
            if (dut.u_soc.rst_n_cpu !== 1'b0) fail("processor not in reset during power-on reset");
`endif
            #(13);            // release between clock edges
            porb_l = 1'b1;
            #(500);
            resetb_l = 1'b1;
`ifndef GL
            edges_after_release = 0;
            while (dut.nrst_hold[63] !== 1'b1) begin
                @(posedge clk);
                #1;               // after the flops have taken the edge
                edges_after_release = edges_after_release + 1;
                if (edges_after_release > 100) begin
                    fail("reset hold never released");
                    disable power_on;
                end
            end
            // the last stage is set by the 64th edge after the release
            if (edges_after_release != 64) begin
                $display("[%0t] ERROR: reset held for %0d clock edges, not 64", $time, edges_after_release);
                errors = errors + 1;
            end else
                $display("[%0t] reset hold: 64 clock edges", $time);
            if (dut.u_soc.rst_n_cpu !== 1'b0) fail("processor left reset before the hold ended");
`else
            $display("[%0t] gate level: the 64-edge reset hold is not counted (no internal probe)", $time);
`endif
        end
    endtask

    // ---- JTAG master -----------------------------------------------------------------
    task jtag_cycle(input tms_v, input tdi_v, output tdo_v);
        begin
            tms = tms_v;
            tdi = tdi_v;
            #(TCK_HALF);
            tdo_v = tdo;           // TDO changes on the falling edge: stable here
            tck = 1'b1;
            #(TCK_HALF);
            tck = 1'b0;
        end
    endtask

    reg jdummy;
    task jtag_reset;
        integer k;
        begin
            for (k = 0; k < 6; k = k + 1) jtag_cycle(1'b1, 1'b1, jdummy);
            jtag_cycle(1'b0, 1'b1, jdummy);          // Run-Test/Idle
        end
    endtask

    task jtag_idle(input integer n);
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) jtag_cycle(1'b0, 1'b1, jdummy);
        end
    endtask

    // from Run-Test/Idle, shift n bits (LSB first) through IR (is_ir) or DR, back to Run-Test/Idle
    task jtag_shift(input is_ir, input integer n, input [63:0] din, output [63:0] dout);
        integer k;
        reg b;
        begin
            dout = 0;
            jtag_cycle(1'b1, 1'b1, jdummy);              // Select-DR
            if (is_ir) jtag_cycle(1'b1, 1'b1, jdummy);   // Select-IR
            jtag_cycle(1'b0, 1'b1, jdummy);              // Capture
            jtag_cycle(1'b0, 1'b1, jdummy);              // Shift
            for (k = 0; k < n; k = k + 1) begin
                jtag_cycle(k == n - 1, din[k], b);       // last bit -> Exit1
                dout[k] = b;
            end
            jtag_cycle(1'b1, 1'b1, jdummy);              // Update
            jtag_cycle(1'b0, 1'b1, jdummy);              // Run-Test/Idle
        end
    endtask

    reg [63:0] jout;
    reg [4:0]  cur_ir;
    task jtag_ir(input [4:0] ir);
        begin
            if (cur_ir !== ir) begin
                jtag_shift(1'b1, 5, {59'h0, ir}, jout);
                cur_ir = ir;
            end
        end
    endtask

    localparam ABITS = 7;
    localparam W_DMI = ABITS + 34;

    // one DMI scan: returns the previous operation's result
    task dmi_scan(input [6:0] addr, input [31:0] data, input [1:0] op, output [31:0] rdata, output [1:0] rop);
        begin
            jtag_ir(5'h11);
            jtag_shift(1'b0, W_DMI, {23'h0, addr, data, op}, jout);
            rdata = jout[33:2];
            rop   = jout[1:0];
            jtag_idle(8);
        end
    endtask

    reg [31:0] dmi_rd;
    reg [1:0]  dmi_op;
    task dmi_write(input [6:0] addr, input [31:0] data);
        begin
            dmi_scan(addr, data, 2'd2, dmi_rd, dmi_op);
            dmi_scan(7'h0, 32'h0, 2'd0, dmi_rd, dmi_op);
            if (dmi_op != 2'd0) begin
                $display("[%0t] ERROR: DMI write 0x%02h failed, op %0d", $time, addr, dmi_op);
                errors = errors + 1;
            end
        end
    endtask

    task dmi_read(input [6:0] addr, output [31:0] data);
        begin
            dmi_scan(addr, 32'h0, 2'd1, dmi_rd, dmi_op);
            dmi_scan(7'h0, 32'h0, 2'd0, data, dmi_op);
            if (dmi_op != 2'd0) begin
                $display("[%0t] ERROR: DMI read 0x%02h failed, op %0d", $time, addr, dmi_op);
                errors = errors + 1;
            end
        end
    endtask

    localparam DM_DATA0 = 7'h04, DM_DMCONTROL = 7'h10, DM_DMSTATUS = 7'h11,
               DM_ABSTRACTCS = 7'h16, DM_COMMAND = 7'h17, DM_PROGBUF0 = 7'h20, DM_PROGBUF1 = 7'h21;

    // abstract command, then wait for it and check cmderr
    task dm_command(input [31:0] cmd);
        reg [31:0] cs;
        integer k;
        begin
            dmi_write(DM_COMMAND, cmd);
            cs = 32'h1000;
            for (k = 0; k < 20 && cs[12]; k = k + 1) dmi_read(DM_ABSTRACTCS, cs);
            if (cs[12] || cs[10:8] != 3'd0) begin
                $display("[%0t] ERROR: abstract command 0x%08h: abstractcs 0x%08h", $time, cmd, cs);
                errors = errors + 1;
                dmi_write(DM_ABSTRACTCS, 32'h0000_0700);     // clear cmderr
            end
        end
    endtask

    // access register, 32 bits, transfer: GPR xN (regno 0x1000 + N)
    task dm_read_gpr(input [4:0] n, output [31:0] v);
        begin
            dm_command({8'd0, 1'b0, 3'd2, 1'b0, 1'b0, 1'b1, 1'b0, 16'h1000 + n});
            dmi_read(DM_DATA0, v);
        end
    endtask

    task dm_write_gpr(input [4:0] n, input [31:0] v);
        begin
            dmi_write(DM_DATA0, v);
            dm_command({8'd0, 1'b0, 3'd2, 1'b0, 1'b0, 1'b1, 1'b1, 16'h1000 + n});
        end
    endtask

    // run the program buffer (progbuf0, then ebreak) with no transfer
    task dm_exec(input [31:0] insn);
        begin
            dmi_write(DM_PROGBUF0, insn);
            dmi_write(DM_PROGBUF1, 32'h0010_0073);          // ebreak
            dm_command({8'd0, 1'b0, 3'd2, 1'b0, 1'b1, 1'b0, 1'b0, 16'h1000});
        end
    endtask

    task dm_mem_write(input [31:0] a, input [31:0] v);
        begin
            dm_write_gpr(5'd8, a);
            dm_write_gpr(5'd9, v);
            dm_exec(32'h0094_2023);                         // sw s1, 0(s0)
        end
    endtask

    task dm_mem_read(input [31:0] a, output [31:0] v);
        begin
            dm_write_gpr(5'd8, a);
            dm_exec(32'h0004_2483);                         // lw s1, 0(s0)
            dm_read_gpr(5'd9, v);
        end
    endtask

    task wait_dmstatus(input integer bit_n, input integer tries);
        reg [31:0] st;
        integer k;
        begin
            st = 0;
            for (k = 0; k < tries && !st[bit_n]; k = k + 1) dmi_read(DM_DMSTATUS, st);
            if (!st[bit_n]) begin
                $display("[%0t] ERROR: dmstatus bit %0d never set (0x%08h)", $time, bit_n, st);
                errors = errors + 1;
            end
        end
    endtask

    // ---- tests ----------------------------------------------------------------------
    reg [8*256-1:0] flash_file;
`ifdef OPENSOC_RAM_2BLK
    localparam [31:0] RAM_LAST = 32'h2000_0FFC;    // the last word of the RAM
`else
    localparam [31:0] RAM_LAST = 32'h2000_1FFC;
`endif
    reg [31:0] v;
    integer t0;

    task check_boot_to_wait;
        begin
            wait_uart("opensoc boot rom\n", 5000);
            #(20000);
            if (pad[43] !== 1'b1) fail("LED pad 43 is not high after the banner");
            else $display("[%0t] LED pad 43 high", $time);
        end
    endtask

    task test_jtag;
        reg [31:0] st;
        begin
            check_boot_to_wait;
            wait_uart("flash: no image\n", 5000);     // (the ROM retries: connect now)
            jtag_connected = 1'b1;
            cur_ir = 5'bxxxxx;
            jtag_reset;
            // IDCODE is selected after a TAP reset
            jtag_shift(1'b0, 32, 64'h0, jout);
            if (jout[31:0] !== 32'h1000_1001) begin
                $display("[%0t] ERROR: IDCODE 0x%08h, expected 0x10001001", $time, jout[31:0]); errors = errors + 1;
            end else $display("[%0t] JTAG IDCODE 0x%08h", $time, jout[31:0]);
            cur_ir = 5'h01;
            jtag_ir(5'h10);
            jtag_shift(1'b0, 32, 64'h0, jout);
            $display("[%0t] DTMCS 0x%08h", $time, jout[31:0]);
            if (jout[3:0] !== 4'd1 || jout[9:4] !== ABITS) fail("DTMCS: version or abits wrong");
            // activate the debug module
            dmi_write(DM_DMCONTROL, 32'h0000_0001);
            dmi_read(DM_DMSTATUS, st);
            $display("[%0t] dmstatus 0x%08h", $time, st);
            if (st[3:0] !== 4'd2 || !st[7]) fail("dmstatus: not version 0.13 / not authenticated");
            if (!st[11]) fail("dmstatus: hart not running before the halt");
            // halt
            dmi_write(DM_DMCONTROL, 32'h8000_0001);
            wait_dmstatus(9, 20);                        // allhalted
            dmi_write(DM_DMCONTROL, 32'h0000_0001);
            // s0 holds the UART base in the ROM's wait loop
            dm_read_gpr(5'd8, v);
            $display("[%0t] s0 = 0x%08h", $time, v);
            if (v !== 32'h4000_0000) fail("register s0 read through the debug module is not 0x40000000");
            // RAM through the program buffer: first and last word of the RAM
            dm_mem_write(32'h2000_0100, 32'hCAFE_F00D);
            dm_mem_write(RAM_LAST, 32'h1234_5678);
            dm_mem_read(32'h2000_0100, v);
            if (v !== 32'hCAFE_F00D) begin $display("[%0t] ERROR: RAM 0x20000100 read back 0x%08h", $time, v); errors = errors + 1; end
            dm_mem_read(RAM_LAST, v);
            if (v !== 32'h1234_5678) begin $display("[%0t] ERROR: RAM 0x%08h read back 0x%08h", $time, RAM_LAST, v); errors = errors + 1; end
`ifndef GL
            if (dut.u_soc.u_ram.u_blk0.RAM[9'h040] !== 32'hCAFE_F00D) fail("RAM block 0 word 0x40 not written");
`ifndef OPENSOC_RAM_2BLK
            if (dut.u_soc.u_ram.u_blk3.RAM[9'h1FF] !== 32'h1234_5678) fail("RAM block 3 word 0x1ff not written");
`else
            if (dut.u_soc.u_ram.u_blk1.RAM[9'h1FF] !== 32'h1234_5678) fail("RAM block 1 word 0x1ff not written");
`endif
`endif
            $display("[%0t] RAM write/read through the program buffer done", $time);
            // resume
            dmi_write(DM_DMCONTROL, 32'h4000_0001);
            wait_dmstatus(17, 20);                       // allresumeack
            dmi_write(DM_DMCONTROL, 32'h0000_0001);
            dmi_read(DM_DMSTATUS, st);
            if (!st[11]) fail("hart not running after resume");
            // debug-module system reset: the system restarts, the debug link stays
            uart_text = 0;
            dmi_write(DM_DMCONTROL, 32'h0000_0003);      // ndmreset
`ifndef GL
            t0 = 0;
            while (dut.u_soc.rst_n_sys !== 1'b0 && t0 < 100) begin @(posedge clk); t0 = t0 + 1; end
            if (dut.u_soc.rst_n_sys !== 1'b0) fail("ndmreset did not reset the system");
            if (dut.u_soc.rst_n_dbg !== 1'b1) fail("ndmreset reset the debug module");
`endif
            dmi_write(DM_DMCONTROL, 32'h0000_0001);
            wait_dmstatus(19, 50);                       // allhavereset
            dmi_read(DM_DMCONTROL, st);
            if (st[0] !== 1'b1) fail("dmactive lost after ndmreset");
            dmi_write(DM_DMCONTROL, 32'h1000_0001);      // ackhavereset
            dmi_read(DM_DMSTATUS, st);
            if (st[19]) fail("havereset not cleared by ackhavereset");
            wait_uart("opensoc boot rom\n", 5000);
            $display("[%0t] system restarted after ndmreset, debug link up", $time);
            // and the debugger can still halt the restarted processor
            dmi_write(DM_DMCONTROL, 32'h8000_0001);
            wait_dmstatus(9, 20);
            dmi_write(DM_DMCONTROL, 32'h4000_0001);
            wait_dmstatus(17, 20);
            dmi_write(DM_DMCONTROL, 32'h0000_0001);
            // "reset halt": halt-on-reset requested, then a system reset; the
            // processor must stop at the reset vector before running the ROM
            dmi_write(DM_DMCONTROL, 32'h0000_0009);      // setresethaltreq
            dmi_write(DM_DMCONTROL, 32'h0000_0003);      // ndmreset
            dmi_write(DM_DMCONTROL, 32'h0000_0001);
            t0 = uart_count;
            wait_dmstatus(9, 50);                        // allhalted
            dmi_write(DM_DMCONTROL, 32'h1000_0001);      // ackhavereset
            dmi_write(DM_DATA0, 32'hFFFF_FFFF);
            dm_exec(32'h7B10_2473);                      // csrr s0, dpc
            dm_read_gpr(5'd8, v);
            $display("[%0t] reset halt: dpc = 0x%08h", $time, v);
            if (v !== 32'h0000_0000) fail("reset halt: the processor did not stop at the reset vector");
            #(200000);
            if (uart_count != t0) fail("reset halt: the ROM ran (UART output)");
            // load a program into RAM over JTAG and start it there: it sets
            // GPIO bit 0 (pad 0) and the LED and loops
            dm_mem_write(32'h2000_0000, 32'h4000_22B7);  // lui  t0, 0x40002   (GPIO)
            dm_mem_write(32'h2000_0004, 32'h0040_0337);  // lui  t1, 0x400     (LED)
            dm_mem_write(32'h2000_0008, 32'h0013_0313);  // addi t1, t1, 1     (bit 0)
            dm_mem_write(32'h2000_000C, 32'h0062_A023);  // sw   t1, 0(t0)     OUT
            dm_mem_write(32'h2000_0010, 32'h0062_A223);  // sw   t1, 4(t0)     OE
            dm_mem_write(32'h2000_0014, 32'h0000_006F);  // j    .
            dm_write_gpr(5'd8, 32'h2000_0000);
            dm_exec(32'h7B14_1073);                      // csrw dpc, s0
            dmi_write(DM_DMCONTROL, 32'h0000_0005);      // clrresethaltreq
            dmi_write(DM_DMCONTROL, 32'h4000_0001);      // resume
            wait_dmstatus(17, 20);
            dmi_write(DM_DMCONTROL, 32'h0000_0001);
            #(20000);
            // (the other GPIO pads are not driven: z, or the pull-up's weak 1)
            if (gpio_pads[0] !== 1'b1 || dut_pad0_strong !== 1'b1) begin
                $display("[%0t] ERROR: program loaded over JTAG: GPIO pad 0 is %b, not driven high", $time, gpio_pads[0]);
                errors = errors + 1;
            end else $display("[%0t] program loaded over JTAG into RAM runs (GPIO pad 0 driven high)", $time);
            if (pad[43] !== 1'b1) fail("program loaded over JTAG: LED not on");
        end
    endtask

    // one byte over the FTDI's lines (SPI mode 0, 1 MHz), MSB first
    task ftdi_xfer(input [7:0] o, output [7:0] i);
        integer k;
        begin
            for (k = 7; k >= 0; k = k - 1) begin
                ftdi_sdi = o[k];
                #500;
                ftdi_sck = 1'b1;
                i[k] = pad[1];
                #500;
                ftdi_sck = 1'b0;
            end
        end
    endtask

    reg [7:0] b0, b1, b2, b3;

    // one character into the chip's UART receiver (pad 5), 8N1
    task uart_send(input [7:0] c);
        integer k;
        begin
            uart_rx_drv = 1'b0;
            #(UART_BIT_NS);
            for (k = 0; k < 8; k = k + 1) begin
                uart_rx_drv = c[k];
                #(UART_BIT_NS);
            end
            uart_rx_drv = 1'b1;
            #(UART_BIT_NS);
        end
    endtask

    task check_gpio_pads(input [21:0] expv);
        begin
            if (gpio_pads !== expv) begin
                $display("[%0t] ERROR: GPIO pads 0x%06h, expected 0x%06h", $time, gpio_pads, expv);
                errors = errors + 1;
            end else
                $display("[%0t] GPIO pads 0x%06h as expected", $time, gpio_pads);
        end
    endtask

    task test_io;
        begin
            check_boot_to_wait;
            wait_uart("flash: booting\n", 20000);
            wait_uart("gpio out A\n", 20000);
            #20000 check_gpio_pads(22'h2aaaaa);
            wait_uart("gpio out B\n", 5000);
            #20000 check_gpio_pads(22'h155555);
            wait_uart("gpio in\n", 5000);
            gpio_drive_val = 22'h3a5c96;
            gpio_drive = 1'b1;
            #5000;
            uart_send("g");
            wait_uart("in 3a5c96\nuart\n", 5000);
            gpio_drive = 1'b0;
            uart_send("x");
            uart_send("y");
            uart_send("z");
            wait_uart("rx xyz\nIO DONE\n", 5000);
        end
    endtask
    task test_flashprog;
        begin
            check_boot_to_wait;
            wait_uart("flash: no image\n", 5000);
            ftdi_connected = 1'b1;
            flash_prog_drv = 1'b1;
            #2000;
`ifndef GL
            if (dut.u_soc.rst_n_cpu !== 1'b0 || dut.u_soc.rst_n !== 1'b0) fail("FLASH_PROG high does not hold the chip in reset");
`endif
            t0 = uart_count;
            if (pad[39] !== 1'b1) fail("CSB (pad 39) does not follow the FTDI's CSB high");
            if (pad[1] !== 1'bz) fail("pad 1 driven while the FTDI's CSB is high");
            // clock and data, while the flash is not selected (it ignores them)
            ftdi_sck = 1'b1; #100;
            if (pad[40] !== 1'b1) fail("SCK (pad 40) does not follow the FTDI");
            ftdi_sck = 1'b0; #100;
            if (pad[40] !== 1'b0) fail("SCK (pad 40) does not follow the FTDI");
            ftdi_sdi = 1'b1; #100;
            if (pad[41] !== 1'b1) fail("IO0 (pad 41) does not follow the FTDI's SDI");
            ftdi_sdi = 1'b0; #100;
            if (pad[41] !== 1'b0) fail("IO0 (pad 41) does not follow the FTDI's SDI");
            ftdi_csb = 1'b0; #100;
            if (pad[39] !== 1'b0) fail("CSB (pad 39) does not follow the FTDI's CSB low");
            ftdi_xfer(8'h9F, b0);                   // JEDEC ID
            ftdi_xfer(8'h00, b1);
            ftdi_xfer(8'h00, b2);
            ftdi_xfer(8'h00, b3);
            ftdi_csb = 1'b1; #200;
            $display("[%0t] flash JEDEC ID through the pass-through: %02h %02h %02h", $time, b1, b2, b3);
            if ({b1, b2, b3} !== 24'hEF4016) fail("JEDEC ID through the FLASH_PROG pass-through is wrong");
            if (pad[1] !== 1'bz) fail("pad 1 still driven after the FTDI's CSB went high");
            if (uart_count != t0) fail("the UART sent while FLASH_PROG was high");
            if (pad[43] !== 1'b0) fail("the LED is not off (reset value) while FLASH_PROG is high");
            // release: the chip starts again
            uart_text = 0;
            flash_prog_drv = 1'b0;
            ftdi_connected = 1'b0;
            wait_uart("opensoc boot rom\n", 5000);
            wait_uart("flash: no image\n", 5000);
            $display("[%0t] chip booted after FLASH_PROG", $time);
        end
    endtask

`ifdef SDF_FILE
`ifndef SDF_MTM
`define SDF_MTM "MAXIMUM"
`endif
    initial $sdf_annotate(`SDF_FILE, dut, , "sdf_annotate.log", `SDF_MTM);
`ifdef SDF_MEM_512
    // MEM_GATES: the DFFRAM blocks are their gate netlists, each annotated with
    // the block's own SDF for the corner (each value in it is given three
    // times with at most a ps between them, so the column does not matter; as
    // the nanosoc OpenFrame bench, MAXIMUM)
    initial begin
        $sdf_annotate(`SDF_MEM_512, dut.u_soc_u_ram_u_blk0, , "sdf_blk0.log", "MAXIMUM");
        $sdf_annotate(`SDF_MEM_512, dut.u_soc_u_ram_u_blk1, , "sdf_blk1.log", "MAXIMUM");
`ifndef OPENSOC_RAM_2BLK
        $sdf_annotate(`SDF_MEM_512, dut.u_soc_u_ram_u_blk2, , "sdf_blk2.log", "MAXIMUM");
        $sdf_annotate(`SDF_MEM_512, dut.u_soc_u_ram_u_blk3, , "sdf_blk3.log", "MAXIMUM");
`endif
    end
`endif
`endif

    // ---- ramirq: interrupts aimed at RAM read wait states --------------------
    integer n_forced = 0, n_acked = 0, gap = 0, n_at_aphase = 0, n_at_wait = 0;
    reg     irq_forced = 1'b0, ramirq_on = 1'b0, ack_q = 1'b0;
`ifndef GL
    always @(posedge clk) if (ramirq_on) begin
        #1;
        if (irq_forced) begin
            if (gpio_pads[0] !== ack_q) begin          // the handler's acknowledge
                ack_q = gpio_pads[0];
                n_acked = n_acked + 1;
                release dut.u_soc.timer_irq;
                irq_forced = 1'b0;
                gap = 0;
            end
        end else if (n_forced < 100) begin
            gap = gap + 1;
            // alternately: in a RAM read's address phase (the processor sees
            // the registered request in the wait state), or in the wait state
            if (gap > 150 + (n_forced * 37) % 211) begin
                if (n_forced % 2 == 0 && dut.u_soc.u_ram.aphase === 1'b1 && dut.u_soc.u_ram.ahbls_hwrite === 1'b0) begin
                    force dut.u_soc.timer_irq = 1'b1;
                    irq_forced = 1'b1; n_forced = n_forced + 1; n_at_aphase = n_at_aphase + 1;
                end else if (n_forced % 2 == 1 && dut.u_soc.u_ram.rd_q === 1'b1) begin
                    force dut.u_soc.timer_irq = 1'b1;
                    irq_forced = 1'b1; n_forced = n_forced + 1; n_at_wait = n_at_wait + 1;
                end
            end
        end
    end
`endif

    task test_ramirq;
        begin
`ifdef GL
            fail("ramirq needs the RTL (it forces an internal net)");
`else
            check_boot_to_wait;
            wait_uart("flash: booting\n", 20000);
            wait_uart("ramirq go\n", 20000);
            ack_q = gpio_pads[0];
            ramirq_on = 1'b1;
            // the program's own count of handler entries must be 100 (0x64)
            wait_uart("ramirq 00000064\nRAMIRQ PASS\n", 100000);
            ramirq_on = 1'b0;
            $display("[%0t] ramirq: %0d interrupts forced (%0d in a RAM read address phase, %0d in its wait state), %0d acknowledged",
                     $time, n_forced, n_at_aphase, n_at_wait, n_acked);
            if (n_forced != 100) fail("fewer than 100 interrupts forced");
            if (n_acked != n_forced) fail("not every forced interrupt was acknowledged");
`endif
        end
    endtask

    initial begin : main
        if (!$value$plusargs("test=%s", testname)) testname = "boot";
        if ($value$plusargs("flash=%s", flash_file)) begin
            #1 $readmemh(flash_file, u_flash.mem);
            $display("flash loaded from %0s", flash_file);
        end
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_opensoc.vcd");
            $dumpvars(1, tb_opensoc);
        end
        $display("TEST %0s start", testname);
        power_on;
        if (testname == "boot" || testname == "flash_none") begin
            check_boot_to_wait;
            wait_uart("flash: no image\n", 5000);
            wait_uart("waiting for debugger\n", 150000);
            check_flash_tries(3);
        end else if (testname == "jtag") begin
            test_jtag;
        end else if (testname == "flash_bad") begin
            check_boot_to_wait;
            wait_uart("flash: bad checksum\n", 20000);
            wait_uart("waiting for debugger\n", 150000);
            check_flash_tries(3);
        end else if (testname == "flash_long") begin
            check_boot_to_wait;
            wait_uart("flash: bad length\n", 20000);
            wait_uart("waiting for debugger\n", 150000);
            check_flash_tries(3);
        end else if (testname == "flash_busy") begin
            check_boot_to_wait;
            wait_uart("flash: no image\n", 20000);
            wait_uart("flash: booting\n", 150000);
            wait_uart("hello from flash\n", 20000);
            check_flash_tries(2);
        end else if (testname == "ramirq") begin
            test_ramirq;
        end else if (testname == "flash_ok") begin
            check_boot_to_wait;
            wait_uart("flash: booting\n", 20000);
            wait_uart("hello from flash\n", 20000);
        end else if (testname == "memtest") begin
            check_boot_to_wait;
            wait_uart("flash: booting\n", 20000);
            wait_uart("MEMTEST PASS\n", 100000);
        end else if (testname == "irq") begin
            check_boot_to_wait;
            wait_uart("flash: booting\n", 20000);
            wait_uart("irq timer ok\n", 20000);
            wait_uart("irq uart\n", 5000);
            #20000 uart_send("q");
            wait_uart("IRQ PASS\n", 5000);
        end else if (testname == "io") begin
            test_io;
        end else if (testname == "flashprog") begin
            test_flashprog;
        end else if (testname == "sensing") begin
            check_boot_to_wait;
            wait_uart("flash: booting\n", 20000);
            wait_uart("SENSING PASS\n", 200000);
`ifndef GL
            $display("[%0t] sensing: %0d RTC alarm triggers, %0d samples into the FIFO, %0d interrupts",
                     $time, n_rtc_trig, n_fifo_push, n_sens_irq);
            if (n_rtc_trig < 3)  fail("fewer than 3 RTC alarm triggers");
            if (n_fifo_push < 3) fail("fewer than 3 samples pushed into the FIFO");
            if (n_sens_irq < 1)  fail("the sensing interrupt never rose");
`endif
        end else begin
            fail("unknown test");
        end
        if (errors == 0) begin
            $display("TEST %0s PASS", testname);
            $display("*** PASSED ***");
        end else begin
            $display("TEST %0s FAIL (%0d errors)", testname, errors);
            $display("*** FAILED ***");
        end
        $finish;
    end

    // overall limit
    initial begin
        #(400_000_000.0);
        $display("[%0t] ERROR: simulation time limit", $time);
        $display("TEST %0s FAIL (time limit)", testname);
        $display("*** FAILED ***");
        $finish;
    end

endmodule
