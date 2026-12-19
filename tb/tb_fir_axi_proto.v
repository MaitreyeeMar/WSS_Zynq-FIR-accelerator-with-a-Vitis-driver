//=============================================================================
// tb_fir_axi_proto.v -- protocol and corner-case testbench for the slave.
//
// The vector testbenches prove the arithmetic. This one proves the things
// that make the IP safe to attach to a processor: every address answers
// OKAY, reserved offsets read zero, the error bit means what the register
// map says it means, and a soft reset really resets.
//
//   vvp tb_fir_axi_proto
//=============================================================================
`timescale 1ns / 1ps

`include "fir_regs.vh"

module tb_fir_axi_proto;

    reg         clk = 1'b0;
    reg         rstn = 1'b0;

    reg  [11:0] m_awaddr;
    reg         m_awvalid;
    wire        s_awready;
    reg  [31:0] m_wdata;
    reg  [3:0]  m_wstrb;
    reg         m_wvalid;
    wire        s_wready;
    wire [1:0]  s_bresp;
    wire        s_bvalid;
    reg         m_bready;
    reg  [11:0] m_araddr;
    reg         m_arvalid;
    wire        s_arready;
    wire [31:0] s_rdata;
    wire [1:0]  s_rresp;
    wire        s_rvalid;
    reg         m_rready;
    wire        irq;

    integer axi_errors;
    integer errors;
    integer checks;
    reg [31:0] rd;
    integer i;

    always #5 clk = ~clk;

    fir_accel_top u_dut (
        .s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(m_awaddr), .s_axi_awprot(3'b000),
        .s_axi_awvalid(m_awvalid), .s_axi_awready(s_awready),
        .s_axi_wdata(m_wdata), .s_axi_wstrb(m_wstrb),
        .s_axi_wvalid(m_wvalid), .s_axi_wready(s_wready),
        .s_axi_bresp(s_bresp), .s_axi_bvalid(s_bvalid), .s_axi_bready(m_bready),
        .s_axi_araddr(m_araddr), .s_axi_arprot(3'b000),
        .s_axi_arvalid(m_arvalid), .s_axi_arready(s_arready),
        .s_axi_rdata(s_rdata), .s_axi_rresp(s_rresp),
        .s_axi_rvalid(s_rvalid), .s_axi_rready(m_rready),
        .irq(irq)
    );

    `include "axi_master_tasks.vh"

    task check_eq(input [31:0] got, input [31:0] want, input [8*64:1] what);
        begin
            checks = checks + 1;
            if (got !== want) begin
                $display("FAIL: %0s: read %h, expected %h", what, got, want);
                errors = errors + 1;
            end else begin
                $display("  ok   %0s", what);
            end
        end
    endtask

    task expect_error(input expected, input [8*64:1] what);
        reg [31:0] st;
        begin
            checks = checks + 1;
            axi_read(`FIR_STATUS_OFFSET, st);
            if (((st & 32'h4) != 32'd0) !== expected) begin
                $display("FAIL: %0s: STATUS = %h", what, st);
                errors = errors + 1;
            end else begin
                $display("  ok   %0s", what);
            end
        end
    endtask

    initial begin : main
        errors     = 0;
        checks     = 0;
        axi_errors = 0;
        axi_idle;

        repeat (8) @(posedge clk);
        rstn <= 1'b1;
        repeat (4) @(posedge clk);

        // ---- reset values ------------------------------------------------
        axi_read(`FIR_ID_OFFSET, rd);
        check_eq(rd, `FIR_ID_RESET, "ID reads FIR1");
        axi_read(`FIR_STATUS_OFFSET, rd);
        check_eq(rd, 32'h0000_0000, "STATUS reset value");
        axi_read(`FIR_N_SAMPLES_OFFSET, rd);
        check_eq(rd, 32'h0000_0100, "N_SAMPLES reset value is 256");
        axi_read(`FIR_CYCLE_CNT_OFFSET, rd);
        check_eq(rd, 32'h0000_0000, "CYCLE_CNT reset value");
        axi_read(`FIR_COEF_OFFSET, rd);
        check_eq(rd, 32'h0000_0000, "COEF[0] reset value");

        // ---- write-only and reserved offsets -----------------------------
        axi_read(`FIR_CTRL_OFFSET, rd);
        check_eq(rd, 32'h0000_0000, "CTRL is write only and reads 0");
        axi_read(`FIR_IN_BUF_OFFSET, rd);
        check_eq(rd, 32'h0000_0000, "IN_BUF is write only and reads 0");
        axi_read(12'h05C, rd);
        check_eq(rd, 32'h0000_0000, "reserved 0x05C reads 0");
        axi_read(12'hC00, rd);
        check_eq(rd, 32'h0000_0000, "reserved 0xC00 reads 0");
        axi_read(12'hFFC, rd);
        check_eq(rd, 32'h0000_0000, "reserved 0xFFC reads 0");
        axi_read(`FIR_IRQ_EN_OFFSET, rd);
        check_eq(rd, 32'h0000_0000, "IRQ_EN reads 0 in v1.0");

        // writes to read-only space are ignored and still answer OKAY
        axi_write(`FIR_ID_OFFSET, 32'hDEAD_BEEF);
        axi_read(`FIR_ID_OFFSET, rd);
        check_eq(rd, `FIR_ID_RESET, "a write to ID is ignored");
        axi_write(12'h05C, 32'hDEAD_BEEF);
        axi_read(12'h05C, rd);
        check_eq(rd, 32'h0000_0000, "a write to a reserved offset is ignored");

        // ---- coefficients, with sign extension on read --------------------
        axi_write(`FIR_COEF_OFFSET + 4*3, 32'h0000_FFFF);
        axi_read(`FIR_COEF_OFFSET + 4*3, rd);
        check_eq(rd, 32'hFFFF_FFFF, "COEF[3] = -1 reads back sign-extended");
        axi_write(`FIR_COEF_OFFSET + 4*15, 32'hFFFF_1234);
        axi_read(`FIR_COEF_OFFSET + 4*15, rd);
        check_eq(rd, 32'h0000_1234, "the upper half of a coefficient write is ignored");

        // ---- N_SAMPLES range checking -------------------------------------
        axi_write(`FIR_N_SAMPLES_OFFSET, 32'd64);
        axi_read(`FIR_N_SAMPLES_OFFSET, rd);
        check_eq(rd, 32'd64, "N_SAMPLES accepts 64");
        expect_error(1'b0, "no error after a legal N_SAMPLES");

        axi_write(`FIR_N_SAMPLES_OFFSET, 32'd0);
        expect_error(1'b1, "N_SAMPLES = 0 raises STATUS.error");
        axi_read(`FIR_N_SAMPLES_OFFSET, rd);
        check_eq(rd, 32'd64, "and leaves the previous length in place");
        axi_write(`FIR_CTRL_OFFSET, 32'h4);              // clear error
        expect_error(1'b0, "CTRL.CLR_ERR clears STATUS.error");

        axi_write(`FIR_N_SAMPLES_OFFSET, 32'd257);
        expect_error(1'b1, "N_SAMPLES = 257 raises STATUS.error");
        axi_write(`FIR_CTRL_OFFSET, 32'h4);
        expect_error(1'b0, "cleared again");

        // ---- soft reset ----------------------------------------------------
        axi_write(`FIR_CTRL_OFFSET, 32'h2);
        axi_read(`FIR_N_SAMPLES_OFFSET, rd);
        check_eq(rd, 32'd256, "soft reset restores N_SAMPLES to 256");
        axi_read(`FIR_COEF_OFFSET + 4*3, rd);
        check_eq(rd, 32'd0, "soft reset clears the coefficients");

        // ---- a real run, then start while busy ------------------------------
        for (i = 0; i < 16; i = i + 1) begin
            axi_write(`FIR_COEF_OFFSET + 4*i, 32'h0000_0800);
        end
        axi_write(`FIR_N_SAMPLES_OFFSET, 32'd256);
        for (i = 0; i < 256; i = i + 1) begin
            axi_write(`FIR_IN_BUF_OFFSET + 4*i, 32'h0000_1000);
        end
        axi_write(`FIR_CTRL_OFFSET, 32'h1);              // start

        axi_read(`FIR_STATUS_OFFSET, rd);
        checks = checks + 1;
        if ((rd & 32'h1) == 32'd0) begin
            $display("FAIL: STATUS.busy is not set just after a start (%h)", rd);
            errors = errors + 1;
        end else begin
            $display("  ok   STATUS.busy is set just after a start");
        end

        axi_write(`FIR_CTRL_OFFSET, 32'h1);              // start while busy
        expect_error(1'b1, "a start while busy raises STATUS.error");
        axi_write(`FIR_COEF_OFFSET, 32'h0000_0001);      // config write while busy
        expect_error(1'b1, "a coefficient write while busy keeps the error set");

        // wait for the run to finish
        rd = 32'd0;
        i  = 0;
        while (((rd & 32'h2) == 32'd0) && (i < 10000)) begin
            axi_read(`FIR_STATUS_OFFSET, rd);
            i = i + 1;
        end
        checks = checks + 1;
        if ((rd & 32'h2) == 32'd0) begin
            $display("FAIL: the run never completed");
            errors = errors + 1;
        end else begin
            $display("  ok   the run completed despite the rejected accesses");
        end

        axi_read(`FIR_CYCLE_CNT_OFFSET, rd);
        check_eq(rd, 32'd266, "CYCLE_CNT is n + 10 for a 256-sample block");

        // the coefficient write while busy must have been ignored
        axi_read(`FIR_COEF_OFFSET, rd);
        check_eq(rd, 32'h0000_0800, "the coefficient write while busy was ignored");

        axi_write(`FIR_CTRL_OFFSET, 32'h4);
        expect_error(1'b0, "the error clears after the run");

        // ---- done is cleared by the next start -------------------------------
        axi_write(`FIR_CTRL_OFFSET, 32'd1);
        axi_read(`FIR_STATUS_OFFSET, rd);
        checks = checks + 1;
        if ((rd & 32'h2) != 32'd0) begin
            $display("FAIL: STATUS.done was not cleared by the next start (%h)", rd);
            errors = errors + 1;
        end else begin
            $display("  ok   STATUS.done is cleared by the next start");
        end
        rd = 32'd0;
        i  = 0;
        while (((rd & 32'h2) == 32'd0) && (i < 10000)) begin
            axi_read(`FIR_STATUS_OFFSET, rd);
            i = i + 1;
        end

        // ---- a one-sample block ----------------------------------------------
        axi_write(`FIR_N_SAMPLES_OFFSET, 32'd1);
        axi_write(`FIR_IN_BUF_OFFSET, 32'h0000_7FFF);
        axi_write(`FIR_CTRL_OFFSET, 32'd1);
        rd = 32'd0;
        i  = 0;
        while (((rd & 32'h2) == 32'd0) && (i < 10000)) begin
            axi_read(`FIR_STATUS_OFFSET, rd);
            i = i + 1;
        end
        axi_read(`FIR_CYCLE_CNT_OFFSET, rd);
        check_eq(rd, 32'd11, "CYCLE_CNT is 11 for a one-sample block");
        axi_read(`FIR_OUT_BUF_OFFSET, rd);
        // h[0] = 0x0800 = 2048, x[0] = 32767:
        // (2048*32767 + 16384) >> 15 = 2048
        check_eq(rd, 32'd2048, "a one-sample block gives the expected output");

        errors = errors + axi_errors;
        if (errors == 0) begin
            $display("PASS tb_fir_axi_proto: %0d checks", checks);
        end else begin
            $display("FAIL tb_fir_axi_proto: %0d error(s) out of %0d checks "
                     "(%0d AXI protocol errors)", errors, checks, axi_errors);
        end
        $finish;
    end

    initial begin
        #200_000_000;
        $display("FAIL tb_fir_axi_proto: watchdog timeout");
        $finish;
    end

endmodule
