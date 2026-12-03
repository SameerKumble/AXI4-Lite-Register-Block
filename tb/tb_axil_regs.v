`timescale 1ns/1ps
// Own testbench for rtl/axil_regs.v.
// Tasks axi_write / axi_read drive the channels by the valid/ready rules:
// VALID is raised without waiting for READY, the payload is held until the
// handshake, and each channel runs in its own fork branch so that address
// and data can arrive in any order.
module tb_axil_regs;

    reg         aclk = 1'b0;
    reg         aresetn = 1'b0;
    reg         awvalid = 1'b0;  wire awready;  reg [4:0]  awaddr = 5'd0;
    reg         wvalid  = 1'b0;  wire wready;   reg [31:0] wdata  = 32'd0;  reg [3:0] wstrb = 4'd0;
    wire        bvalid;          reg  bready = 1'b0;  wire [1:0] bresp;
    reg         arvalid = 1'b0;  wire arready;  reg [4:0]  araddr = 5'd0;
    wire        rvalid;          reg  rready = 1'b0;  wire [31:0] rdata;  wire [1:0] rresp;

    axil_regs dut (
        .aclk(aclk), .aresetn(aresetn),
        .awvalid(awvalid), .awready(awready), .awaddr(awaddr), .awprot(3'b000),
        .wvalid(wvalid),   .wready(wready),   .wdata(wdata),   .wstrb(wstrb),
        .bvalid(bvalid),   .bready(bready),   .bresp(bresp),
        .arvalid(arvalid), .arready(arready), .araddr(araddr), .arprot(3'b000),
        .rvalid(rvalid),   .rready(rready),   .rdata(rdata),   .rresp(rresp)
    );

    always #5 aclk = ~aclk;

    localparam [1:0] OKAY = 2'b00, SLVERR = 2'b10;

    integer errors = 0;
    reg [1:0]  got_bresp, got_rresp;
    reg [31:0] got_rdata;

    // aw_wait / w_wait / b_wait: cycles before AWVALID / WVALID / BREADY
    task axi_write(input [4:0] addr, input [31:0] value, input [3:0] strb,
                   input integer aw_wait, input integer w_wait, input integer b_wait);
        begin
            fork
                begin : addr_ch
                    repeat (aw_wait) @(posedge aclk);
                    awaddr <= addr; awvalid <= 1'b1;
                    @(posedge aclk);
                    while (!awready) @(posedge aclk);
                    awvalid <= 1'b0;
                end
                begin : data_ch
                    repeat (w_wait) @(posedge aclk);
                    wdata <= value; wstrb <= strb; wvalid <= 1'b1;
                    @(posedge aclk);
                    while (!wready) @(posedge aclk);
                    wvalid <= 1'b0;
                end
                begin : resp_ch
                    repeat (b_wait) @(posedge aclk);
                    bready <= 1'b1;
                    @(posedge aclk);
                    while (!bvalid) @(posedge aclk);
                    got_bresp = bresp;
                    bready <= 1'b0;
                end
            join
        end
    endtask

    task axi_read(input [4:0] addr, input integer r_wait);
        begin
            araddr <= addr; arvalid <= 1'b1;
            @(posedge aclk);
            while (!arready) @(posedge aclk);
            arvalid <= 1'b0;
            repeat (r_wait) @(posedge aclk);
            rready <= 1'b1;
            @(posedge aclk);
            while (!rvalid) @(posedge aclk);
            got_rdata = rdata;
            got_rresp = rresp;
            rready <= 1'b0;
        end
    endtask

    task check_write(input [4:0] addr, input [31:0] value, input [3:0] strb,
                     input integer aw_wait, input integer w_wait, input integer b_wait,
                     input [1:0] expect_resp);
        begin
            axi_write(addr, value, strb, aw_wait, w_wait, b_wait);
            if (got_bresp !== expect_resp) begin
                errors = errors + 1;
                $display("ERROR: write 0x%h BRESP=%b expected %b", addr, got_bresp, expect_resp);
            end
        end
    endtask

    task check_read(input [4:0] addr, input integer r_wait,
                    input [31:0] expect_data, input [1:0] expect_resp);
        begin
            axi_read(addr, r_wait);
            if (got_rdata !== expect_data || got_rresp !== expect_resp) begin
                errors = errors + 1;
                $display("ERROR: read 0x%h gave %h/%b expected %h/%b",
                         addr, got_rdata, got_rresp, expect_data, expect_resp);
            end
        end
    endtask

    initial begin
        $dumpfile("tb_axil_regs.vcd");
        $dumpvars(0, tb_axil_regs);
        repeat (3) @(posedge aclk);
        aresetn <= 1'b1;
        @(posedge aclk);

        // reset values
        check_read(5'h00, 0, 32'h0,         OKAY);
        check_read(5'h04, 0, 32'h0,         OKAY);
        check_read(5'h08, 0, 32'h0,         OKAY);
        check_read(5'h0C, 0, 32'h41584C31,  OKAY);

        // plain write + read back
        check_write(5'h00, 32'h12345678, 4'b1111, 0, 0, 0, OKAY);
        check_read (5'h00, 0, 32'h12345678, OKAY);
        check_write(5'h04, 32'hCAFEF00D, 4'b1111, 0, 0, 0, OKAY);
        check_read (5'h04, 0, 32'hCAFEF00D, OKAY);

        // byte strobes: 0101 -> bytes 0 and 2 change
        check_write(5'h04, 32'hAABBCCDD, 4'b0101, 0, 0, 0, OKAY);
        check_read (5'h04, 0, 32'hCABBF0DD, OKAY);            // CAFEF00D, bytes 0 and 2 replaced

        // data before address, address before data, late response
        check_write(5'h00, 32'h0000A0A0, 4'b1111, 0, 4, 0, OKAY);
        check_read (5'h00, 0, 32'h0000A0A0, OKAY);
        check_write(5'h04, 32'h0000B0B0, 4'b1111, 4, 0, 0, OKAY);
        check_read (5'h04, 0, 32'h0000B0B0, OKAY);
        check_write(5'h00, 32'h0000C0C0, 4'b1111, 0, 0, 6, OKAY);
        check_read (5'h00, 6, 32'h0000C0C0, OKAY);

        // strobe 0 still counts as a successful write, value unchanged
        check_write(5'h00, 32'hFFFFFFFF, 4'b0000, 0, 0, 0, OKAY);
        check_read (5'h00, 0, 32'h0000C0C0, OKAY);

        // STATUS = successful writes so far: CTRL, DATA, DATA(strobe), A0, B0, C0, strobe-0 = 7
        check_read (5'h08, 0, 32'd7, OKAY);

        // read-only and unmapped: SLVERR, nothing changes
        check_write(5'h08, 32'hFFFFFFFF, 4'b1111, 0, 0, 0, SLVERR);
        check_write(5'h0C, 32'h0,        4'b1111, 0, 0, 0, SLVERR);
        check_write(5'h14, 32'h12345678, 4'b1111, 0, 0, 0, SLVERR);
        check_read (5'h08, 0, 32'd7,        OKAY);
        check_read (5'h0C, 0, 32'h41584C31, OKAY);
        check_read (5'h10, 0, 32'h0, SLVERR);
        check_read (5'h1C, 2, 32'h0, SLVERR);

        repeat (5) @(posedge aclk);
        if (errors == 0) $display("PASSED: tb_axil_regs");
        else             $display("FAILED: %0d error(s)", errors);
        $finish;
    end

    initial begin
        #200000;
        $display("ERROR: timeout");
        $display("FAILED: timeout");
        $finish;
    end
endmodule
