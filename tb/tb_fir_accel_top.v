//=============================================================================
// tb_fir_accel_top.v -- self-checking testbench for the whole IP.
//
// Drives fir_accel_top through the AXI4-Lite master BFM, performing exactly
// the register sequence the driver performs (docs/register_map.md section 4),
// and compares every output word with the golden expected.hex.
//
//   vvp tb_fir_accel_top +set=vectors/impulse +n=256 +blocks=1
//
// This is the test that covers the slave and the engine together: the
// handshakes, the one-cycle block RAM read latency, sign extension on
// OUT_BUF, and the arithmetic.
//=============================================================================
`timescale 1ns / 1ps

`include "fir_regs.vh"

module tb_fir_accel_top;

    localparam integer NTAPS = 16;
    localparam integer MAXB  = 100;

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

    always #5 clk = ~clk;                       // 100 MHz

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

    reg [15:0] hall [0:MAXB*NTAPS-1];
    reg [15:0] xall [0:MAXB*256-1];
    reg [15:0] eall [0:MAXB*256-1];

    reg [8*160:1] setdir;
    reg [8*200:1] path;
    reg [31:0]    rd;
    integer n, blocks, b, i, k, errors, mismatches, polls;
    reg signed [15:0] got, want;

    initial begin : main
        setdir = "vectors/impulse";
        n      = 256;
        blocks = 1;
        if (!$value$plusargs("set=%s", setdir))
            $display("NOTE: no +set=, defaulting to %0s", setdir);
        if (!$value$plusargs("n=%d", n))
            $display("NOTE: no +n=, defaulting to %0d", n);
        if (!$value$plusargs("blocks=%d", blocks))
            $display("NOTE: no +blocks=, defaulting to %0d", blocks);

        errors     = 0;
        mismatches = 0;
        axi_errors = 0;
        axi_idle;

        $sformat(path, "%0s/coefs.hex", setdir);    $readmemh(path, hall);
        $sformat(path, "%0s/input.hex", setdir);    $readmemh(path, xall);
        $sformat(path, "%0s/expected.hex", setdir); $readmemh(path, eall);

        repeat (8) @(posedge clk);
        rstn <= 1'b1;
        repeat (4) @(posedge clk);

        // fir_init: soft reset, then check the ID
        axi_write(`FIR_CTRL_OFFSET, 32'h0000_0002);
        axi_read(`FIR_ID_OFFSET, rd);
        if (rd !== `FIR_ID_RESET) begin
            $display("FAIL: ID reads %h, expected %h", rd, `FIR_ID_RESET);
            errors = errors + 1;
        end
        axi_read(`FIR_STATUS_OFFSET, rd);
        if (rd !== 32'd0) begin
            $display("FAIL: STATUS after soft reset reads %h, expected 0", rd);
            errors = errors + 1;
        end

        for (b = 0; b < blocks; b = b + 1) begin
            // fir_set_coefs
            for (k = 0; k < NTAPS; k = k + 1) begin
                axi_write(`FIR_COEF_OFFSET + 4*k, {16'd0, hall[b*NTAPS + k]});
            end
            // fir_load
            axi_write(`FIR_N_SAMPLES_OFFSET, n);
            for (i = 0; i < n; i = i + 1) begin
                axi_write(`FIR_IN_BUF_OFFSET + 4*i, {16'd0, xall[b*n + i]});
            end
            // fir_start
            axi_write(`FIR_CTRL_OFFSET, 32'h0000_0001);

            // fir_is_done
            polls = 0;
            rd = 32'd0;
            while (((rd & 32'h2) == 32'd0) && (polls < 10000)) begin
                axi_read(`FIR_STATUS_OFFSET, rd);
                polls = polls + 1;
            end
            if ((rd & 32'h2) == 32'd0) begin
                $display("FAIL: block %0d never set STATUS.done", b);
                errors = errors + 1;
            end
            if ((rd & 32'h4) != 32'd0) begin
                $display("FAIL: block %0d raised STATUS.error", b);
                errors = errors + 1;
            end

            axi_read(`FIR_CYCLE_CNT_OFFSET, rd);
            if (rd !== (n + 10)) begin
                $display("FAIL: block %0d CYCLE_CNT = %0d, expected %0d",
                         b, rd, n + 10);
                errors = errors + 1;
            end

            // fir_read
            for (i = 0; i < n; i = i + 1) begin
                axi_read(`FIR_OUT_BUF_OFFSET + 4*i, rd);
                got  = rd[15:0];
                want = eall[b*n + i];
                if (got !== want) begin
                    if (mismatches < 5) begin
                        $display("FAIL: block %0d sample %0d: golden %0d, rtl %0d",
                                 b, i, want, got);
                    end
                    mismatches = mismatches + 1;
                end
                // OUT_BUF must be sign-extended to 32 bits
                if (rd[31:16] !== {16{got[15]}}) begin
                    if (mismatches < 5) begin
                        $display("FAIL: block %0d sample %0d: OUT_BUF not "
                                 "sign-extended (%h)", b, i, rd);
                    end
                    mismatches = mismatches + 1;
                end
            end
        end

        errors = errors + mismatches + axi_errors;
        if (errors == 0) begin
            $display("PASS tb_fir_accel_top %0s: %0d block(s) x %0d samples "
                     "through AXI4-Lite", setdir, blocks, n);
        end else begin
            $display("FAIL tb_fir_accel_top %0s: %0d error(s) (%0d sample "
                     "mismatches, %0d AXI errors)",
                     setdir, errors, mismatches, axi_errors);
        end
        $finish;
    end

    initial begin
        #2_000_000_000;
        $display("FAIL tb_fir_accel_top: watchdog timeout");
        $finish;
    end

endmodule
