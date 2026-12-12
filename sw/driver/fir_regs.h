/*============================================================================
 * fir_regs.h -- frozen AXI4-Lite register map, software view.
 *
 * T-1 Zynq FIR accelerator. Interface freeze v1.0.
 *
 * This file, rtl/fir_regs.vh and the symbol table in docs/register_map.md
 * are checked against each other by scripts/check_register_map.py.
 * Change all three or none.
 *==========================================================================*/
#ifndef FIR_REGS_H_
#define FIR_REGS_H_

/* Address decoding ------------------------------------------------------- */
#define FIR_ADDR_WIDTH          12u          /* 4 KB slave window */
#define FIR_DATA_WIDTH          32u

/* Scalar registers ------------------------------------------------------- */
#define FIR_CTRL_OFFSET         0x000u       /* W  */
#define FIR_CTRL_WORDS          1u
#define FIR_CTRL_RESET          0x00000000u

#define FIR_STATUS_OFFSET       0x004u       /* R  */
#define FIR_STATUS_WORDS        1u
#define FIR_STATUS_RESET        0x00000000u

#define FIR_N_SAMPLES_OFFSET    0x008u       /* RW */
#define FIR_N_SAMPLES_WORDS     1u
#define FIR_N_SAMPLES_RESET     0x00000100u  /* 256 */

#define FIR_ID_OFFSET           0x00Cu       /* R  */
#define FIR_ID_WORDS            1u
#define FIR_ID_RESET            0x46495231u  /* "FIR1" */

#define FIR_COEF_OFFSET         0x010u       /* RW, 16 words */
#define FIR_COEF_WORDS          16u
#define FIR_COEF_RESET          0x00000000u

#define FIR_CYCLE_CNT_OFFSET    0x050u       /* R  */
#define FIR_CYCLE_CNT_WORDS     1u
#define FIR_CYCLE_CNT_RESET     0x00000000u

#define FIR_IRQ_EN_OFFSET       0x054u       /* reserved, stretch goal */
#define FIR_IRQ_EN_WORDS        1u
#define FIR_IRQ_EN_RESET        0x00000000u

#define FIR_IRQ_STATUS_OFFSET   0x058u       /* reserved, stretch goal */
#define FIR_IRQ_STATUS_WORDS    1u
#define FIR_IRQ_STATUS_RESET    0x00000000u

/* Buffer windows (block RAM; contents are not reset) --------------------- */
#define FIR_IN_BUF_OFFSET       0x400u       /* W,  256 words */
#define FIR_IN_BUF_WORDS        256u

#define FIR_OUT_BUF_OFFSET      0x800u       /* R,  256 words */
#define FIR_OUT_BUF_WORDS       256u

/* Per-element addresses -------------------------------------------------- */
#define FIR_COEF_ADDR(k)        (FIR_COEF_OFFSET    + 4u * (unsigned)(k))
#define FIR_IN_BUF_ADDR(i)      (FIR_IN_BUF_OFFSET  + 4u * (unsigned)(i))
#define FIR_OUT_BUF_ADDR(i)     (FIR_OUT_BUF_OFFSET + 4u * (unsigned)(i))

/* CTRL bits and masks (write 1 to act; all self-clearing) ---------------- */
#define FIR_CTRL_START_BIT      0u
#define FIR_CTRL_SOFT_RESET_BIT 1u
#define FIR_CTRL_CLR_ERR_BIT    2u
#define FIR_CTRL_START_MSK      (1u << FIR_CTRL_START_BIT)
#define FIR_CTRL_SOFT_RESET_MSK (1u << FIR_CTRL_SOFT_RESET_BIT)
#define FIR_CTRL_CLR_ERR_MSK    (1u << FIR_CTRL_CLR_ERR_BIT)

/* STATUS bits and masks -------------------------------------------------- */
#define FIR_STATUS_BUSY_BIT     0u
#define FIR_STATUS_DONE_BIT     1u
#define FIR_STATUS_ERROR_BIT    2u
#define FIR_STATUS_BUSY_MSK     (1u << FIR_STATUS_BUSY_BIT)
#define FIR_STATUS_DONE_MSK     (1u << FIR_STATUS_DONE_BIT)
#define FIR_STATUS_ERROR_MSK    (1u << FIR_STATUS_ERROR_BIT)

/* Kernel constants ------------------------------------------------------- */
#define FIR_NTAPS               16
#define FIR_NMAX                256
#define FIR_SHIFT               15
#define FIR_ROUND               0x00004000
#define FIR_ACC_WIDTH           36

#endif /* FIR_REGS_H_ */
