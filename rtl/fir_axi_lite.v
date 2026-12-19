//=============================================================================
// fir_axi_lite.v -- AXI4-Lite slave: register file and buffer windows.
//
// Implements docs/register_map.md exactly. The offsets, word counts and
// reset values come from fir_regs.vh, which scripts/check_register_map.py
// keeps identical to the document and to the driver header.
//
// Protocol notes (register map section 3):
//   * one outstanding read and one outstanding write;
//   * READY is asserted in advance and withdrawn once a transfer is taken,
//     and VALID never waits on READY;
//   * every address inside the 4 KB window answers OKAY, so a stray access
//     cannot hang the processor; reserved offsets read 0 and ignore writes;
//   * WSTRB is ignored and the whole 32-bit word is written;
//   * buffer reads take one wait state, because block RAM returns data one
//     cycle after the address. Scalar reads take the same path, so there is
//     one read timing to verify rather than two.
//=============================================================================
`timescale 1ns / 1ps
`default_nettype none

`include "fir_regs.vh"

module fir_axi_lite #(
    parameter integer C_S_AXI_ADDR_WIDTH = 12,
    parameter integer C_S_AXI_DATA_WIDTH = 32,
    parameter integer NTAPS              = 16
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
    input  wire [15:0]                          outbuf_dout
);

    localparam integer AW = C_S_AXI_ADDR_WIDTH;

    // A macro expands to a sized literal, which cannot be part-selected, so
    // the reset value gets a localparam of its own.
    localparam [9:0] N_SAMPLES_RST = `FIR_N_SAMPLES_RESET;

    // ---- write channel ---------------------------------------------------
    reg            awready_r, wready_r, bvalid_r;
    reg            aw_got, w_got;
    reg  [AW-1:0]  awaddr_q;
    reg  [31:0]    wdata_q;

    // ---- read channel ----------------------------------------------------
    reg            arready_r, rvalid_r;
    reg  [AW-1:0]  araddr_q;

    // ---- register file ---------------------------------------------------
    reg  [9:0]     n_samples_q;
    reg            done_q, err_q;
    reg            start_r, soft_reset_r;
    reg  [15:0]    coef_q [0:NTAPS-1];

    integer i;
    genvar  g;

    assign s_axi_awready = awready_r;
    assign s_axi_wready  = wready_r;
    assign s_axi_bvalid  = bvalid_r;
    assign s_axi_bresp   = 2'b00;          // always OKAY
    assign s_axi_arready = arready_r;
    assign s_axi_rvalid  = rvalid_r;
    assign s_axi_rresp   = 2'b00;          // always OKAY

    assign start      = start_r;
    assign soft_reset = soft_reset_r;
    assign n_samples  = n_samples_q;

    generate
        for (g = 0; g < NTAPS; g = g + 1) begin : gen_coef_flat
            assign coef_flat[16*g +: 16] = coef_q[g];
        end
    endgenerate

    // A write takes effect the cycle after both AW and W have been accepted.
    wire        do_write = aw_got && w_got && !bvalid_r;
    wire [11:0] woff     = {awaddr_q[11:2], 2'b00};
    wire [11:0] roff     = {araddr_q[11:2], 2'b00};

    wire wr_coef   = (woff >= `FIR_COEF_OFFSET) &&
                     (woff <  (`FIR_COEF_OFFSET + 4*`FIR_COEF_WORDS));
    wire wr_inbuf  = (woff >= `FIR_IN_BUF_OFFSET) &&
                     (woff <  (`FIR_IN_BUF_OFFSET + 4*`FIR_IN_BUF_WORDS));
    wire rd_coef   = (roff >= `FIR_COEF_OFFSET) &&
                     (roff <  (`FIR_COEF_OFFSET + 4*`FIR_COEF_WORDS));
    wire rd_outbuf = (roff >= `FIR_OUT_BUF_OFFSET) &&
                     (roff <  (`FIR_OUT_BUF_OFFSET + 4*`FIR_OUT_BUF_WORDS));

    // The coefficient window does not start at 0, so the base has to come
    // off before the index is taken. Taking woff[5:2] directly gives
    // (k + 4) mod 16, which rotates the whole coefficient set and is
    // invisible to a readback test, because the read is wrong the same way.
    // vectors/impulse and vectors/impulse_ramp are what catch it.
    wire [3:0]  wr_coef_idx = (woff - `FIR_COEF_OFFSET) >> 2;
    wire [3:0]  rd_coef_idx = (roff - `FIR_COEF_OFFSET) >> 2;
    wire [15:0] coef_rd     = coef_q[rd_coef_idx];

    // IN_BUF writes go straight at the block RAM port, for one cycle.
    assign inbuf_we   = do_write && wr_inbuf && !busy;
    assign inbuf_en   = inbuf_we;
    // IN_BUF and OUT_BUF start at 0x400 and 0x800, both aligned to their own
    // 1 KB size, so the low 8 word-address bits already are the index: no
    // base subtraction is needed here, unlike the coefficients above.
    assign inbuf_addr = awaddr_q[9:2];
    assign inbuf_din  = wdata_q[15:0];

    // OUT_BUF: present the address during the AR handshake so that the data
    // is ready in the next cycle, which is the cycle RVALID is asserted.
    assign outbuf_en   = 1'b1;
    assign outbuf_addr = (arready_r && s_axi_arvalid) ? s_axi_araddr[9:2]
                                                      : araddr_q[9:2];

    // ---- read data mux ---------------------------------------------------
    reg [31:0] rdata_c;

    always @* begin
        rdata_c = 32'd0;
        if (roff == `FIR_STATUS_OFFSET) begin
            rdata_c = {29'd0, err_q, done_q, busy};
        end else if (roff == `FIR_N_SAMPLES_OFFSET) begin
            rdata_c = {22'd0, n_samples_q};
        end else if (roff == `FIR_ID_OFFSET) begin
            rdata_c = `FIR_ID_RESET;
        end else if (roff == `FIR_CYCLE_CNT_OFFSET) begin
            rdata_c = cycle_cnt;
        end else if (rd_coef) begin
            rdata_c = {{16{coef_rd[15]}}, coef_rd};
        end else if (rd_outbuf) begin
            rdata_c = {{16{outbuf_dout[15]}}, outbuf_dout};
        end
        // CTRL, IN_BUF, IRQ_* and every reserved offset read 0.
    end

    assign s_axi_rdata = rdata_c;

    // ---- write channel and register file ---------------------------------
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            awready_r    <= 1'b1;
            wready_r     <= 1'b1;
            bvalid_r     <= 1'b0;
            aw_got       <= 1'b0;
            w_got        <= 1'b0;
            awaddr_q     <= {AW{1'b0}};
            wdata_q      <= 32'd0;
            n_samples_q  <= N_SAMPLES_RST;
            done_q       <= 1'b0;
            err_q        <= 1'b0;
            start_r      <= 1'b0;
            soft_reset_r <= 1'b0;
            for (i = 0; i < NTAPS; i = i + 1) begin
                coef_q[i] <= 16'd0;
            end
        end else begin
            start_r      <= 1'b0;          // one-cycle pulses
            soft_reset_r <= 1'b0;

            if (done) begin
                done_q <= 1'b1;
            end

            // accept the two write channels independently
            if (awready_r && s_axi_awvalid) begin
                awaddr_q  <= s_axi_awaddr;
                aw_got    <= 1'b1;
                awready_r <= 1'b0;
            end
            if (wready_r && s_axi_wvalid) begin
                wdata_q  <= s_axi_wdata;   // WSTRB ignored, see register map 3
                w_got    <= 1'b1;
                wready_r <= 1'b0;
            end

            if (do_write) begin
                aw_got   <= 1'b0;
                w_got    <= 1'b0;
                bvalid_r <= 1'b1;

                if (woff == `FIR_CTRL_OFFSET) begin
                    // order: soft reset, clear error, start
                    if (wdata_q[`FIR_CTRL_SOFT_RESET_BIT]) begin
                        soft_reset_r <= 1'b1;
                        done_q       <= 1'b0;
                        err_q        <= 1'b0;
                        n_samples_q  <= N_SAMPLES_RST;
                        for (i = 0; i < NTAPS; i = i + 1) begin
                            coef_q[i] <= 16'd0;
                        end
                    end
                    if (wdata_q[`FIR_CTRL_CLR_ERR_BIT]) begin
                        err_q <= 1'b0;
                    end
                    if (wdata_q[`FIR_CTRL_START_BIT]) begin
                        if (busy) begin
                            err_q <= 1'b1;         // start while busy
                        end else begin
                            start_r <= 1'b1;
                            done_q  <= 1'b0;       // done is cleared by a start
                        end
                    end
                end else if (woff == `FIR_N_SAMPLES_OFFSET) begin
                    if (busy || (wdata_q == 32'd0) || (wdata_q > 32'd256)) begin
                        err_q <= 1'b1;
                    end else begin
                        n_samples_q <= wdata_q[9:0];
                    end
                end else if (wr_coef) begin
                    if (busy) begin
                        err_q <= 1'b1;
                    end else begin
                        coef_q[wr_coef_idx] <= wdata_q[15:0];
                    end
                end else if (wr_inbuf) begin
                    if (busy) begin
                        err_q <= 1'b1;             // the write itself is gated
                    end
                end
                // every other offset ignores the write and still answers OKAY
            end

            if (bvalid_r && s_axi_bready) begin
                bvalid_r  <= 1'b0;
                awready_r <= 1'b1;
                wready_r  <= 1'b1;
            end
        end
    end

    // ---- read channel ----------------------------------------------------
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            arready_r <= 1'b1;
            rvalid_r  <= 1'b0;
            araddr_q  <= {AW{1'b0}};
        end else begin
            if (arready_r && s_axi_arvalid) begin
                araddr_q  <= s_axi_araddr;
                arready_r <= 1'b0;
                rvalid_r  <= 1'b1;         // one wait state: data next cycle
            end else if (rvalid_r && s_axi_rready) begin
                rvalid_r  <= 1'b0;
                arready_r <= 1'b1;
            end
        end
    end

endmodule

`default_nettype wire
