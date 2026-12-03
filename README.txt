# AXI4-Lite: your Verilog Academy capstone

Stage P7 of the Project Spine: https://teaching.dcn.itec.kit.edu/verilog-academy/en/hardware/projects/07-axi-lite

This folder is a small project of its own. Two blocks are specified, and only
their ports are given:

1. `rtl/axil_regs.v`    an AXI4-Lite slave with four registers (the capstone)
2. `rtl/axil_master.v`  an AXI4-Lite master with a simple command port (optional)

For each one you write the design and your own testbench, then you confirm
both with the acceptance test that comes with the kit.

## The order that works

1. Read the specification below and draw the five channels and your state
   machines on paper.
2. Write your testbench first: `tb/tb_axil_regs.v`. A clock, a reset, the
   design, and tasks `axi_write` and `axi_read` that keep the handshake rules.
3. Write the design until your own testbench passes: `make own-regs`
4. Run the acceptance test: `make slave`. When it says PASSED, synthesize the
   design: `make synth-slave`
5. If you want more, build the master in the same order: `make own-master`,
   `make master`, `make synth-master`.

The acceptance tests are in `accept/`. They play the other side of the bus
with random delays and check the protocol at every clock edge. Leave them
as they are; read them when you want to know exactly what they check.

## The rules of every channel (lesson 5.3)

- A transfer happens at a rising edge of `aclk` where VALID and READY are both 1.
- Once VALID is 1, it stays 1, and the payload stays unchanged, until the
  transfer.
- VALID never waits for READY. READY may wait for VALID.
- `aresetn` is synchronous and active low. During reset every VALID output is 0.

## Specification 1: axil_regs (required)

Four 32-bit registers on a 5-bit byte address:

| Address | Name   | Access     | Contents |
|---------|--------|------------|----------|
| 0x00    | CTRL   | read/write | reset value 0 |
| 0x04    | DATA   | read/write | reset value 0 |
| 0x08    | STATUS | read-only  | the number of successful writes since reset |
| 0x0C    | ID     | read-only  | 32'h41584C31 ("AXL1") |
| 0x10 to 0x1C | | not mapped | |

- Write: the address arrives on AW, the data and byte strobes on W. They may
  arrive in either order, in the same cycle, or several cycles apart. Bit i
  of WSTRB enables byte i of WDATA; bytes with a 0 strobe keep their value.
- A write to CTRL or DATA answers BRESP = OKAY (2'b00) and adds 1 to STATUS,
  even when WSTRB is 0.
- A write to STATUS, ID or an address that is not mapped changes nothing and
  answers BRESP = SLVERR (2'b10).
- Read: the address arrives on AR. RDATA is the register's value with
  RRESP = OKAY; an address that is not mapped answers RDATA = 0 with
  RRESP = SLVERR.
- B and R hold their response until BREADY or RREADY takes it.
- AWPROT and ARPROT are inputs you may ignore. The two low address bits are
  0 in every test.

## Specification 2: axil_master (optional)

A command port on one side, AXI4-Lite on the other, one transaction at a time:

- `cmd_valid`/`cmd_ready`: a valid/ready handshake. With `cmd_write` = 1 the
  command is a write of `cmd_wdata` with `cmd_wstrb` to `cmd_addr`, else a
  read of `cmd_addr`. The master takes the command at the handshake; the
  command bus may change right after it.
- The master then runs the transaction: for a write, AW and W (both VALIDs
  rise together, neither waits for a READY) and then B; for a read, AR and
  then R.
- It reports the result on `rsp_valid`/`rsp_ready`, a valid/ready handshake:
  `rsp_rdata` is the read data (0 after a write), `rsp_err` is 1 when the
  slave answered SLVERR or DECERR (bit 1 of BRESP or RRESP).
- No new command is taken until the response has been delivered.
- AWPROT and ARPROT are 3'b000.

## Commands

```
make own-regs      your testbench with your register block
make slave         the acceptance test of the register block
make synth-slave   Yosys: checks for latches and two drivers, then the size
make wave-slave    the acceptance test, then its waveform in GTKWave
                   (make wave-slave VIEWER=surfer opens it in Surfer)
make own-master    your master testbench (with axil_regs as the slave)
make master        the acceptance test of the master
make synth-master  Yosys for the master
make clean         delete build/
```

A test passes when its log says PASSED and has no line with ERROR or FAIL.
The logs and waveforms are in `build/`.

## Without make

Every target is two commands, for example on Windows. Run them in this
folder:

```
mkdir build
iverilog -g2005 -Wall -Wno-timescale -o build/accept_axil_regs.vvp accept/accept_axil_regs.v rtl/axil_regs.v
cd build
vvp -n accept_axil_regs.vvp
cd ..
yosys -s synth/axil_regs.ys
```

## Reading further

- The AXI specification: Arm, "AMBA AXI Protocol Specification" (IHI 0022),
  free to download from the Arm developer website. AXI4-Lite has its own
  chapter.
- In the course: lesson 5.3 (valid/ready), lesson 5.2 (controller and
  datapath), lesson 3.2 (bus-functional tasks), and the Reference entries
  "Template: valid/ready handshake" and "task".
