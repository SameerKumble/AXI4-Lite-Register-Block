// AXI4-Lite register block, stage P7. The specification is in README.txt
// and on the stage page.
//
//   0x00  CTRL    read/write
//   0x04  DATA    read/write
//   0x08  STATUS  read-only: the number of successful writes since reset
//   0x0C  ID      read-only: 32'h41584C31 ("AXL1")
//   0x10 to 0x1C  not mapped: SLVERR
//
// Design idea (controller + datapath, lesson 5.2):
//   write: AW and W are accepted independently and stored (have_aw / have_w).
//          When both are in, ONE cycle later the register is updated and BVALID rises.
//          While a response is pending (or half a write is stored) no new
//          AW/W is accepted, so every write gets exactly one response.
//   read : AR is accepted when R is free; the answer is stored in rdata
//          (registered), so it stays stable even if a write changes the
//          register while RREADY is still 0.
module axil_regs (
    input  wire        aclk,
    input  wire        aresetn,     // synchronous, active low (the AXI convention)
    // write address channel
    input  wire        awvalid,
    output wire        awready,
    input  wire [4:0]  awaddr,
    input  wire [2:0]  awprot,      // not used
    // write data channel
    input  wire        wvalid,
    output wire        wready,
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    // write response channel
    output wire        bvalid,
    input  wire        bready,
    output wire [1:0]  bresp,
    // read address channel
    input  wire        arvalid,
    output wire        arready,
    input  wire [4:0]  araddr,
    input  wire [2:0]  arprot,      // not used
    // read data channel
    output wire        rvalid,
    input  wire        rready,
    output wire [31:0] rdata,
    output wire [1:0]  rresp
);
    localparam [1:0]  OKAY   = 2'b00,
                      SLVERR = 2'b10;
    localparam [31:0] ID_VALUE = 32'h41584C31;   // "AXL1"

    // ---------------- registers ----------------
    reg [31:0] ctrl, data, status;

    // ---------------- write path ----------------
    reg        have_aw, have_w;
    reg [4:0]  aw_q;
    reg [31:0] wdata_q;
    reg [3:0]  wstrb_q;
    reg        bvalid_r;
    reg [1:0]  bresp_r;

    // READY may depend on state: accept only while no response is pending.
    assign awready = !have_aw && !bvalid_r;
    assign wready  = !have_w  && !bvalid_r;
    assign bvalid  = bvalid_r;
    assign bresp   = bresp_r;

    // apply byte strobes: bytes with strobe 0 keep their old value
    function [31:0] merge(input [31:0] old, input [31:0] value, input [3:0] strb);
        integer i;
        begin
            for (i = 0; i < 4; i = i + 1)
                merge[8*i +: 8] = strb[i] ? value[8*i +: 8] : old[8*i +: 8];
        end
    endfunction

    always @(posedge aclk) begin
        if (!aresetn) begin
            ctrl     <= 32'd0;
            data     <= 32'd0;
            status   <= 32'd0;
            have_aw  <= 1'b0;
            have_w   <= 1'b0;
            aw_q     <= 5'd0;
            wdata_q  <= 32'd0;
            wstrb_q  <= 4'd0;
            bvalid_r <= 1'b0;
            bresp_r  <= OKAY;
        end else begin
            // take the address / the data when the handshake happens
            if (awvalid && awready) begin
                have_aw <= 1'b1;
                aw_q    <= awaddr;
            end
            if (wvalid && wready) begin
                have_w  <= 1'b1;
                wdata_q <= wdata;
                wstrb_q <= wstrb;
            end

            // both halves are in: do the write and raise BVALID
            if (have_aw && have_w) begin
                have_aw  <= 1'b0;
                have_w   <= 1'b0;
                bvalid_r <= 1'b1;
                case (aw_q[4:2])
                    3'd0: begin
                        ctrl    <= merge(ctrl, wdata_q, wstrb_q);
                        status  <= status + 32'd1;
                        bresp_r <= OKAY;
                    end
                    3'd1: begin
                        data    <= merge(data, wdata_q, wstrb_q);
                        status  <= status + 32'd1;
                        bresp_r <= OKAY;
                    end
                    default: bresp_r <= SLVERR;   // STATUS, ID, unmapped
                endcase
            end

            // the response is taken
            if (bvalid_r && bready)
                bvalid_r <= 1'b0;
        end
    end

    // ---------------- read path ----------------
    reg        rvalid_r;
    reg [31:0] rdata_r;
    reg [1:0]  rresp_r;

    assign arready = !rvalid_r;
    assign rvalid  = rvalid_r;
    assign rdata   = rdata_r;
    assign rresp   = rresp_r;

    always @(posedge aclk) begin
        if (!aresetn) begin
            rvalid_r <= 1'b0;
            rdata_r  <= 32'd0;
            rresp_r  <= OKAY;
        end else begin
            if (arvalid && arready) begin
                rvalid_r <= 1'b1;
                case (araddr[4:2])
                    3'd0: begin rdata_r <= ctrl;     rresp_r <= OKAY;   end
                    3'd1: begin rdata_r <= data;     rresp_r <= OKAY;   end
                    3'd2: begin rdata_r <= status;   rresp_r <= OKAY;   end
                    3'd3: begin rdata_r <= ID_VALUE; rresp_r <= OKAY;   end
                    default: begin rdata_r <= 32'd0; rresp_r <= SLVERR; end
                endcase
            end else if (rvalid_r && rready) begin
                rvalid_r <= 1'b0;
            end
        end
    end
endmodule
