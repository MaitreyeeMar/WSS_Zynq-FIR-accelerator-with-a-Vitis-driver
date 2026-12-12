//=============================================================================
// fir_axi_lite.v -- AXI4-Lite slave: register file and buffer windows.
//
// STATUS: Week 1 SKETCH. Port list frozen; body is Week 2.
//
// The map it implements is docs/register_map.md, whose offsets, word counts
// and reset values are in fir_regs.vh and are cross-checked against the
// document and the driver header by scripts/check_register_map.py.
//=============================================================================
`timescale 1ns / 1ps

`include "fir_regs.vh"

module fir_axi_lite #(
    parameter integer C_S_AXI_ADDR_WIDTH = 12,     // 4 KB window
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer NTAPS              = 16
) (
    // AXI4-Lite slave
    input  wire                                 s_axi_aclk,
    input  wire                                 s_axi_aresetn,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]        s_axi_awaddr,
    input  wire [2:0]                           s_axi_awprot,
    input  wire                                 s_axi_awvalid,
    output wire                                 s_axi_awready,

    input  wire [C_S_AXI_DATA_WIDTH-1:0]        s_axi_wdata,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0]    s_axi_wstrb,   // ignored, see map section 3
    input  wire                                 s_axi_wvalid,
    output wire                                 s_axi_wready,

    output wire [1:0]                           s_axi_bresp,   // always OKAY
    output wire                                 s_axi_bvalid,
    input  wire                                 s_axi_bready,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]        s_axi_araddr,
    input  wire [2:0]                           s_axi_arprot,
    input  wire                                 s_axi_arvalid,
    output wire                                 s_axi_arready,

    output wire [C_S_AXI_DATA_WIDTH-1:0]        s_axi_rdata,
    output wire [1:0]                           s_axi_rresp,   // always OKAY
    output wire                                 s_axi_rvalid,
    input  wire                                 s_axi_rready,

    // To and from the engine
    output wire                                 start,
    output wire                                 soft_reset,
    output wire [9:0]                           n_samples,
    output wire [NTAPS*16-1:0]                  coef_flat,
    input  wire                                 busy,
    input  wire                                 done,
    input  wire [31:0]                          cycle_cnt,

    // IN_BUF port A (write), OUT_BUF port A (read)
    output wire                                 inbuf_en,
    output wire                                 inbuf_we,
    output wire [7:0]                           inbuf_addr,
    output wire [15:0]                          inbuf_din,

    output wire                                 outbuf_en,
    output wire [7:0]                           outbuf_addr,
    input  wire [15:0]                          outbuf_dout   // one cycle after the address
);

    // ------------------------------------------------------------------
    // TODO Week 2:
    //
    //  * Write channel: accept AW and W together, decode, apply, answer B
    //    with OKAY. Never assert READY before the slave can complete.
    //  * Read channel: register AR, then one wait state for buffer reads
    //    (block RAM latency is one clock -- this is the shifted-by-one-word
    //    pitfall in the brief), then RDATA with RVALID held until RREADY.
    //  * Decode exactly the symbols in fir_regs.vh; everything else inside
    //    the 4 KB window reads 0 and ignores writes, and always answers OKAY
    //    so that a stray access cannot hang the processor.
    //  * STATUS.error: start while busy; any write to N_SAMPLES, COEF or
    //    IN_BUF while busy; N_SAMPLES written as 0 or above 256. Sticky,
    //    cleared by CTRL.CLR_ERR or soft reset.
    //  * ID reads back `FIR_ID_RESET.
    //  * OUT_BUF reads are sign-extended to 32 bits; COEF reads likewise.
    //
    // Simulate against AMD's AXI Verification IP before the board.
    // ------------------------------------------------------------------

endmodule
