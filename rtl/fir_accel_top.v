//=============================================================================
// fir_accel_top.v -- the packaged IP: AXI4-Lite slave + buffers + engine.
//
// This is the module packaged as an IP and dropped into the Zynq block
// design, with its AXI4-Lite slave on an M_AXI_GP port. The structure is the
// diagram in docs/fir_engine_sketch.md section 2.
//
// Both buffers are true dual-port: port A belongs to the slave, port B to
// the engine. Software may not touch a buffer while STATUS.busy is set (the
// slave ignores such accesses and raises STATUS.error), so the two ports
// never contend for the same word.
//=============================================================================
`timescale 1ns / 1ps
`default_nettype none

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

    output wire                                 irq            // stretch goal
);

    localparam integer NTAPS = `FIR_NTAPS;

    wire                 start;
    wire                 soft_reset;
    wire [9:0]           n_samples;
    wire [NTAPS*16-1:0]  coef_flat;
    wire                 busy;
    wire                 done;
    wire [31:0]          cycle_cnt;

    wire                 inbuf_en,  inbuf_we;
    wire [7:0]           inbuf_addr;
    wire [15:0]          inbuf_din;

    wire                 outbuf_en;
    wire [7:0]           outbuf_addr;
    wire [15:0]          outbuf_dout;

    wire                 eng_in_en;
    wire [7:0]           eng_in_addr;
    wire signed [15:0]   eng_in_data;

    wire                 eng_out_en, eng_out_we;
    wire [7:0]           eng_out_addr;
    wire signed [15:0]   eng_out_data;

    // A soft reset is one cycle of synchronous reset to the engine.
    wire engine_rstn = s_axi_aresetn && !soft_reset;

    fir_axi_lite #(
        .C_S_AXI_ADDR_WIDTH (C_S_AXI_ADDR_WIDTH),
        .C_S_AXI_DATA_WIDTH (C_S_AXI_DATA_WIDTH),
        .NTAPS              (NTAPS)
    ) u_slave (
        .s_axi_aclk    (s_axi_aclk),
        .s_axi_aresetn (s_axi_aresetn),
        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awprot  (s_axi_awprot),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arprot  (s_axi_arprot),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),
        .start         (start),
        .soft_reset    (soft_reset),
        .n_samples     (n_samples),
        .coef_flat     (coef_flat),
        .busy          (busy),
        .done          (done),
        .cycle_cnt     (cycle_cnt),
        .inbuf_en      (inbuf_en),
        .inbuf_we      (inbuf_we),
        .inbuf_addr    (inbuf_addr),
        .inbuf_din     (inbuf_din),
        .outbuf_en     (outbuf_en),
        .outbuf_addr   (outbuf_addr),
        .outbuf_dout   (outbuf_dout)
    );

    fir_bram #(.DATA_WIDTH(16), .ADDR_WIDTH(8)) u_inbuf (
        .clk    (s_axi_aclk),
        .a_en   (inbuf_en),
        .a_we   (inbuf_we),
        .a_addr (inbuf_addr),
        .a_din  (inbuf_din),
        .a_dout (),                       // IN_BUF is write only
        .b_en   (eng_in_en),
        .b_we   (1'b0),
        .b_addr (eng_in_addr),
        .b_din  (16'd0),
        .b_dout (eng_in_data)
    );

    fir_bram #(.DATA_WIDTH(16), .ADDR_WIDTH(8)) u_outbuf (
        .clk    (s_axi_aclk),
        .a_en   (outbuf_en),
        .a_we   (1'b0),
        .a_addr (outbuf_addr),
        .a_din  (16'd0),
        .a_dout (outbuf_dout),
        .b_en   (eng_out_en),
        .b_we   (eng_out_we),
        .b_addr (eng_out_addr),
        .b_din  (eng_out_data),
        .b_dout ()                        // the engine never reads OUT_BUF
    );

    fir_engine #(
        .NTAPS      (NTAPS),
        .ACC_WIDTH  (`FIR_ACC_WIDTH),
        .ADDR_WIDTH (8)
    ) u_engine (
        .clk       (s_axi_aclk),
        .rstn      (engine_rstn),
        .start     (start),
        .n_samples (n_samples),
        .coef_flat (coef_flat),
        .busy      (busy),
        .done      (done),
        .cycle_cnt (cycle_cnt),
        .in_en     (eng_in_en),
        .in_addr   (eng_in_addr),
        .in_data   (eng_in_data),
        .out_en    (eng_out_en),
        .out_we    (eng_out_we),
        .out_addr  (eng_out_addr),
        .out_data  (eng_out_data)
    );

    // Tied low until the interrupt stretch goal is implemented. The
    // IRQ_EN / IRQ_STATUS registers are already reserved in the map so that
    // adding it does not reopen the interface freeze.
    assign irq = 1'b0;

endmodule

`default_nettype wire
