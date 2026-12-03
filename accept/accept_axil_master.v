`timescale 1ns/1ps
// Acceptance test for rtl/axil_master.v (stage P7, part 2).
//
// It sends commands to your master and plays the AXI4-Lite slave on the
// other side: a memory of six words at 0x00 … 0x14, and two addresses, 0x18
// and 0x1C, that answer SLVERR. The slave takes its time at random. In one
// mode it raises AWREADY and WREADY only when both AWVALID and WVALID are 1,
// as real slaves may; a master that waits for one ready before it raises the
// other valid gets stuck there. A monitor checks the master's side of the
// protocol rules at every clock edge.
//
//   PASSED at the end    your master does what the specification says
//   ERROR lines          what went wrong, with the simulation time
//   FAILED at the end    the number of errors
module accept_axil_master;

    localparam [1:0] OKAY = 2'b00, SLVERR = 2'b10;

    reg         aclk = 1'b0;
    reg         aresetn = 1'b0;
    reg         cmd_valid = 1'b0;
    wire        cmd_ready;
    reg         cmd_write = 1'b0;
    reg  [4:0]  cmd_addr = 5'd0;
    reg  [31:0] cmd_wdata = 32'd0;
    reg  [3:0]  cmd_wstrb = 4'd0;
    wire        rsp_valid;
    reg         rsp_ready = 1'b0;
    wire [31:0] rsp_rdata;
    wire        rsp_err;
    wire        awvalid, wvalid, bready, arvalid, rready;
    reg         awready = 1'b0, wready = 1'b0, bvalid = 1'b0, arready = 1'b0, rvalid = 1'b0;
    wire [4:0]  awaddr, araddr;
    wire [2:0]  awprot, arprot;
    wire [31:0] wdata;
    wire [3:0]  wstrb;
    reg  [1:0]  bresp = 2'b00, rresp = 2'b00;
    reg  [31:0] rdata = 32'd0;

    axil_master dut (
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

    always #5 aclk = ~aclk;

    integer errors = 0;
    integer seed   = 11;

    // A random number of cycles, 0 … max.
    function integer pause(input integer max);
        pause = {$random(seed)} % (max + 1);
    endfunction

    function [31:0] merge(input [31:0] old, input [31:0] value, input [3:0] strb);
        integer i;
        begin
            for (i = 0; i < 4; i = i + 1)
                merge[8*i +: 8] = strb[i] ? value[8*i +: 8] : old[8*i +: 8];
        end
    endfunction

    // ---------------------------------------------------------------
    // The slave: memory and timing
    // ---------------------------------------------------------------
    reg [31:0] mem [0:5];
    reg        both_first = 1'b1;   // 1: AWREADY and WREADY only once both valids are 1
    reg        have_aw = 1'b0, have_w = 1'b0;
    reg  [4:0] got_addr;
    reg [31:0] got_data;
    reg  [3:0] got_strb;
    integer    b_wait = 0, r_wait = 0;
    reg        r_pending = 1'b0;
    reg  [4:0] r_addr;
    integer    k;
    reg        go;

    initial for (k = 0; k < 6; k = k + 1) mem[k] = 32'h1000_0000 * (k + 1);

    always @(posedge aclk) begin
        if (!aresetn) begin
            awready <= 1'b0; wready <= 1'b0; bvalid <= 1'b0;
            arready <= 1'b0; rvalid <= 1'b0;
            have_aw <= 1'b0; have_w <= 1'b0; r_pending <= 1'b0;
        end else begin
            // write address and data: take each one, in either mode
            if (awvalid && awready) begin have_aw <= 1'b1; got_addr <= awaddr; end
            if (wvalid && wready)   begin have_w  <= 1'b1; got_data <= wdata; got_strb <= wstrb; end
            if (both_first) begin
                // both readies rise together, and only once both valids are there
                go = awvalid && wvalid && !have_aw && !have_w && !(awvalid && awready) && pause(2) != 0;
                awready <= go;
                wready  <= go;
            end else begin
                awready <= !have_aw && !(awvalid && awready) && pause(2) != 0;
                wready  <= !have_w  && !(wvalid && wready)   && pause(2) != 0;
            end

            // write response, a few cycles after both halves are in
            if (have_aw && have_w && !bvalid) begin
                if (b_wait > 0) b_wait <= b_wait - 1;
                else begin
                    bvalid <= 1'b1;
                    if (got_addr[4:2] >= 3'd6) bresp <= SLVERR;
                    else begin
                        bresp <= OKAY;
                        mem[got_addr[4:2]] <= merge(mem[got_addr[4:2]], got_data, got_strb);
                    end
                end
            end
            if (bvalid && bready) begin
                bvalid  <= 1'b0;
                have_aw <= 1'b0;
                have_w  <= 1'b0;
                b_wait  <= pause(3);
            end

            // read address, then data a few cycles later
            arready <= !r_pending && !(arvalid && arready) && pause(2) != 0;
            if (arvalid && arready) begin
                r_pending <= 1'b1;
                r_addr    <= araddr;
                r_wait    <= pause(3);
            end
            if (r_pending && !rvalid) begin
                if (r_wait > 0) r_wait <= r_wait - 1;
                else begin
                    rvalid <= 1'b1;
                    if (r_addr[4:2] >= 3'd6) begin rresp <= SLVERR; rdata <= 32'd0; end
                    else                     begin rresp <= OKAY;   rdata <= mem[r_addr[4:2]]; end
                end
            end
            if (rvalid && rready) begin
                rvalid    <= 1'b0;
                r_pending <= 1'b0;
            end
        end
    end

    // ---------------------------------------------------------------
    // Protocol monitor: the master's side of the rules, at every edge.
    // ---------------------------------------------------------------
    integer    n_aw = 0, n_w = 0, n_b = 0, n_ar = 0, n_r = 0, n_wcmd = 0, n_rcmd = 0, n_rsp = 0;
    reg        aw_waiting = 1'b0, w_waiting = 1'b0, ar_waiting = 1'b0, rsp_waiting = 1'b0;
    reg  [4:0] aw_held, ar_held;
    reg [35:0] w_held;
    reg [32:0] rsp_held;

    always @(posedge aclk) begin
        if (!aresetn) begin
            if (awvalid === 1'b1 || wvalid === 1'b1 || arvalid === 1'b1 || rsp_valid === 1'b1) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: a VALID output is 1 during reset", $time);
            end
        end else begin
            if (awvalid !== 1'b0 && awvalid !== 1'b1 || wvalid !== 1'b0 && wvalid !== 1'b1
                || arvalid !== 1'b0 && arvalid !== 1'b1 || bready !== 1'b0 && bready !== 1'b1
                || rready !== 1'b0 && rready !== 1'b1 || cmd_ready !== 1'b0 && cmd_ready !== 1'b1
                || rsp_valid !== 1'b0 && rsp_valid !== 1'b1) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: a VALID or READY output is x or z", $time);
            end
            if (aw_waiting && (awvalid !== 1'b1 || awaddr !== aw_held)) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: AWVALID or AWADDR changed before AWREADY", $time);
            end
            if (w_waiting && (wvalid !== 1'b1 || {wstrb, wdata} !== w_held)) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: WVALID, WDATA or WSTRB changed before WREADY", $time);
            end
            if (ar_waiting && (arvalid !== 1'b1 || araddr !== ar_held)) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: ARVALID or ARADDR changed before ARREADY", $time);
            end
            if (rsp_waiting && (rsp_valid !== 1'b1 || {rsp_err, rsp_rdata} !== rsp_held)) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: rsp_valid, rsp_rdata or rsp_err changed before rsp_ready", $time);
            end
            if (n_aw - n_b > 1 || n_w - n_b > 1 || n_ar - n_r > 1 || (n_aw > n_b && n_ar > n_r)) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: more than one transaction at a time", $time);
            end
            if (rsp_valid === 1'b1 && n_rsp >= n_b + n_r && bvalid !== 1'b1 && rvalid !== 1'b1) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: rsp_valid before the slave answered", $time);
            end
            if (awprot !== 3'b000 || arprot !== 3'b000) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: AWPROT and ARPROT must be 3'b000", $time);
            end
            if (awvalid && awready) n_aw = n_aw + 1;
            if (wvalid && wready)   n_w  = n_w + 1;
            if (bvalid && bready)   n_b  = n_b + 1;
            if (arvalid && arready) n_ar = n_ar + 1;
            if (rvalid && rready)   n_r  = n_r + 1;
            if (cmd_valid && cmd_ready && cmd_write)  n_wcmd = n_wcmd + 1;
            if (cmd_valid && cmd_ready && !cmd_write) n_rcmd = n_rcmd + 1;
            if (n_aw > n_wcmd || n_w > n_wcmd || n_ar > n_rcmd) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: a transaction on the bus that no command asked for", $time);
            end
            if (rsp_valid && rsp_ready) n_rsp = n_rsp + 1;
            aw_waiting  = awvalid && !awready;
            aw_held     = awaddr;
            w_waiting   = wvalid && !wready;
            w_held      = {wstrb, wdata};
            ar_waiting  = arvalid && !arready;
            ar_held     = araddr;
            rsp_waiting = rsp_valid && !rsp_ready;
            rsp_held    = {rsp_err, rsp_rdata};
        end
    end

    // ---------------------------------------------------------------
    // Commands: send one, take its response, compare with the model.
    // ---------------------------------------------------------------
    reg [31:0] model [0:5];
    initial for (k = 0; k < 6; k = k + 1) model[k] = 32'h1000_0000 * (k + 1);

    task run(input write, input [4:0] addr, input [31:0] value, input [3:0] strb,
             input integer cmd_wait, input integer rsp_wait);
        reg [31:0] expect_data;
        reg        expect_err;
        begin
            expect_err  = (addr[4:2] >= 3'd6);
            expect_data = 32'd0;
            if (!write && !expect_err) expect_data = model[addr[4:2]];
            if (write && !expect_err)  model[addr[4:2]] = merge(model[addr[4:2]], value, strb);

            repeat (cmd_wait) @(posedge aclk);
            cmd_valid <= 1'b1;
            cmd_write <= write;
            cmd_addr  <= addr;
            cmd_wdata <= value;
            cmd_wstrb <= strb;
            @(posedge aclk);
            while (!cmd_ready) @(posedge aclk);
            cmd_valid <= 1'b0;
            cmd_write <= $random(seed);            // the command bus may change now
            cmd_addr  <= $random(seed);
            cmd_wdata <= $random(seed);
            cmd_wstrb <= $random(seed);

            repeat (rsp_wait) @(posedge aclk);
            rsp_ready <= 1'b1;
            @(posedge aclk);
            while (!rsp_valid) @(posedge aclk);
            rsp_ready <= 1'b0;
            if (rsp_err !== expect_err || rsp_rdata !== expect_data) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: %0s 0x%h answered rsp_rdata %h, rsp_err %b; expected %h, %b",
                         $time, write ? "write to" : "read of", addr, rsp_rdata, rsp_err, expect_data, expect_err);
            end
        end
    endtask

    // Stop early when the design is far off, so the log stays readable.
    always @(errors)
        if (errors >= 20) begin
            $display("FAILED: stopped after %0d errors", errors);
            $finish;
        end

    // A master that gets stuck must not hang the test.
    initial begin
        #400000;
        errors = errors + 1;
        $display("ERROR at %0d ns: timeout, the master got stuck (is a VALID waiting for a READY?)", $time);
        $display("FAILED: %0d error(s)", errors);
        $finish;
    end

    // ---------------------------------------------------------------
    // The test
    // ---------------------------------------------------------------
    integer i;

    initial begin
        $dumpfile("accept_axil_master.vcd");
        $dumpvars(0, accept_axil_master);
        repeat (3) @(posedge aclk);
        aresetn <= 1'b1;
        @(posedge aclk);

        $display("1. reads and writes, with a slave that waits for both AWVALID and WVALID");
        both_first = 1'b1;
        run(0, 5'h00, 0, 0, 0, 0);
        run(1, 5'h00, 32'hCAFEF00D, 4'b1111, 0, 0);
        run(0, 5'h00, 0, 0, 0, 0);
        run(1, 5'h04, 32'hAABBCCDD, 4'b0101, 0, 0);
        run(0, 5'h04, 0, 0, 0, 0);

        $display("2. errors from the slave reach rsp_err");
        run(0, 5'h18, 0, 0, 0, 0);
        run(1, 5'h1C, 32'h12345678, 4'b1111, 0, 0);
        run(0, 5'h14, 0, 0, 0, 0);

        $display("3. a slave that takes address and data separately");
        both_first = 1'b0;
        run(1, 5'h08, 32'h01020304, 4'b1111, 0, 0);
        run(0, 5'h08, 0, 0, 0, 0);

        $display("4. responses taken late");
        run(0, 5'h0C, 0, 0, 0, 5);
        run(1, 5'h10, 32'hFFFF0000, 4'b1100, 2, 4);
        run(0, 5'h10, 0, 0, 1, 3);

        $display("5. 300 random commands with random delays");
        for (i = 0; i < 300; i = i + 1) begin
            both_first = $random(seed);
            run($random(seed), {$random(seed)} % 8 * 4, $random(seed), $random(seed), pause(3), pause(3));
        end

        repeat (5) @(posedge aclk);
        if (errors == 0) $display("PASSED: axil_master meets the specification");
        else             $display("FAILED: %0d error(s)", errors);
        $finish;
    end

endmodule
