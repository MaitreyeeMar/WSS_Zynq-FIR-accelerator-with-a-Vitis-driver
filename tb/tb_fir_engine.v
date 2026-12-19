//=============================================================================
// tb_fir_engine.v -- self-checking testbench for the FIR engine alone.
//
// Drives the engine from one vector set and compares every output word with
// the golden expected.hex. The input memory models the block RAM, including
// its one-cycle read latency, so the engine is exercised exactly as it will
// be in the IP.
//
//   vvp tb_fir_engine +set=vectors/impulse +n=256 +blocks=1
//
// scripts/run_sim.py reads n and blocks out of each set's meta.json and runs
// every set in turn.
//=============================================================================
`timescale 1ns / 1ps

module tb_fir_engine;

    localparam integer NTAPS = 16;
    localparam integer MAXB  = 100;

    reg                     clk  = 1'b0;
    reg                     rstn = 1'b0;
    reg                     start = 1'b0;
    reg  [9:0]              n_samples = 10'd256;
    reg  [NTAPS*16-1:0]     coef_flat = {(NTAPS*16){1'b0}};

    wire                    busy, done;
    wire [31:0]             cycle_cnt;
    wire                    in_en;
    wire [7:0]              in_addr;
    reg  signed [15:0]      in_data;
    wire                    out_en, out_we;
    wire [7:0]              out_addr;
    wire signed [15:0]      out_data;

    always #5 clk = ~clk;                       // 100 MHz

    fir_engine u_dut (
        .clk(clk), .rstn(rstn), .start(start),
        .n_samples(n_samples), .coef_flat(coef_flat),
        .busy(busy), .done(done), .cycle_cnt(cycle_cnt),
        .in_en(in_en), .in_addr(in_addr), .in_data(in_data),
        .out_en(out_en), .out_we(out_we), .out_addr(out_addr),
        .out_data(out_data)
    );

    // input block RAM model: data one cycle after the address
    reg signed [15:0] xmem [0:255];
    always @(posedge clk) begin
        if (in_en) in_data <= xmem[in_addr];
    end

    // output block RAM model
    reg signed [15:0] ymem [0:255];
    always @(posedge clk) begin
        if (out_we) ymem[out_addr] <= out_data;
    end

    reg [15:0] hall [0:MAXB*NTAPS-1];
    reg [15:0] xall [0:MAXB*256-1];
    reg [15:0] eall [0:MAXB*256-1];

    reg [8*160:1] setdir;
    reg [8*200:1] path;
    integer n, blocks, b, i, k, errors, mismatches, waits;
    reg signed [15:0] got, want;

    initial begin : main
        setdir = "vectors/impulse";
        n      = 256;
        blocks = 1;
        read_plusargs;

        errors     = 0;
        mismatches = 0;

        $sformat(path, "%0s/coefs.hex", setdir);    $readmemh(path, hall);
        $sformat(path, "%0s/input.hex", setdir);    $readmemh(path, xall);
        $sformat(path, "%0s/expected.hex", setdir); $readmemh(path, eall);

        repeat (4) @(posedge clk);
        rstn <= 1'b1;
        repeat (2) @(posedge clk);

        for (b = 0; b < blocks; b = b + 1) begin
            for (k = 0; k < NTAPS; k = k + 1) begin
                coef_flat[16*k +: 16] = hall[b*NTAPS + k];
            end
            for (i = 0; i < 256; i = i + 1) begin
                xmem[i] = 16'hXXXX;                 // only 0..n-1 are written
            end
            for (i = 0; i < n; i = i + 1) begin
                xmem[i] = xall[b*n + i];
            end
            for (i = 0; i < 256; i = i + 1) begin
                ymem[i] = 16'hXXXX;
            end

            n_samples <= n;
            @(posedge clk);
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;

            waits = 0;
            while (!done && waits < 100000) begin
                @(posedge clk);
                waits = waits + 1;
            end
            if (!done) begin
                $display("FAIL: block %0d never finished", b);
                errors = errors + 1;
            end

            // CYCLE_CNT must be n + 10 (docs/fir_engine_sketch.md section 4)
            if (cycle_cnt !== (n + 10)) begin
                $display("FAIL: block %0d cycle_cnt = %0d, expected %0d",
                         b, cycle_cnt, n + 10);
                errors = errors + 1;
            end

            for (i = 0; i < n; i = i + 1) begin
                got  = ymem[i];
                want = eall[b*n + i];
                if (got !== want) begin
                    if (mismatches < 5) begin
                        $display("FAIL: block %0d sample %0d: golden %0d, rtl %0d",
                                 b, i, want, got);
                    end
                    mismatches = mismatches + 1;
                end
            end

            @(posedge clk);
        end

        errors = errors + mismatches;
        if (errors == 0) begin
            $display("PASS tb_fir_engine %0s: %0d block(s) x %0d samples, "
                     "cycle_cnt = %0d", setdir, blocks, n, cycle_cnt);
        end else begin
            $display("FAIL tb_fir_engine %0s: %0d error(s), %0d mismatching "
                     "samples", setdir, errors, mismatches);
        end
        $finish;
    end

    task read_plusargs;
        begin
            if (!$value$plusargs("set=%s", setdir))
                $display("NOTE: no +set=, defaulting to %0s", setdir);
            if (!$value$plusargs("n=%d", n))
                $display("NOTE: no +n=, defaulting to %0d", n);
            if (!$value$plusargs("blocks=%d", blocks))
                $display("NOTE: no +blocks=, defaulting to %0d", blocks);
        end
    endtask

    // watchdog, so a hang fails the run instead of hanging CI
    initial begin
        #200_000_000;
        $display("FAIL tb_fir_engine: watchdog timeout");
        $finish;
    end

endmodule
