// AXI4-Lite master, stage P7 part 2.
//
// One transaction at a time: a command arrives on cmd_*, the master runs it
// on the AXI4-Lite bus and reports the result on rsp_*.
//
// States:  IDLE --cmd--> WRITE or READ --B / R taken--> RSP --rsp_ready--> IDLE
//   WRITE: AWVALID and WVALID rise together and each stays until its own READY
//          (aw_done / w_done remember which half is finished); BREADY is
//          raised once both halves are done.
//   READ : ARVALID until ARREADY, then RREADY.
//   RSP  : rsp_valid with rsp_rdata / rsp_err held stable until rsp_ready.
module axil_master (
    input  wire        aclk,
    input  wire        aresetn,     // synchronous, active low (the AXI convention)
    // command in: one transaction per handshake
    input  wire        cmd_valid,
    output wire        cmd_ready,
    input  wire        cmd_write,   // 1: write, 0: read
    input  wire [4:0]  cmd_addr,
    input  wire [31:0] cmd_wdata,
    input  wire [3:0]  cmd_wstrb,
    // response out: one per command
    output wire        rsp_valid,
    input  wire        rsp_ready,
    output wire [31:0] rsp_rdata,   // the read data; 0 after a write
    output wire        rsp_err,     // 1: the slave answered SLVERR or DECERR
    // write address channel
    output wire        awvalid,
    input  wire        awready,
    output wire [4:0]  awaddr,
    output wire [2:0]  awprot,      // always 3'b000
    // write data channel
    output wire        wvalid,
    input  wire        wready,
    output wire [31:0] wdata,
    output wire [3:0]  wstrb,
    // write response channel
    input  wire        bvalid,
    output wire        bready,
    input  wire [1:0]  bresp,
    // read address channel
    output wire        arvalid,
    input  wire        arready,
    output wire [4:0]  araddr,
    output wire [2:0]  arprot,      // always 3'b000
    // read data channel
    input  wire        rvalid,
    output wire        rready,
    input  wire [31:0] rdata,
    input  wire [1:0]  rresp
);
    localparam [1:0] S_IDLE = 2'd0, S_WRITE = 2'd1, S_READ = 2'd2, S_RSP = 2'd3;

    reg [1:0]  state;
    reg        aw_done, w_done, ar_done;   // which address/data handshakes are finished
    reg [4:0]  addr_q;
    reg [31:0] wdata_q;
    reg [3:0]  wstrb_q;
    reg [31:0] rsp_rdata_q;
    reg        rsp_err_q;

    // outputs are pure functions of the state and the flags
    assign cmd_ready = (state == S_IDLE);

    assign awvalid = (state == S_WRITE) && !aw_done;
    assign awaddr  = addr_q;
    assign awprot  = 3'b000;
    assign wvalid  = (state == S_WRITE) && !w_done;
    assign wdata   = wdata_q;
    assign wstrb   = wstrb_q;
    assign bready  = (state == S_WRITE) && aw_done && w_done;

    assign arvalid = (state == S_READ) && !ar_done;
    assign araddr  = addr_q;
    assign arprot  = 3'b000;
    assign rready  = (state == S_READ) && ar_done;

    assign rsp_valid = (state == S_RSP);
    assign rsp_rdata = rsp_rdata_q;
    assign rsp_err   = rsp_err_q;

    always @(posedge aclk) begin
        if (!aresetn) begin
            state       <= S_IDLE;
            aw_done     <= 1'b0;
            w_done      <= 1'b0;
            ar_done     <= 1'b0;
            addr_q      <= 5'd0;
            wdata_q     <= 32'd0;
            wstrb_q     <= 4'd0;
            rsp_rdata_q <= 32'd0;
            rsp_err_q   <= 1'b0;
        end else begin
            case (state)
                S_IDLE: if (cmd_valid) begin          // cmd_ready is 1 here
                    addr_q  <= cmd_addr;
                    wdata_q <= cmd_wdata;
                    wstrb_q <= cmd_wstrb;
                    aw_done <= 1'b0;
                    w_done  <= 1'b0;
                    ar_done <= 1'b0;
                    state   <= cmd_write ? S_WRITE : S_READ;
                end

                S_WRITE: begin
                    if (awvalid && awready) aw_done <= 1'b1;
                    if (wvalid  && wready)  w_done  <= 1'b1;
                    if (bvalid && bready) begin
                        rsp_rdata_q <= 32'd0;
                        rsp_err_q   <= bresp[1];
                        state       <= S_RSP;
                    end
                end

                S_READ: begin
                    if (arvalid && arready) ar_done <= 1'b1;
                    if (rvalid && rready) begin
                        rsp_rdata_q <= rdata;
                        rsp_err_q   <= rresp[1];
                        state       <= S_RSP;
                    end
                end

                S_RSP: if (rsp_ready) state <= S_IDLE;
            endcase
        end
    end
endmodule
