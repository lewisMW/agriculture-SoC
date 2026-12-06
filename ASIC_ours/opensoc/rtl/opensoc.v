//-----------------------------------------------------------------------------
// opensoc: a small RISC-V system with no third-party processor IP other than
// open-source parts, for the ChipFoundry OpenFrame user area (SKY130).
//
//   u_cpu      hazard3_cpu_1port (Hazard3, Apache-2.0): RV32IMC, machine mode
//              only, debug support, one AHB-Lite master port
//   u_dm       hazard3_dm: RISC-V debug module (no system-bus access)
//   u_dtm      hazard3_jtag_dtm: JTAG transport (TCK domain, own clock crossing
//              to the system clock inside)
//   u_ahb      ahbl_splitter (libfpga): ROM, RAM and the APB bridge
//   u_rom      opensoc_rom: the synthesised boot ROM
//   u_ram      opensoc_ram: DFFRAM512x32 blocks u_ram/u_blk0, u_blk1, ...
//   u_apb_br   ahbl_to_apb (libfpga) and u_apb apb_splitter (libfpga)
//   u_uart     uart_mini (libfpga)
//   u_timer    hazard3_riscv_timer (mtime/mtimecmp, 1 us tick)
//   u_gpio     opensoc_gpio (own): out, output enable, in
//   u_spi      spi_mini (libfpga): the board's SPI flash
//   u_sensing  adc_apb_wrapper_rev2 (the team's sensing peripheral with its ADC
//              and the sar_afe analog macro; its state machine, wrapper and RTC
//              control are the first digital team's files, brought up to today's
//              interfaces: agriculture_soc_main/FSM/wrapper_control.v,
//              Wrapper/adc_apb_wrapper_rev1.v, RTC/rtc_control_v1core.v around
//              RTC/rtc_control.v; no licensed RTC)
//
// Memory map (also in ../README.md):
//   0x0000_0000  boot ROM, 4 kbyte window (the generated table in
//                opensoc_bootrom.v; the rest of the window reads 0)
//   0x2000_0000  RAM, 2 kbyte per DFFRAM512x32 block: 8 kbyte (4 blocks), or
//                4 kbyte (2 blocks) with +define+OPENSOC_RAM_2BLK
//   0x4000_0000  APB, one 4 kbyte slot per peripheral:
//                0x4000_0000 UART, 0x4000_1000 timer, 0x4000_2000 GPIO,
//                0x4000_3000 SPI (flash), 0x4000_4000 sensing peripheral
//   Any other address answers with an AHB error (the processor takes a bus
//   fault), also the unused APB slots 0x4000_5000-0x4000_FFFF.
// Interrupts (Hazard3 external interrupt controller, meiea/meipa):
//   IRQ 0 sensing peripheral, IRQ 1 UART; timer: mip.mtip.
//
// Resets (all asynchronous assertion, release synchronised to clk):
//   por_n      the frame's power-on reset. Resets only the debug module and the
//              JTAG transport (there is no TRST pad), so a debugger stays
//              connected through every other reset.
//   rst_n      the system reset from the wrapper (reset pad AND power-on reset
//              AND NOT FLASH_PROG, already held for 64 clock edges and released
//              in step with clk). It is also the sensing peripheral's nPOR: the
//              RTC time and the 1 Hz divider are cleared by it, as in the
//              present chip, and not by a debugger's reset.
//   (por_n is also asserted by the wrapper after a scan test, until the chip
//   comes out of a reset with scan mode off: opensoc_scan_cfg.v.)
//   rst_n_sys  rst_n AND NOT the debug module's ndmreset: the processor, the bus,
//              the memories' controllers and every peripheral (PRESETn).
//   rst_n_cpu  rst_n_sys AND NOT the debug module's hartreset: the processor.
//-----------------------------------------------------------------------------
`default_nettype none

module opensoc #(
    parameter CLK_MHZ = 10          // system clock in MHz, for the timer's 1 us tick
) (
    input  wire        clk,
    input  wire        por_n,
    input  wire        rst_n,

    // JTAG (to the RISC-V JTAG transport)
    input  wire        tck,
    input  wire        tms,
    input  wire        tdi,
    output wire        tdo,

    // UART
    input  wire        uart_rx,
    output wire        uart_tx,

    // SPI flash
    output wire        flash_csb,
    output wire        flash_sck,
    output wire        flash_mosi,
    input  wire        flash_miso,

    // general-purpose I/O (bit -> pad mapping in the wrapper)
    input  wire [22:0] gpio_in,
    output wire [22:0] gpio_out,
    output wire [22:0] gpio_oe,

    // the ADC's analog inputs, straight through to the sar_afe macro
    input  wire        adc_vinp,
    input  wire        adc_vinn
);

localparam W_ADDR = 32;
localparam W_DATA = 32;

// JTAG IDCODE: version 1, part 0x0001, no JEDEC manufacturer (bits 11:1 zero),
// bit 0 set as IEEE 1149.1 requires.
localparam [31:0] JTAG_IDCODE = 32'h1000_1001;

// ----------------------------------------------------------------------------
// Resets

wire dmihardreset_req;     // from the JTAG transport (TCK domain, one TCK pulse)
wire sys_reset_req;        // debug module dmcontrol.ndmreset (clk domain flop)
wire hart_reset_req;       // debug module dmcontrol.hartreset (clk domain flop)

wire rst_n_dbg;            // debug module
wire rst_n_dmi;            // DMI side of the JTAG transport
wire rst_n_sys;            // bus and peripherals
wire rst_n_cpu;            // processor

hazard3_reset_sync u_rst_dbg (.clk(clk), .rst_n_in(por_n),                                     .rst_n_out(rst_n_dbg));
hazard3_reset_sync u_rst_dmi (.clk(clk), .rst_n_in(por_n & ~dmihardreset_req),                 .rst_n_out(rst_n_dmi));
hazard3_reset_sync u_rst_sys (.clk(clk), .rst_n_in(rst_n & ~sys_reset_req),                    .rst_n_out(rst_n_sys));
hazard3_reset_sync u_rst_cpu (.clk(clk), .rst_n_in(rst_n & ~sys_reset_req & ~hart_reset_req), .rst_n_out(rst_n_cpu));

// ----------------------------------------------------------------------------
// Debug: JTAG transport and debug module

wire        dmi_psel;
wire        dmi_penable;
wire        dmi_pwrite;
wire [8:0]  dmi_paddr;
wire [31:0] dmi_pwdata;
wire [31:0] dmi_prdata;
wire        dmi_pready;
wire        dmi_pslverr;

hazard3_jtag_dtm #(
    .IDCODE (JTAG_IDCODE)
) u_dtm (
    .tck              (tck),
    .trst_n           (por_n),      // TAP reset: power-on (and TMS held high)
    .tms              (tms),
    .tdi              (tdi),
    .tdo              (tdo),
    .dmihardreset_req (dmihardreset_req),
    .clk_dmi          (clk),
    .rst_n_dmi        (rst_n_dmi),
    .dmi_psel         (dmi_psel),
    .dmi_penable      (dmi_penable),
    .dmi_pwrite       (dmi_pwrite),
    .dmi_paddr        (dmi_paddr),
    .dmi_pwdata       (dmi_pwdata),
    .dmi_prdata       (dmi_prdata),
    .dmi_pready       (dmi_pready),
    .dmi_pslverr      (dmi_pslverr)
);

wire        hart_req_halt;
wire        hart_req_halt_on_reset;
wire        hart_req_resume;
wire        hart_halted;
wire        hart_running;
wire [31:0] hart_data0_rdata;
wire [31:0] hart_data0_wdata;
wire        hart_data0_wen;
wire [31:0] hart_instr_data;
wire        hart_instr_data_vld;
wire        hart_instr_data_rdy;
wire        hart_instr_caught_exception;
wire        hart_instr_caught_ebreak;

// system-bus access is not built (HAVE_SBA 0): these are the DM's unused port
/* verilator lint_off UNUSEDSIGNAL */
wire [31:0] sbus_addr;
wire        sbus_write;
wire [1:0]  sbus_size;
wire        sbus_vld;
wire [31:0] sbus_wdata;
/* verilator lint_on UNUSEDSIGNAL */

hazard3_dm #(
    .N_HARTS      (1),
    .HAVE_SBA     (0),
    .NEXT_DM_ADDR (32'h0000_0000)
) u_dm (
    .clk                         (clk),
    .rst_n                       (rst_n_dbg),
    .dmi_psel                    (dmi_psel),
    .dmi_penable                 (dmi_penable),
    .dmi_pwrite                  (dmi_pwrite),
    .dmi_paddr                   (dmi_paddr),
    .dmi_pwdata                  (dmi_pwdata),
    .dmi_prdata                  (dmi_prdata),
    .dmi_pready                  (dmi_pready),
    .dmi_pslverr                 (dmi_pslverr),
    .sys_reset_req               (sys_reset_req),
    .sys_reset_done              (rst_n_sys),
    .hart_reset_req              (hart_reset_req),
    .hart_reset_done             (rst_n_cpu),
    .hart_req_halt               (hart_req_halt),
    .hart_req_halt_on_reset      (hart_req_halt_on_reset),
    .hart_req_resume             (hart_req_resume),
    .hart_halted                 (hart_halted),
    .hart_running                (hart_running),
    .hart_data0_rdata            (hart_data0_rdata),
    .hart_data0_wdata            (hart_data0_wdata),
    .hart_data0_wen              (hart_data0_wen),
    .hart_instr_data             (hart_instr_data),
    .hart_instr_data_vld         (hart_instr_data_vld),
    .hart_instr_data_rdy         (hart_instr_data_rdy),
    .hart_instr_caught_exception (hart_instr_caught_exception),
    .hart_instr_caught_ebreak    (hart_instr_caught_ebreak),
    .sbus_addr                   (sbus_addr),
    .sbus_write                  (sbus_write),
    .sbus_size                   (sbus_size),
    .sbus_vld                    (sbus_vld),
    .sbus_rdy                    (1'b0),
    .sbus_err                    (1'b0),
    .sbus_wdata                  (sbus_wdata),
    .sbus_rdata                  (32'h0)
);

// ----------------------------------------------------------------------------
// Processor

wire [W_ADDR-1:0] cpu_haddr;
wire              cpu_hwrite;
wire [1:0]        cpu_htrans;
wire [2:0]        cpu_hsize;
wire [2:0]        cpu_hburst;
wire [3:0]        cpu_hprot;
wire              cpu_hmastlock;
// outputs of the processor this system does not use (one master, no
// exclusive monitor, no clock gating, no caches, no system-bus access)
/* verilator lint_off UNUSEDSIGNAL */
wire [7:0]        cpu_hmaster;
wire              cpu_hexcl;
/* verilator lint_on UNUSEDSIGNAL */
wire              cpu_hready;
wire              cpu_hresp;
wire [W_DATA-1:0] cpu_hwdata;
wire [W_DATA-1:0] cpu_hrdata;

wire              pwrup_req;
/* verilator lint_off UNUSEDSIGNAL */
wire              cpu_clk_en;
/* verilator lint_on UNUSEDSIGNAL */
wire              unblock_out;
/* verilator lint_off UNUSEDSIGNAL */
wire              fence_i_vld;
wire              fence_d_vld;
wire              cpu_sbus_rdy;
wire              cpu_sbus_err;
wire [31:0]       cpu_sbus_rdata;
/* verilator lint_on UNUSEDSIGNAL */

wire              sensing_irq;
wire              uart_irq;
wire              timer_irq;

hazard3_cpu_1port #(
    .RESET_VECTOR        (32'h0000_0000),   // first word of the boot ROM
    .MTVEC_INIT          (32'h0000_0004),   // trap entry in the ROM, direct mode
    .EXTENSION_A         (0),
    .EXTENSION_C         (1),
    .EXTENSION_E         (0),
    .EXTENSION_M         (1),
    .EXTENSION_ZBA       (0),
    .EXTENSION_ZBB       (0),
    .EXTENSION_ZBC       (0),
    .EXTENSION_ZBKB      (0),
    .EXTENSION_ZBKX      (0),
    .EXTENSION_ZBS       (0),
    .EXTENSION_ZCB       (0),
    .EXTENSION_ZCLSD     (0),
    .EXTENSION_ZCMP      (0),
    .EXTENSION_ZIFENCEI  (1),               // fence.i is legal (debuggers use it)
    .EXTENSION_ZILSD     (0),
    .EXTENSION_XH3BEXTM  (0),
    .EXTENSION_XH3IRQ    (1),               // per-interrupt enable/pending CSRs
    .EXTENSION_XH3PMPM   (0),
    .EXTENSION_XH3POWER  (0),
    .CSR_M_MANDATORY     (1),
    .CSR_M_TRAP          (1),
    .CSR_COUNTER         (0),
    .U_MODE              (0),
    .PMP_REGIONS         (0),
    .DEBUG_SUPPORT       (1),
    .BREAKPOINT_TRIGGERS (0),
    .NUM_IRQS            (2),
    .IRQ_PRIORITY_BITS   (0),
    .MVENDORID_VAL       (32'h0),
    .REDUCED_BYPASS      (0),
    .MULDIV_UNROLL       (1),
    .MUL_FAST            (0),
    .MUL_FASTER          (0),
    .MULH_FAST           (0),
    .FAST_BRANCHCMP      (1),
    .RESET_REGFILE       (0),
    .BRANCH_PREDICTOR    (0),
    .MTVEC_WMASK         (32'hffff_fffd)
) u_cpu (
    .clk                        (clk),
    .clk_always_on              (clk),       // no clock gating
    .rst_n                      (rst_n_cpu),
    .pwrup_req                  (pwrup_req),
    .pwrup_ack                  (pwrup_req), // no power controller: tied back
    .clk_en                     (cpu_clk_en),
    .unblock_out                (unblock_out),
    .unblock_in                 (unblock_out),
    .haddr                      (cpu_haddr),
    .hwrite                     (cpu_hwrite),
    .htrans                     (cpu_htrans),
    .hsize                      (cpu_hsize),
    .hburst                     (cpu_hburst),
    .hprot                      (cpu_hprot),
    .hmastlock                  (cpu_hmastlock),
    .hmaster                    (cpu_hmaster),
    .hexcl                      (cpu_hexcl),
    .hready                     (cpu_hready),
    .hresp                      (cpu_hresp),
    .hexokay                    (1'b1),
    .hwdata                     (cpu_hwdata),
    .hrdata                     (cpu_hrdata),
    .fence_i_vld                (fence_i_vld),
    .fence_d_vld                (fence_d_vld),
    .fence_rdy                  (1'b1),
    .dbg_req_halt               (hart_req_halt),
    .dbg_req_halt_on_reset      (hart_req_halt_on_reset),
    .dbg_req_resume             (hart_req_resume),
    .dbg_halted                 (hart_halted),
    .dbg_running                (hart_running),
    .dbg_data0_rdata            (hart_data0_rdata),
    .dbg_data0_wdata            (hart_data0_wdata),
    .dbg_data0_wen              (hart_data0_wen),
    .dbg_instr_data             (hart_instr_data),
    .dbg_instr_data_vld         (hart_instr_data_vld),
    .dbg_instr_data_rdy         (hart_instr_data_rdy),
    .dbg_instr_caught_exception (hart_instr_caught_exception),
    .dbg_instr_caught_ebreak    (hart_instr_caught_ebreak),
    .dbg_sbus_addr              (32'h0),
    .dbg_sbus_write             (1'b0),
    .dbg_sbus_size              (2'b00),
    .dbg_sbus_vld               (1'b0),
    .dbg_sbus_rdy               (cpu_sbus_rdy),
    .dbg_sbus_err               (cpu_sbus_err),
    .dbg_sbus_wdata             (32'h0),
    .dbg_sbus_rdata             (cpu_sbus_rdata),
    .mhartid_val                (32'h0),
    .eco_version                (4'h0),
    .irq                        ({uart_irq, sensing_irq}),
    .soft_irq                   (1'b0),
    .timer_irq                  (timer_irq)
);

// ----------------------------------------------------------------------------
// AHB-Lite: ROM (port 0), RAM (port 1), APB bridge (port 2)

`ifdef OPENSOC_RAM_2BLK
localparam [31:0] RAM_MASK = 32'hffff_f000;      // 4 kbyte
`else
localparam [31:0] RAM_MASK = 32'hffff_e000;      // 8 kbyte
`endif

// Per-port copies of the address phase. The ROM does not take size, burst,
// protection, lock or write data, and no slave takes burst, protection or
// lock (single transfers only; the processor never locks the bus).
/* verilator lint_off UNUSEDSIGNAL */
wire [2:0]          s_hready_resp;
wire [2:0]          s_hready;
wire [2:0]          s_hresp;
wire [3*W_ADDR-1:0] s_haddr;
wire [2:0]          s_hwrite;
wire [3*2-1:0]      s_htrans;
wire [3*3-1:0]      s_hsize;
wire [3*3-1:0]      s_hburst;
wire [3*4-1:0]      s_hprot;
wire [2:0]          s_hmastlock;
wire [3*W_DATA-1:0] s_hwdata;
wire [3*W_DATA-1:0] s_hrdata;
/* verilator lint_on UNUSEDSIGNAL */

ahbl_splitter #(
    .N_PORTS   (3),
    .W_ADDR    (W_ADDR),
    .W_DATA    (W_DATA),
    .ADDR_MAP  ({32'h4000_0000, 32'h2000_0000, 32'h0000_0000}),
    .ADDR_MASK ({32'hffff_0000, RAM_MASK,      32'hffff_f000})
) u_ahb (
    .clk             (clk),
    .rst_n           (rst_n_sys),
    .src_hready      (cpu_hready),       // top of the fabric: hready_resp tied across
    .src_hready_resp (cpu_hready),
    .src_hresp       (cpu_hresp),
    .src_haddr       (cpu_haddr),
    .src_hwrite      (cpu_hwrite),
    .src_htrans      (cpu_htrans),
    .src_hsize       (cpu_hsize),
    .src_hburst      (cpu_hburst),
    .src_hprot       (cpu_hprot),
    .src_hmastlock   (cpu_hmastlock),
    .src_hwdata      (cpu_hwdata),
    .src_hrdata      (cpu_hrdata),
    .dst_hready      (s_hready),
    .dst_hready_resp (s_hready_resp),
    .dst_hresp       (s_hresp),
    .dst_haddr       (s_haddr),
    .dst_hwrite      (s_hwrite),
    .dst_htrans      (s_htrans),
    .dst_hsize       (s_hsize),
    .dst_hburst      (s_hburst),
    .dst_hprot       (s_hprot),
    .dst_hmastlock   (s_hmastlock),
    .dst_hwdata      (s_hwdata),
    .dst_hrdata      (s_hrdata)
);

opensoc_rom u_rom (
    .clk               (clk),
    .rst_n             (rst_n_sys),
    .ahbls_hready      (s_hready[0]),
    .ahbls_hready_resp (s_hready_resp[0]),
    .ahbls_hresp       (s_hresp[0]),
    .ahbls_haddr       (s_haddr[0*W_ADDR +: W_ADDR]),
    .ahbls_hwrite      (s_hwrite[0]),
    .ahbls_htrans      (s_htrans[0*2 +: 2]),
    .ahbls_hrdata      (s_hrdata[0*W_DATA +: W_DATA])
);

opensoc_ram u_ram (
    .clk               (clk),
    .rst_n             (rst_n_sys),
    .ahbls_hready      (s_hready[1]),
    .ahbls_hready_resp (s_hready_resp[1]),
    .ahbls_hresp       (s_hresp[1]),
    .ahbls_haddr       (s_haddr[1*W_ADDR +: W_ADDR]),
    .ahbls_hwrite      (s_hwrite[1]),
    .ahbls_htrans      (s_htrans[1*2 +: 2]),
    .ahbls_hsize       (s_hsize[1*3 +: 3]),
    .ahbls_hwdata      (s_hwdata[1*W_DATA +: W_DATA]),
    .ahbls_hrdata      (s_hrdata[1*W_DATA +: W_DATA])
);

// ----------------------------------------------------------------------------
// APB bridge and splitter

wire        br_psel;
wire        br_penable;
wire        br_pwrite;
wire [15:0] br_paddr;
wire [31:0] br_pwdata;
wire [31:0] br_prdata;
wire        br_pready;
wire        br_pslverr;

ahbl_to_apb #(
    .W_HADDR (W_ADDR),
    .W_PADDR (16),
    .W_DATA  (W_DATA)
) u_apb_br (
    .clk               (clk),
    .rst_n             (rst_n_sys),
    .ahbls_hready      (s_hready[2]),
    .ahbls_hready_resp (s_hready_resp[2]),
    .ahbls_hresp       (s_hresp[2]),
    .ahbls_haddr       (s_haddr[2*W_ADDR +: W_ADDR]),
    .ahbls_hwrite      (s_hwrite[2]),
    .ahbls_htrans      (s_htrans[2*2 +: 2]),
    .ahbls_hsize       (s_hsize[2*3 +: 3]),
    .ahbls_hburst      (s_hburst[2*3 +: 3]),
    .ahbls_hprot       (s_hprot[2*4 +: 4]),
    .ahbls_hmastlock   (s_hmastlock[2]),
    .ahbls_hwdata      (s_hwdata[2*W_DATA +: W_DATA]),
    .ahbls_hrdata      (s_hrdata[2*W_DATA +: W_DATA]),
    .apbm_paddr        (br_paddr),
    .apbm_psel         (br_psel),
    .apbm_penable      (br_penable),
    .apbm_pwrite       (br_pwrite),
    .apbm_pwdata       (br_pwdata),
    .apbm_pready       (br_pready),
    .apbm_prdata       (br_prdata),
    .apbm_pslverr      (br_pslverr)
);

// APB byte strobes, which ahbl_to_apb does not make: from the transfer's size
// and low address bits, captured under the same condition as the bridge's own
// PADDR register (an AHB address phase to the bridge), so they belong to the
// transfer that PADDR belongs to. The sensing peripheral uses them (partial
// writes); the libfpga peripherals have no strobes and take whole words.
reg  [3:0] br_pstrb;
wire [1:0] br_a10   = s_haddr[2*W_ADDR +: 2];
wire [2:0] br_hsize = s_hsize[2*3 +: 3];
always @(posedge clk or negedge rst_n_sys) begin
    if (!rst_n_sys)
        br_pstrb <= 4'h0;
    else if (s_htrans[2*2+1] && s_hready[2])
        br_pstrb <= (br_hsize == 3'd0) ? (4'b0001 << br_a10) :
                    (br_hsize == 3'd1) ? (br_a10[1] ? 4'b1100 : 4'b0011) :
                                         4'b1111;
end

localparam N_APB = 5;
// the splitter's per-slave PADDR copies are not used: each peripheral gets
// the offset inside its slot (off_paddr, below)
/* verilator lint_off UNUSEDSIGNAL */
wire [N_APB*16-1:0] p_paddr;
/* verilator lint_on UNUSEDSIGNAL */
wire [N_APB-1:0]    p_psel;
wire [N_APB-1:0]    p_penable;
wire [N_APB-1:0]    p_pwrite;
wire [N_APB*32-1:0] p_pwdata;
wire [N_APB-1:0]    p_pready;
wire [N_APB*32-1:0] p_prdata;
wire [N_APB-1:0]    p_pslverr;

apb_splitter #(
    .W_ADDR    (16),
    .W_DATA    (32),
    .N_SLAVES  (N_APB),
    .ADDR_MAP  ({16'h4000, 16'h3000, 16'h2000, 16'h1000, 16'h0000}),
    .ADDR_MASK ({16'hf000, 16'hf000, 16'hf000, 16'hf000, 16'hf000})
) u_apb (
    .apbs_paddr   (br_paddr),
    .apbs_psel    (br_psel),
    .apbs_penable (br_penable),
    .apbs_pwrite  (br_pwrite),
    .apbs_pwdata  (br_pwdata),
    .apbs_pready  (br_pready),
    .apbs_prdata  (br_prdata),
    .apbs_pslverr (br_pslverr),
    .apbm_paddr   (p_paddr),
    .apbm_psel    (p_psel),
    .apbm_penable (p_penable),
    .apbm_pwrite  (p_pwrite),
    .apbm_pwdata  (p_pwdata),
    .apbm_pready  (p_pready),
    .apbm_prdata  (p_prdata),
    .apbm_pslverr (p_pslverr)
);

// Each peripheral sees the offset inside its own 4 kbyte slot (the timer
// decodes all 16 address bits, so the slot number must not reach it).
wire [15:0] off_paddr = {4'h0, br_paddr[11:0]};

// ----------------------------------------------------------------------------
// Peripherals

// 0: UART
// no flow control and no DMA: rts and dreq are left open
/* verilator lint_off PINCONNECTEMPTY */
uart_mini u_uart (
    .clk          (clk),
    .rst_n        (rst_n_sys),
    .apbs_psel    (p_psel[0]),
    .apbs_penable (p_penable[0]),
    .apbs_pwrite  (p_pwrite[0]),
    .apbs_paddr   (off_paddr),
    .apbs_pwdata  (p_pwdata[0*32 +: 32]),
    .apbs_prdata  (p_prdata[0*32 +: 32]),
    .apbs_pready  (p_pready[0]),
    .apbs_pslverr (p_pslverr[0]),
    .rx           (uart_rx),
    .tx           (uart_tx),
    .cts          (1'b0),
    .rts          (),
    .irq          (uart_irq),
    .dreq         ()
);
/* verilator lint_on PINCONNECTEMPTY */

// 1: RISC-V timer, mtime counting microseconds: one tick every CLK_MHZ clocks
localparam W_TICK = (CLK_MHZ > 1) ? $clog2(CLK_MHZ) : 1;
localparam [W_TICK-1:0] TICK_RELOAD = CLK_MHZ - 1;
reg [W_TICK-1:0] tick_ctr;
reg              timer_tick;
always @(posedge clk or negedge rst_n_sys) begin
    if (!rst_n_sys) begin
        tick_ctr   <= {W_TICK{1'b0}};
        timer_tick <= 1'b0;
    end else begin
        if (tick_ctr == {W_TICK{1'b0}})
            tick_ctr <= TICK_RELOAD;
        else
            tick_ctr <= tick_ctr - 1'b1;
        timer_tick <= (tick_ctr == {W_TICK{1'b0}});
    end
end

hazard3_riscv_timer #(
    .TICK_IS_NRZ (0)
) u_timer (
    .clk       (clk),
    .rst_n     (rst_n_sys),
    .paddr     (off_paddr),
    .psel      (p_psel[1]),
    .penable   (p_penable[1]),
    .pwrite    (p_pwrite[1]),
    .pwdata    (p_pwdata[1*32 +: 32]),
    .prdata    (p_prdata[1*32 +: 32]),
    .pready    (p_pready[1]),
    .pslverr   (p_pslverr[1]),
    .dbg_halt  (hart_halted),
    .tick      (timer_tick),
    .timer_irq (timer_irq)
);

// 2: GPIO. Bit 22 is the LED (an output from reset, low); the others are
// inputs after reset.
opensoc_gpio #(
    .W         (23),
    .OUT_RESET (23'h000000),
    .OE_RESET  (23'h400000)
) u_gpio (
    .clk          (clk),
    .rst_n        (rst_n_sys),
    .psel         (p_psel[2]),
    .penable      (p_penable[2]),
    .pwrite       (p_pwrite[2]),
    .paddr        (off_paddr[11:0]),
    .pwdata       (p_pwdata[2*32 +: 32]),
    .prdata       (p_prdata[2*32 +: 32]),
    .pready       (p_pready[2]),
    .pslverr      (p_pslverr[2]),
    .gpio_in      (gpio_in),
    .gpio_out     (gpio_out),
    .gpio_oe      (gpio_oe)
);

// 3: SPI controller for the board's flash (mode 0, chip select under software
// control or automatic)
spi_mini u_spi (
    .clk          (clk),
    .rst_n        (rst_n_sys),
    .apbs_psel    (p_psel[3]),
    .apbs_penable (p_penable[3]),
    .apbs_pwrite  (p_pwrite[3]),
    .apbs_paddr   (off_paddr),
    .apbs_pwdata  (p_pwdata[3*32 +: 32]),
    .apbs_prdata  (p_prdata[3*32 +: 32]),
    .apbs_pready  (p_pready[3]),
    .apbs_pslverr (p_pslverr[3]),
    .sclk         (flash_sck),
    .sdo          (flash_mosi),
    .sdi          (flash_miso),
    .cs_n         (flash_csb)
);

// 4: the sensing peripheral, and its 1 Hz tick. The divider is the one of the
// team's accelerator subsystem: half period in clock cycles from the
// peripheral's rtc_prescale register (reset value for the board's 10 MHz), reset
// by the peripheral's nPOR only, so a system reset does not change the time
// base. Its output clocks the RTC's seconds counter (RTC/rtc_control.v counts on
// CLK1HZ), as in the present chip: a generated clock in the constraints
// (../Cadence/inputs/constraints.sdc), brought onto the test clock in scan mode.
// The RTC needs a tick period of at least 32 clock cycles (rtc_prescale >= 16;
// RTC/rtc_control_v1core.v says why).
wire [31:0] rtc_prescale;
reg  [31:0] clk1hz_ctr;
reg         clk1hz_reg;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        clk1hz_ctr <= 32'd0;
        clk1hz_reg <= 1'b0;
    end else if ({1'b0, clk1hz_ctr} + 33'd1 >= {1'b0, rtc_prescale}) begin
        clk1hz_ctr <= 32'd0;
        clk1hz_reg <= ~clk1hz_reg;
    end else begin
        clk1hz_ctr <= clk1hz_ctr + 32'd1;
    end
end

adc_apb_wrapper_rev2 #(
    .ADDR_WIDTH (12),
    .DATA_WIDTH (32)
) u_sensing (
    .PCLK         (clk),
    .CLK1HZ       (clk1hz_reg),
    .RTC_PRESCALE (rtc_prescale),
    .PRESETn      (rst_n_sys),
    .nPOR         (rst_n),
    .PSEL         (p_psel[4]),
    .PADDR        (off_paddr[11:0]),
    .PENABLE      (p_penable[4]),
    .PWRITE       (p_pwrite[4]),
    .PWDATA       (p_pwdata[4*32 +: 32]),
    .PRDATA       (p_prdata[4*32 +: 32]),
    .PREADY       (p_pready[4]),
    .PSLVERR      (p_pslverr[4]),
    .APBACTIVE    (1'b1),
    .PPROT        (3'b000),
    .PSTRB        (br_pstrb),
    .IRQ          (sensing_irq),
    .ADC_VINP     (adc_vinp),
    .ADC_VINN     (adc_vinn)
);

endmodule

`default_nettype wire
