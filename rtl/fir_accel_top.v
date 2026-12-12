//=============================================================================
// fir_accel_top.v -- the packaged IP: AXI4-Lite slave + buffers + engine.
//
// STATUS: Week 1 SKETCH (structure only; the two submodules are stubs).
//
// This is the module that gets packaged as an IP and dropped into the Zynq
// block design, with its AXI4-Lite slave on an M_AXI_GP port.
//=============================================================================
`timescale 1ns / 1ps

`include "fir_regs.vh"

module fir_accel_top #(
    parameter integer C_S_AXI_ADDR_WIDTH = 12,
    parameter integer C_S_AXI_DATA_WIDTH = 32
) (
    input  wire                                 s_axi_aclk,
    input  wire                                 s_axi_aresetn,

    input  wire [C_S_AXI_ADDR_WIDTH-1:0]        s_axi_awaddr,
    input  wire [2:0]                           s_axi_awprot,
    input  wire                                 s_axi_awvalid,
    output wire                                 s_axi_awready,
    input  wire [C_S_AXI_DATA_WIDTH-1:0]        s_axi_wdata,
    input  wire [(C_S_AXI_DATA_WIDTH/8)-1:0]    s_axi_wstrb,
    input  wire                                 s_axi_wvalid,
    output wire                                 s_axi_wready,
    output wire [1:0]                           s_axi_bresp,
    output wire                                 s_axi_bvalid,
    input  wire                                 s_axi_bready,
    input  wire [C_S_AXI_ADDR_WIDTH-1:0]        s_axi_araddr,
    input  wire [2:0]                           s_axi_arprot,
    input  wire                                 s_axi_arvalid,
    output wire                                 s_axi_arready,
    output wire [C_S_AXI_DATA_WIDTH-1:0]        s_axi_rdata,
    output wire [1:0]                           s_axi_rresp,
    output wire                                 s_axi_rvalid,
    input  wire                                 s_axi_rready,

    output wire                                 irq            // stretch goal, tied low in v1.0
);

    // ------------------------------------------------------------------
    // TODO Week 2: instantiate
    //   fir_axi_lite  slave
    //   fir_bram      inbuf  (port A from the slave, port B to the engine)
    //   fir_bram      outbuf (port A to the slave, port B from the engine)
    //   fir_engine    engine
    // and wire them as drawn in docs/fir_engine_sketch.md section 2.
    //
    // irq stays tied to 0 until the interrupt stretch goal is implemented;
    // the IRQ_EN / IRQ_STATUS registers are already reserved in the map so
    // that adding it does not reopen the interface freeze.
    // ------------------------------------------------------------------

    assign irq = 1'b0;

endmodule
