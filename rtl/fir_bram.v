//=============================================================================
// fir_bram.v -- true dual-port RAM, 256 x 16 by default.
//
// Port A belongs to the AXI4-Lite slave, port B to the FIR engine. Read data
// appears one clock after the address, which the slave's read FSM and the
// engine's pipeline both allow for (docs/fir_engine_sketch.md, sections 4
// and 6).
//
// Written to be inferred as block RAM; if Vivado ever infers distributed RAM
// instead, check the synthesis log before reaching for an XPM macro.
//
// Status: complete. The rest of rtl/ is Week 2.
//=============================================================================
`timescale 1ns / 1ps

module fir_bram #(
    parameter integer DATA_WIDTH = 16,
    parameter integer ADDR_WIDTH = 8
) (
    input  wire                     clk,

    // Port A -- AXI side
    input  wire                     a_en,
    input  wire                     a_we,
    input  wire [ADDR_WIDTH-1:0]    a_addr,
    input  wire [DATA_WIDTH-1:0]    a_din,
    output reg  [DATA_WIDTH-1:0]    a_dout,

    // Port B -- engine side
    input  wire                     b_en,
    input  wire                     b_we,
    input  wire [ADDR_WIDTH-1:0]    b_addr,
    input  wire [DATA_WIDTH-1:0]    b_din,
    output reg  [DATA_WIDTH-1:0]    b_dout
);

    reg [DATA_WIDTH-1:0] mem [0:(1<<ADDR_WIDTH)-1];

    // Read-first on both ports. Software never touches a buffer while the
    // engine is running, so the two ports never address the same word in the
    // same cycle and the collision behaviour does not matter.
    always @(posedge clk) begin
        if (a_en) begin
            if (a_we) begin
                mem[a_addr] <= a_din;
            end
            a_dout <= mem[a_addr];
        end
    end

    always @(posedge clk) begin
        if (b_en) begin
            if (b_we) begin
                mem[b_addr] <= b_din;
            end
            b_dout <= mem[b_addr];
        end
    end

endmodule
