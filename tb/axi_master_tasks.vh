//=============================================================================
// axi_master_tasks.vh -- AXI4-Lite master bus-functional model, as tasks.
//
// Included inside a testbench module that declares these signals:
//
//   reg         clk;
//   reg  [11:0] m_awaddr;  reg m_awvalid;  wire s_awready;
//   reg  [31:0] m_wdata;   reg [3:0] m_wstrb; reg m_wvalid; wire s_wready;
//   wire        s_bvalid;  reg m_bready;    wire [1:0] s_bresp;
//   reg  [11:0] m_araddr;  reg m_arvalid;  wire s_arready;
//   wire [31:0] s_rdata;   wire s_rvalid;  reg m_rready; wire [1:0] s_rresp;
//   integer     axi_errors;
//
// The master drives with non-blocking assignments and samples READY/VALID at
// the clock edge, which is the correct handshake semantics: a transfer
// happens on a rising edge where both are high. It never makes VALID wait on
// READY, so it cannot mask the slave breaking that rule.
//
// Every task counts a protocol error rather than stopping, and checks that
// the response is OKAY: the register map requires that every address inside
// the 4 KB window answers OKAY, so a DECERR or SLVERR here is a failure.
//=============================================================================

task axi_write(input [11:0] addr, input [31:0] data);
    reg aw_done, w_done;
    begin
        @(posedge clk);
        m_awaddr  <= addr;
        m_awvalid <= 1'b1;
        m_wdata   <= data;
        m_wstrb   <= 4'hF;
        m_wvalid  <= 1'b1;

        aw_done = 1'b0;
        w_done  = 1'b0;
        while (!(aw_done && w_done)) begin
            @(posedge clk);
            if (m_awvalid && s_awready) begin
                m_awvalid <= 1'b0;
                aw_done = 1'b1;
            end
            if (m_wvalid && s_wready) begin
                m_wvalid <= 1'b0;
                w_done = 1'b1;
            end
        end

        m_bready <= 1'b1;
        @(posedge clk);
        while (!s_bvalid) @(posedge clk);
        if (s_bresp !== 2'b00) begin
            $display("AXI ERROR: write to %h answered BRESP=%b, expected OKAY",
                     addr, s_bresp);
            axi_errors = axi_errors + 1;
        end
        m_bready <= 1'b0;
    end
endtask

task axi_read(input [11:0] addr, output [31:0] data);
    begin
        @(posedge clk);
        m_araddr  <= addr;
        m_arvalid <= 1'b1;
        m_rready  <= 1'b1;

        @(posedge clk);
        while (!s_arready) @(posedge clk);
        m_arvalid <= 1'b0;

        @(posedge clk);
        while (!s_rvalid) @(posedge clk);
        data = s_rdata;
        if (s_rresp !== 2'b00) begin
            $display("AXI ERROR: read from %h answered RRESP=%b, expected OKAY",
                     addr, s_rresp);
            axi_errors = axi_errors + 1;
        end
        m_rready <= 1'b0;
    end
endtask

task axi_idle;
    begin
        m_awaddr  <= 12'd0;
        m_awvalid <= 1'b0;
        m_wdata   <= 32'd0;
        m_wstrb   <= 4'h0;
        m_wvalid  <= 1'b0;
        m_bready  <= 1'b0;
        m_araddr  <= 12'd0;
        m_arvalid <= 1'b0;
        m_rready  <= 1'b0;
    end
endtask
