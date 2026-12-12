//=============================================================================
// fir_engine.v -- 16-tap fixed-point FIR engine.
//
// STATUS: Week 1 SKETCH. Ports and the intended structure are frozen here so
// that fir_axi_lite.v and the driver can be written against them; the body is
// Week 2 work. It must not be synthesised as it stands.
//
// What it must compute (docs/kernel_definition.md):
//
//     acc[i] = sum over k = 0..15 of coef[k] * x[i-k],  x[m] = 0 for m < 0
//     y[i]   = sat16( ( clamp32(acc[i]) + 16'h4000 ) >>> 15 )
//
// Structure (docs/fir_engine_sketch.md, sections 3 to 5):
//   * 16 x 16-bit tap line, cleared on every accepted start;
//   * 16 signed 16x16 multipliers, one DSP48E1 each;
//   * 4-level registered adder tree, 33/34/35/36 bits, exact;
//   * clamp to 32 bits, add 0x4000, arithmetic shift right 15, saturate to 16;
//   * one output per clock once the pipeline is full; latency L = 9.
//=============================================================================
`timescale 1ns / 1ps

`include "fir_regs.vh"

module fir_engine #(
    parameter integer NTAPS     = 16,
    parameter integer ACC_WIDTH = 36,   // exact for 16 products of up to 2^30
    parameter integer ADDR_WIDTH = 8
) (
    input  wire                      clk,
    input  wire                      rstn,          // active low, synchronous release

    // Control, from the AXI4-Lite register file
    input  wire                      start,         // one-cycle pulse, only honoured in IDLE
    input  wire [9:0]                n_samples,     // 1..256
    input  wire [NTAPS*16-1:0]       coef_flat,     // coef[k] = coef_flat[16*k +: 16]

    // Status, to the register file
    output wire                      busy,
    output wire                      done,          // one-cycle pulse at the end of a run
    output wire [31:0]               cycle_cnt,     // cleared on start, frozen on done

    // IN_BUF, port B (read only)
    output wire                      in_en,
    output wire [ADDR_WIDTH-1:0]     in_addr,
    input  wire signed [15:0]        in_data,       // valid one cycle after in_addr

    // OUT_BUF, port B (write only)
    output wire                      out_en,
    output wire                      out_we,
    output wire [ADDR_WIDTH-1:0]     out_addr,
    output wire signed [15:0]        out_data
);

    // ------------------------------------------------------------------
    // TODO Week 2, in this order, each checked in simulation before the next:
    //
    //  1. FSM: IDLE -> RUN -> DRAIN -> FINISH -> IDLE (sketch section 5).
    //     RUN issues in_addr 0..n_samples-1, one per cycle, no back-pressure.
    //  2. Tap line: 16 x 16-bit shift register, cleared when a start is
    //     accepted, shifting on every cycle that a sample arrives from the
    //     block RAM.
    //  3. Products: 16 signed multiplies into registers; let Vivado infer the
    //     DSP M register, do not fold the adder into the same expression.
    //  4. Adder tree: levels of 8 / 4 / 2 / 1 adders, widths 33 / 34 / 35 /
    //     36 bits, one register per level.
    //  5. Output stage: clamp the 36-bit sum to signed 32 bits, add 0x4000 in
    //     the wider width, arithmetic shift right 15, saturate to 16 bits.
    //  6. Valid pipeline: a shift register of the same depth as the datapath
    //     generates out_we and out_addr, so the output index can never drift
    //     from the input index.
    //  7. cycle_cnt: clear when a start is accepted, increment while busy,
    //     freeze when busy falls, saturate at 32'hFFFFFFFF.
    //
    // Verify against vectors/ with tb/tb_fir_engine.v before integration.
    // ------------------------------------------------------------------

endmodule
