//=============================================================================
// fir_engine.v -- 16-tap fixed-point FIR engine.
//
// Computes, for a block of n samples with the tap line cleared at the start:
//
//     acc[i] = sum over k = 0..15 of coef[k] * x[i-k],   x[m] = 0 for m < 0
//     y[i]   = sat16( ( clamp32(acc[i]) + 16384 ) >>> 15 )
//
// See docs/kernel_definition.md for the arithmetic (clarifications C1 and C2
// in particular) and docs/fir_engine_sketch.md sections 3 to 5 for this
// structure.
//
// Throughput: one output per clock once the pipeline is full.
// Latency:    9 clocks from issuing a read address to the output word being
//             written (see the stage table below).
// Cycles:     n + 10 from the accepted start to done, which is what
//             CYCLE_CNT reports.
//
//   stage          valid during   what it does
//   issue          state == RUN   drives in_addr
//   vld[0]         +1             in_data is valid; the tap line shifts
//   vld[1]         +2             tap line holds the sample; 16 multiplies
//   vld[2]         +3             products valid; adder tree level 1
//   vld[3]         +4             level 2
//   vld[4]         +5             level 3
//   vld[5]         +6             level 4
//   vld[6]         +7             36-bit sum valid; clamp, round, saturate
//   out_we         +8             the output word is written to OUT_BUF
//
// The accumulator is 36 bits, which is exact: sixteen products of magnitude
// up to 2^30 reach 2^34, and a sign bit makes 36. The clamp to 32 bits then
// happens once, on an exact sum, so nothing ever wraps.
//=============================================================================
`timescale 1ns / 1ps
`default_nettype none

module fir_engine #(
    parameter integer NTAPS      = 16,
    parameter integer ACC_WIDTH  = 36,   // exact for 16 products of up to 2^30
    parameter integer ADDR_WIDTH = 8
) (
    input  wire                      clk,
    input  wire                      rstn,        // active low

    // Control, from the AXI4-Lite register file
    input  wire                      start,       // one-cycle pulse
    input  wire [9:0]                n_samples,   // 1..256
    input  wire [NTAPS*16-1:0]       coef_flat,   // coef[k] = coef_flat[16*k +: 16]

    // Status, to the register file
    output wire                      busy,
    output reg                       done,        // one-cycle pulse
    output reg  [31:0]               cycle_cnt,

    // IN_BUF, port B (read only); in_data is valid one cycle after in_addr
    output wire                      in_en,
    output wire [ADDR_WIDTH-1:0]     in_addr,
    input  wire signed [15:0]        in_data,

    // OUT_BUF, port B (write only)
    output wire                      out_en,
    output reg                       out_we,
    output wire [ADDR_WIDTH-1:0]     out_addr,
    output reg  signed [15:0]        out_data
);

    localparam [1:0] S_IDLE  = 2'd0,
                     S_RUN   = 2'd1,
                     S_DRAIN = 2'd2,
                     S_FIN   = 2'd3;

    // +2147483647 and -2147483648 in 36 bits
    localparam signed [35:0] ACC_MAX = 36'sh07FFFFFFF;
    localparam signed [35:0] ACC_MIN = 36'shF80000000;

    reg  [1:0]  state;
    reg  [9:0]  rd_idx;        // next input index to issue
    reg  [9:0]  wr_idx;        // next output index to write
    reg  [9:0]  n_q;           // block length, latched at the start
    reg  [6:0]  vld;           // one bit per pipeline stage

    reg  signed [15:0] tap  [0:NTAPS-1];
    reg  signed [31:0] prod [0:NTAPS-1];
    reg  signed [32:0] l1   [0:7];
    reg  signed [33:0] l2   [0:3];
    reg  signed [34:0] l3   [0:1];
    reg  signed [35:0] l4;

    wire signed [15:0] coef [0:NTAPS-1];

    integer i;
    genvar  g;

    generate
        for (g = 0; g < NTAPS; g = g + 1) begin : gen_coef
            assign coef[g] = coef_flat[16*g +: 16];
        end
    endgenerate

    wire issue     = (state == S_RUN);
    wire n_ok      = (n_samples >= 10'd1) && (n_samples <= 10'd256);
    wire accept    = (state == S_IDLE) && start && n_ok;
    wire pipe_idle = (vld == 7'd0) && (out_we == 1'b0);

    assign busy     = (state != S_IDLE);
    assign in_en    = issue;
    assign in_addr  = rd_idx[ADDR_WIDTH-1:0];
    assign out_en   = out_we;
    assign out_addr = wr_idx[ADDR_WIDTH-1:0];

    // ---- output stage: clamp to 32 bits, round, shift, saturate ----------
    wire signed [35:0] acc_c = (l4 > ACC_MAX) ? ACC_MAX :
                               (l4 < ACC_MIN) ? ACC_MIN : l4;
    wire signed [35:0] rnd   = acc_c + 36'sd16384;
    wire signed [20:0] sh    = $signed(rnd[35:15]);   // arithmetic >>> 15
    wire signed [15:0] y     = (sh >  21'sd32767) ?  16'sh7FFF :
                               (sh < -21'sd32768) ?  16'sh8000 :
                                                     sh[15:0];

    always @(posedge clk) begin
        if (!rstn) begin
            state     <= S_IDLE;
            rd_idx    <= 10'd0;
            wr_idx    <= 10'd0;
            n_q       <= 10'd256;
            vld       <= 7'd0;
            out_we    <= 1'b0;
            out_data  <= 16'sd0;
            done      <= 1'b0;
            cycle_cnt <= 32'd0;
            l4        <= 36'sd0;
            for (i = 0; i < NTAPS; i = i + 1) begin
                tap[i]  <= 16'sd0;
                prod[i] <= 32'sd0;
            end
            for (i = 0; i < 8; i = i + 1) l1[i] <= 33'sd0;
            for (i = 0; i < 4; i = i + 1) l2[i] <= 34'sd0;
            for (i = 0; i < 2; i = i + 1) l3[i] <= 35'sd0;
        end else begin
            done   <= 1'b0;
            vld    <= {vld[5:0], issue};
            out_we <= vld[6];

            // ---- datapath --------------------------------------------
            if (vld[0]) begin
                tap[0] <= in_data;
                for (i = 1; i < NTAPS; i = i + 1) begin
                    tap[i] <= tap[i-1];
                end
            end

            if (vld[1]) begin
                for (i = 0; i < NTAPS; i = i + 1) begin
                    prod[i] <= coef[i] * tap[i];
                end
            end

            if (vld[2]) begin
                for (i = 0; i < 8; i = i + 1) begin
                    // All operands are signed and the target is one bit
                    // wider, so the addition is evaluated at the target
                    // width with sign extension: no carry is lost.
                    l1[i] <= prod[2*i] + prod[2*i+1];
                end
            end

            if (vld[3]) begin
                for (i = 0; i < 4; i = i + 1) begin
                    l2[i] <= l1[2*i] + l1[2*i+1];
                end
            end

            if (vld[4]) begin
                for (i = 0; i < 2; i = i + 1) begin
                    l3[i] <= l2[2*i] + l2[2*i+1];
                end
            end

            if (vld[5]) begin
                l4 <= l3[0] + l3[1];
            end

            if (vld[6]) begin
                out_data <= y;
            end

            if (out_we) begin
                wr_idx <= wr_idx + 10'd1;
            end

            // ---- cycle counter ----------------------------------------
            if (state != S_IDLE) begin
                if (cycle_cnt != 32'hFFFFFFFF) begin
                    cycle_cnt <= cycle_cnt + 32'd1;
                end
            end

            // ---- control ----------------------------------------------
            case (state)
                S_IDLE: begin
                    if (accept) begin
                        state     <= S_RUN;
                        rd_idx    <= 10'd0;
                        wr_idx    <= 10'd0;
                        n_q       <= n_samples;
                        cycle_cnt <= 32'd0;
                        vld       <= 7'd0;
                        // the filter state is cleared at the start of every
                        // block (clarification C4)
                        for (i = 0; i < NTAPS; i = i + 1) begin
                            tap[i] <= 16'sd0;
                        end
                    end
                end

                S_RUN: begin
                    rd_idx <= rd_idx + 10'd1;
                    if (rd_idx == (n_q - 10'd1)) begin
                        state <= S_DRAIN;
                    end
                end

                S_DRAIN: begin
                    if (pipe_idle) begin
                        state <= S_FIN;
                    end
                end

                S_FIN: begin
                    state <= S_IDLE;
                    done  <= 1'b1;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule

`default_nettype wire
