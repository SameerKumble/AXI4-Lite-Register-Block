`timescale 1ns/1ps
// Own testbench for rtl/axil_master.v, with axil_regs as the slave.
// A command is sent with a valid/ready handshake, then the response is taken
// and compared with what the register map says.
module tb_axil_master;

    reg         aclk = 1'b0;
    reg         aresetn = 1'b0;
    reg         cmd_valid = 1'b0;  wire cmd_ready;
    reg         cmd_write = 1'b0;
    reg  [4:0]  cmd_addr  = 5'd0;
    reg  [31:0] cmd_wdata = 32'd0;
    reg  [3:0]  cmd_wstrb = 4'd0;
    wire        rsp_valid;  reg rsp_ready = 1'b0;
    wire [31:0] rsp_rdata;
    wire        rsp_err;

    wire        awvalid, awready, wvalid, wready, bvalid, bready;
    wire        arvalid, arready, rvalid, rready;
    wire [4:0]  awaddr, araddr;
    wire [2:0]  awprot, arprot;
    wire [31:0] wdata, rdata;
    wire [3:0]  wstrb;
    wire [1:0]  bresp, rresp;

    axil_master master (
        .aclk(aclk), .aresetn(aresetn),
        .cmd_valid(cmd_valid), .cmd_ready(cmd_ready), .cmd_write(cmd_write),
        .cmd_addr(cmd_addr), .cmd_wdata(cmd_wdata), .cmd_wstrb(cmd_wstrb),
        .rsp_valid(rsp_valid), .rsp_ready(rsp_ready), .rsp_rdata(rsp_rdata), .rsp_err(rsp_err),
        .awvalid(awvalid), .awready(awready), .awaddr(awaddr), .awprot(awprot),
        .wvalid(wvalid), .wready(wready), .wdata(wdata), .wstrb(wstrb),
        .bvalid(bvalid), .bready(bready), .bresp(bresp),
        .arvalid(arvalid), .arready(arready), .araddr(araddr), .arprot(arprot),
        .rvalid(rvalid), .rready(rready), .rdata(rdata), .rresp(rresp)
    );

    axil_regs slave (
        .aclk(aclk), .aresetn(aresetn),
        .awvalid(awvalid), .awready(awready), .awaddr(awaddr), .awprot(awprot),
        .wvalid(wvalid), .wready(wready), .wdata(wdata), .wstrb(wstrb),
        .bvalid(bvalid), .bready(bready), .bresp(bresp),
        .arvalid(arvalid), .arready(arready), .araddr(araddr), .arprot(arprot),
        .rvalid(rvalid), .rready(rready), .rdata(rdata), .rresp(rresp)
    );

    always #5 aclk = ~aclk;

    integer errors = 0;

    // send one command and take its response (rsp_wait = cycles before rsp_ready)
    task command(input write, input [4:0] addr, input [31:0] value, input [3:0] strb,
                 input integer rsp_wait,
                 input [31:0] expect_data, input expect_err);
        begin
            cmd_valid <= 1'b1; cmd_write <= write; cmd_addr <= addr;
            cmd_wdata <= value; cmd_wstrb <= strb;
            @(posedge aclk);
            while (!cmd_ready) @(posedge aclk);
            cmd_valid <= 1'b0;                    // the master has the command now
            cmd_addr  <= 5'h1F; cmd_wdata <= 32'hDEADBEEF; cmd_wstrb <= 4'hF;
            repeat (rsp_wait) @(posedge aclk);
            rsp_ready <= 1'b1;
            @(posedge aclk);
            while (!rsp_valid) @(posedge aclk);
            rsp_ready <= 1'b0;
            if (rsp_rdata !== expect_data || rsp_err !== expect_err) begin
                errors = errors + 1;
                $display("ERROR: %s 0x%h gave %h/err=%b expected %h/err=%b",
                         write ? "write" : "read", addr, rsp_rdata, rsp_err, expect_data, expect_err);
            end
        end
    endtask

    initial begin
        $dumpfile("tb_axil_master.vcd");
        $dumpvars(0, tb_axil_master);
        repeat (3) @(posedge aclk);
        aresetn <= 1'b1;
        @(posedge aclk);

        command(0, 5'h0C, 0, 0, 0, 32'h41584C31, 1'b0);          // read ID
        command(1, 5'h00, 32'h12345678, 4'b1111, 0, 32'h0, 1'b0); // write CTRL
        command(0, 5'h00, 0, 0, 0, 32'h12345678, 1'b0);           // read it back
        command(1, 5'h04, 32'hAABBCCDD, 4'b0101, 3, 32'h0, 1'b0); // strobes, late response
        command(0, 5'h04, 0, 0, 2, 32'h00BB00DD, 1'b0);           // DATA was 0, bytes 0 and 2 set
        command(0, 5'h08, 0, 0, 0, 32'd2, 1'b0);                  // STATUS: two writes so far
        command(1, 5'h08, 32'hFFFFFFFF, 4'b1111, 0, 32'h0, 1'b1); // read-only -> SLVERR
        command(1, 5'h14, 32'h1, 4'b1111, 0, 32'h0, 1'b1);        // unmapped write -> SLVERR
        command(0, 5'h10, 0, 0, 0, 32'h0, 1'b1);                  // unmapped read -> SLVERR
        command(0, 5'h08, 0, 0, 0, 32'd2, 1'b0);                  // failed writes were not counted

        repeat (5) @(posedge aclk);
        if (errors == 0) $display("PASSED: tb_axil_master");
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
