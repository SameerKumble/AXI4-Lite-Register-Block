`timescale 1ns/1ps
// Acceptance test for rtl/axil_regs.v (stage P7).
//
// It plays an AXI4-Lite master: the write address and write data arrive in
// every order and with random delays, and the master takes responses late
// at random. Every answer is compared with a model of the register map, and
// a monitor checks the protocol rules of the slave at every clock edge.
//
//   PASSED at the end    your slave does what the specification says
//   ERROR lines          what went wrong, with the simulation time
//   FAILED at the end    the number of errors
//
// Write your own testbench first (tb/tb_axil_regs.v), then use this one to
// confirm. It is long because it is thorough; you do not need to read it to
// pass it.
module accept_axil_regs;

    localparam [1:0]  OKAY = 2'b00, SLVERR = 2'b10;
    localparam [31:0] ID   = 32'h41584C31;

    reg         aclk = 1'b0;
    reg         aresetn = 1'b0;
    reg         awvalid = 1'b0;
    wire        awready;
    reg  [4:0]  awaddr = 5'd0;
    reg         wvalid = 1'b0;
    wire        wready;
    reg  [31:0] wdata = 32'd0;
    reg  [3:0]  wstrb = 4'd0;
    wire        bvalid;
    reg         bready = 1'b0;
    wire [1:0]  bresp;
    reg         arvalid = 1'b0;
    wire        arready;
    reg  [4:0]  araddr = 5'd0;
    wire        rvalid;
    reg         rready = 1'b0;
    wire [31:0] rdata;
    wire [1:0]  rresp;

    axil_regs dut (
        .aclk(aclk), .aresetn(aresetn),
        .awvalid(awvalid), .awready(awready), .awaddr(awaddr), .awprot(3'b000),
        .wvalid(wvalid), .wready(wready), .wdata(wdata), .wstrb(wstrb),
        .bvalid(bvalid), .bready(bready), .bresp(bresp),
        .arvalid(arvalid), .arready(arready), .araddr(araddr), .arprot(3'b000),
        .rvalid(rvalid), .rready(rready), .rdata(rdata), .rresp(rresp)
    );

    always #5 aclk = ~aclk;

    integer errors = 0;
    integer seed   = 7;

    // A random number of cycles, 0 … max.
    function integer pause(input integer max);
        pause = {$random(seed)} % (max + 1);
    endfunction

    // ---------------------------------------------------------------
    // The model: what the registers should hold.
    // ---------------------------------------------------------------
    reg [31:0] m_ctrl = 32'd0, m_data = 32'd0, m_status = 32'd0;

    function [31:0] merge(input [31:0] old, input [31:0] value, input [3:0] strb);
        integer i;
        begin
            for (i = 0; i < 4; i = i + 1)
                merge[8*i +: 8] = strb[i] ? value[8*i +: 8] : old[8*i +: 8];
        end
    endfunction

    // ---------------------------------------------------------------
    // Bus-functional tasks. Each channel runs in its own branch of a
    // fork, so address, data and response may complete in any order.
    // ---------------------------------------------------------------
    reg [1:0]  got_bresp, got_rresp;
    reg [31:0] got_rdata;

    task axi_write(input [4:0] addr, input [31:0] value, input [3:0] strb,
                   input integer aw_wait, input integer w_wait, input integer b_wait);
        begin
            fork
                begin : address
                    repeat (aw_wait) @(posedge aclk);
                    awaddr  <= addr;
                    awvalid <= 1'b1;
                    @(posedge aclk);
                    while (!awready) @(posedge aclk);
                    awvalid <= 1'b0;
                    awaddr  <= $random(seed);          // the bus may change after the handshake
                end
                begin : data
                    repeat (w_wait) @(posedge aclk);
                    wdata  <= value;
                    wstrb  <= strb;
                    wvalid <= 1'b1;
                    @(posedge aclk);
                    while (!wready) @(posedge aclk);
                    wvalid <= 1'b0;
                    wdata  <= $random(seed);
                    wstrb  <= $random(seed);
                end
                begin : response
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

    task axi_read(input [4:0] addr, input integer ar_wait, input integer r_wait);
        begin
            fork
                begin : address
                    repeat (ar_wait) @(posedge aclk);
                    araddr  <= addr;
                    arvalid <= 1'b1;
                    @(posedge aclk);
                    while (!arready) @(posedge aclk);
                    arvalid <= 1'b0;
                    araddr  <= $random(seed);
                end
                begin : response
                    repeat (r_wait) @(posedge aclk);
                    rready <= 1'b1;
                    @(posedge aclk);
                    while (!rvalid) @(posedge aclk);
                    got_rresp = rresp;
                    got_rdata = rdata;
                    rready <= 1'b0;
                end
            join
        end
    endtask

    // ---------------------------------------------------------------
    // Checked transactions: run the bus tasks, then compare with the model.
    // ---------------------------------------------------------------
    task write_check(input [4:0] addr, input [31:0] value, input [3:0] strb,
                     input integer aw_wait, input integer w_wait, input integer b_wait);
        reg [1:0] expect_resp;
        begin
            expect_resp = OKAY;
            case (addr[4:2])
                3'd0: begin m_ctrl = merge(m_ctrl, value, strb); m_status = m_status + 1; end
                3'd1: begin m_data = merge(m_data, value, strb); m_status = m_status + 1; end
                default: expect_resp = SLVERR;
            endcase
            axi_write(addr, value, strb, aw_wait, w_wait, b_wait);
            if (got_bresp !== expect_resp) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: write to 0x%h answered BRESP %b, expected %b", $time, addr, got_bresp, expect_resp);
            end
        end
    endtask

    task read_check(input [4:0] addr, input integer ar_wait, input integer r_wait);
        reg [31:0] expect_data;
        reg [1:0]  expect_resp;
        begin
            expect_resp = OKAY;
            case (addr[4:2])
                3'd0: expect_data = m_ctrl;
                3'd1: expect_data = m_data;
                3'd2: expect_data = m_status;
                3'd3: expect_data = ID;
                default: begin expect_data = 32'd0; expect_resp = SLVERR; end
            endcase
            axi_read(addr, ar_wait, r_wait);
            if (got_rresp !== expect_resp || got_rdata !== expect_data) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: read of 0x%h gave %h with RRESP %b, expected %h with %b",
                         $time, addr, got_rdata, got_rresp, expect_data, expect_resp);
            end
        end
    endtask

    // ---------------------------------------------------------------
    // Hand-driven requests, for the steps in which something happens while
    // a response still waits. Every wait gives up after 100 cycles, so a
    // slave that swallows a request cannot hang the test.
    // ---------------------------------------------------------------
    integer patience;

    // Offer a write, address and data together, until both are taken. BREADY is not touched.
    task offer_write(input [4:0] addr, input [31:0] value);
        begin
            awaddr <= addr;  awvalid <= 1'b1;
            wdata  <= value; wstrb   <= 4'b1111; wvalid <= 1'b1;
            fork
                begin @(posedge aclk); while (!awready) @(posedge aclk); awvalid <= 1'b0; end
                begin @(posedge aclk); while (!wready)  @(posedge aclk); wvalid  <= 1'b0; end
            join
        end
    endtask

    // Offer a read address until it is taken. RREADY is not touched.
    task offer_read(input [4:0] addr);
        begin
            araddr <= addr; arvalid <= 1'b1;
            @(posedge aclk);
            while (!arready) @(posedge aclk);
            arvalid <= 1'b0;
            araddr  <= $random(seed);
        end
    endtask

    // Wait until the slave shows a response; BREADY and RREADY stay as they are.
    task wait_bvalid;
        begin
            patience = 100;
            @(posedge aclk);
            while (bvalid !== 1'b1 && patience > 0) begin patience = patience - 1; @(posedge aclk); end
        end
    endtask

    task wait_rvalid;
        begin
            patience = 100;
            @(posedge aclk);
            while (rvalid !== 1'b1 && patience > 0) begin patience = patience - 1; @(posedge aclk); end
        end
    endtask

    // Take one response from B and compare it.
    task take_b(input [1:0] expect_resp);
        begin
            bready <= 1'b1;
            patience = 100;
            @(posedge aclk);
            while (bvalid !== 1'b1 && patience > 0) begin patience = patience - 1; @(posedge aclk); end
            if (bvalid !== 1'b1) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: a write that was taken got no response on B", $time);
            end else if (bresp !== expect_resp) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: BRESP %b, expected %b", $time, bresp, expect_resp);
            end
            bready <= 1'b0;
        end
    endtask

    // Take one answer from R and compare it.
    task take_r(input [31:0] expect_data, input [1:0] expect_resp);
        begin
            rready <= 1'b1;
            patience = 100;
            @(posedge aclk);
            while (rvalid !== 1'b1 && patience > 0) begin patience = patience - 1; @(posedge aclk); end
            if (rvalid !== 1'b1) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: a read address that was taken got no answer on R", $time);
            end else if (rresp !== expect_resp || rdata !== expect_data) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: read gave %h with RRESP %b, expected %h with %b", $time, rdata, rresp, expect_data, expect_resp);
            end
            rready <= 1'b0;
        end
    endtask

    // ---------------------------------------------------------------
    // Protocol monitor: the slave's side of the rules, at every edge.
    // ---------------------------------------------------------------
    integer    n_aw = 0, n_w = 0, n_b = 0, n_ar = 0, n_r = 0;
    reg        b_waiting = 1'b0, r_waiting = 1'b0;
    reg [1:0]  b_held;
    reg [33:0] r_held;

    always @(posedge aclk) begin
        if (!aresetn) begin
            if (bvalid === 1'b1 || rvalid === 1'b1) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: BVALID or RVALID is 1 during reset", $time);
            end
        end else begin
            if (bvalid !== 1'b0 && bvalid !== 1'b1 || rvalid !== 1'b0 && rvalid !== 1'b1
                || awready !== 1'b0 && awready !== 1'b1 || wready !== 1'b0 && wready !== 1'b1
                || arready !== 1'b0 && arready !== 1'b1) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: a VALID or READY output is x or z", $time);
            end
            if (b_waiting && (bvalid !== 1'b1 || bresp !== b_held)) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: BVALID or BRESP changed before BREADY took the response", $time);
            end
            if (r_waiting && (rvalid !== 1'b1 || {rresp, rdata} !== r_held)) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: RVALID, RDATA or RRESP changed before RREADY took the data", $time);
            end
            if (bvalid === 1'b1 && (n_b >= n_aw || n_b >= n_w)) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: BVALID before both the write address and the write data were taken", $time);
            end
            if (rvalid === 1'b1 && n_r >= n_ar) begin
                errors = errors + 1;
                $display("ERROR at %0d ns: RVALID without a read address", $time);
            end
            if (awvalid && awready) n_aw = n_aw + 1;
            if (wvalid && wready)   n_w  = n_w + 1;
            if (bvalid && bready)   n_b  = n_b + 1;
            if (arvalid && arready) n_ar = n_ar + 1;
            if (rvalid && rready)   n_r  = n_r + 1;
            b_waiting = bvalid && !bready;
            b_held    = bresp;
            r_waiting = rvalid && !rready;
            r_held    = {rresp, rdata};
        end
    end

    // Stop early when the design is far off, so the log stays readable.
    always @(errors)
        if (errors >= 20) begin
            $display("FAILED: stopped after %0d errors", errors);
            $finish;
        end

    // A slave that never answers must not hang the test.
    initial begin
        #400000;
        errors = errors + 1;
        $display("ERROR at %0d ns: timeout, a handshake never completed", $time);
        $display("FAILED: %0d error(s)", errors);
        $finish;
    end

    // ---------------------------------------------------------------
    // The test
    // ---------------------------------------------------------------
    integer i, kind;
    reg [4:0] a;
    reg [31:0] held;

    initial begin
        $dumpfile("accept_axil_regs.vcd");
        $dumpvars(0, accept_axil_regs);
        repeat (3) @(posedge aclk);
        aresetn <= 1'b1;
        @(posedge aclk);

        $display("1. reset values");
        read_check(5'h00, 0, 0);
        read_check(5'h04, 0, 0);
        read_check(5'h08, 0, 0);
        read_check(5'h0C, 0, 0);

        $display("2. write and read back CTRL and DATA");
        write_check(5'h00, 32'h12345678, 4'b1111, 0, 0, 0);
        read_check(5'h00, 0, 0);
        write_check(5'h04, 32'hCAFEF00D, 4'b1111, 0, 0, 0);
        read_check(5'h04, 0, 0);

        $display("3. byte strobes");
        write_check(5'h04, 32'hAABBCCDD, 4'b0101, 0, 0, 0);
        read_check(5'h04, 0, 0);
        write_check(5'h00, 32'h99999999, 4'b1000, 0, 0, 0);
        read_check(5'h00, 0, 0);
        write_check(5'h00, 32'h55555555, 4'b0000, 0, 0, 0);
        read_check(5'h00, 0, 0);

        $display("4. the write address before the data, and the data before the address");
        write_check(5'h00, 32'h0000A0A0, 4'b1111, 0, 4, 0);
        read_check(5'h00, 0, 0);
        write_check(5'h04, 32'h0000B0B0, 4'b1111, 4, 0, 0);
        read_check(5'h04, 0, 0);

        $display("5. responses taken late");
        write_check(5'h00, 32'h0000C0C0, 4'b1111, 0, 0, 6);
        read_check(5'h00, 0, 6);
        read_check(5'h0C, 2, 5);

        $display("6. STATUS counts successful writes");
        read_check(5'h08, 0, 0);

        $display("7. read-only registers answer SLVERR and do not change");
        write_check(5'h08, 32'hFFFFFFFF, 4'b1111, 0, 0, 0);
        read_check(5'h08, 0, 0);
        write_check(5'h0C, 32'h00000000, 4'b1111, 1, 0, 2);
        read_check(5'h0C, 0, 0);

        $display("8. addresses that are not mapped answer SLVERR");
        read_check(5'h10, 0, 0);
        read_check(5'h1C, 1, 3);
        write_check(5'h14, 32'h12345678, 4'b1111, 0, 0, 0);
        read_check(5'h08, 0, 0);

        $display("9. a write and a read of different registers at the same time");
        fork
            write_check(5'h04, 32'h0D0D0D0D, 4'b1111, 1, 2, 1);
            read_check(5'h0C, 0, 3);
        join
        read_check(5'h04, 0, 0);

        $display("10. an answer that waits keeps its value while a write changes the register");
        offer_read(5'h00);                       // CTRL; RREADY is 0, so the answer has to wait
        wait_rvalid;
        held = m_ctrl;
        write_check(5'h00, 32'hE0E0E0E0, 4'b1111, 0, 0, 0);
        take_r(held, OKAY);                      // the value from before the write
        read_check(5'h00, 0, 0);                 // a new read sees the new value
        offer_read(5'h08);                       // the same for STATUS, which the write counts up
        wait_rvalid;
        held = m_status;
        write_check(5'h04, 32'h0E0E0E0E, 4'b1111, 0, 0, 0);
        take_r(held, OKAY);
        read_check(5'h08, 0, 0);

        $display("11. a second write while the response to the first one still waits");
        m_ctrl   = 32'h11112222;
        m_data   = 32'h33334444;
        m_status = m_status + 2;
        offer_write(5'h00, 32'h11112222);        // taken; BREADY is 0, so its response has to wait
        wait_bvalid;
        fork
            offer_write(5'h04, 32'h33334444);    // the slave may take it now or after the first response
            begin
                repeat (4) @(posedge aclk);
                take_b(OKAY);                    // the response to the first write
                take_b(OKAY);                    // and one more: every write gets its own
            end
        join
        read_check(5'h00, 0, 0);
        read_check(5'h04, 0, 0);
        read_check(5'h08, 0, 0);

        $display("12. a second read address while the answer to the first one still waits");
        offer_read(5'h0C);                       // ID; RREADY is 0
        wait_rvalid;
        fork
            offer_read(5'h00);                   // CTRL
            begin
                repeat (4) @(posedge aclk);
                take_r(ID, OKAY);                // the first answer, unchanged
                take_r(m_ctrl, OKAY);            // and the second one
            end
        join

        $display("13. 300 random transactions with random delays");
        for (i = 0; i < 300; i = i + 1) begin
            a    = {$random(seed)} % 8 * 4;
            kind = {$random(seed)} % 2;
            if (kind == 0)
                write_check(a, $random(seed), $random(seed), pause(3), pause(3), pause(3));
            else
                read_check(a, pause(3), pause(3));
        end

        repeat (5) @(posedge aclk);
        if (errors == 0) $display("PASSED: axil_regs meets the specification");
        else             $display("FAILED: %0d error(s)", errors);
        $finish;
    end

endmodule
