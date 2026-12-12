//=============================================================================
// fir_regs.vh -- frozen AXI4-Lite register map, RTL view.
//
// T-1 Zynq FIR accelerator. Interface freeze v1.0.
//
// This file, sw/driver/fir_regs.h and the symbol table in
// docs/register_map.md are checked against each other by
// scripts/check_register_map.py. Change all three or none.
//=============================================================================
`ifndef FIR_REGS_VH_
`define FIR_REGS_VH_

// Address decoding -----------------------------------------------------------
`define FIR_ADDR_WIDTH        12            // 4 KB slave window
`define FIR_DATA_WIDTH        32

// Scalar registers -----------------------------------------------------------
`define FIR_CTRL_OFFSET       12'h000
`define FIR_CTRL_WORDS        1
`define FIR_CTRL_RESET        32'h00000000

`define FIR_STATUS_OFFSET     12'h004
`define FIR_STATUS_WORDS      1
`define FIR_STATUS_RESET      32'h00000000

`define FIR_N_SAMPLES_OFFSET  12'h008
`define FIR_N_SAMPLES_WORDS   1
`define FIR_N_SAMPLES_RESET   32'h00000100   // 256

`define FIR_ID_OFFSET         12'h00C
`define FIR_ID_WORDS          1
`define FIR_ID_RESET          32'h46495231   // "FIR1"

`define FIR_COEF_OFFSET       12'h010
`define FIR_COEF_WORDS        16
`define FIR_COEF_RESET        32'h00000000

`define FIR_CYCLE_CNT_OFFSET  12'h050
`define FIR_CYCLE_CNT_WORDS   1
`define FIR_CYCLE_CNT_RESET   32'h00000000

`define FIR_IRQ_EN_OFFSET     12'h054       // reserved for the stretch goal
`define FIR_IRQ_EN_WORDS      1
`define FIR_IRQ_EN_RESET      32'h00000000

`define FIR_IRQ_STATUS_OFFSET 12'h058       // reserved for the stretch goal
`define FIR_IRQ_STATUS_WORDS  1
`define FIR_IRQ_STATUS_RESET  32'h00000000

// Buffer windows (block RAM; contents are not reset) --------------------------
`define FIR_IN_BUF_OFFSET     12'h400
`define FIR_IN_BUF_WORDS      256

`define FIR_OUT_BUF_OFFSET    12'h800
`define FIR_OUT_BUF_WORDS     256

// CTRL bits (write 1 to act; all self-clearing) --------------------------------
`define FIR_CTRL_START_BIT      0
`define FIR_CTRL_SOFT_RESET_BIT 1
`define FIR_CTRL_CLR_ERR_BIT    2

// STATUS bits ------------------------------------------------------------------
`define FIR_STATUS_BUSY_BIT   0
`define FIR_STATUS_DONE_BIT   1
`define FIR_STATUS_ERROR_BIT  2

// Kernel constants -------------------------------------------------------------
`define FIR_NTAPS             16
`define FIR_NMAX              256
`define FIR_SHIFT             15
`define FIR_ROUND             32'h00004000
`define FIR_ACC_WIDTH         36            // exact: 16 products of up to 2^30

`endif // FIR_REGS_VH_
