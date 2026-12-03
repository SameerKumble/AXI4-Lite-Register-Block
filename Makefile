# Verilog Academy, stage P7: an AXI4-Lite register block and an AXI4-Lite master.
#
#   make own-regs      your testbench tb/tb_axil_regs.v with rtl/axil_regs.v
#   make slave         the acceptance test of rtl/axil_regs.v
#   make synth-slave   synthesize rtl/axil_regs.v with Yosys: checks and size
#   make wave-slave    the acceptance test, then its waveform in GTKWave
#                      (make wave-slave VIEWER=surfer uses Surfer instead)
#
#   make own-master    your testbench tb/tb_axil_master.v with both designs
#   make master        the acceptance test of rtl/axil_master.v
#   make synth-master  synthesize rtl/axil_master.v
#   make wave-master   the acceptance test, then its waveform
#
#   make clean         delete build/

IVERILOG := iverilog -g2005 -Wall -Wno-timescale
VVP      := vvp -n
VIEWER   ?= gtkwave

.PHONY: own-regs own-master slave master wave-slave wave-master synth-slave synth-master clean

# $(call run,name,sources): compile and simulate in build/, so the waveform
# lands there too. It passes when the log says PASSED and no line has ERROR
# or FAIL.
define run
	@mkdir -p build
	$(IVERILOG) -o build/$(1).vvp $(2)
	@cd build && $(VVP) $(1).vvp | tee $(1).log
	@if grep -q PASSED build/$(1).log && ! grep -q -e ERROR -e FAIL build/$(1).log; then \
	  echo "  pass  $(1)"; \
	else \
	  echo "  FAIL  $(1)   (see build/$(1).log)"; exit 1; \
	fi
endef

own-regs:
	$(call run,tb_axil_regs,tb/tb_axil_regs.v rtl/axil_regs.v)

own-master:
	$(call run,tb_axil_master,tb/tb_axil_master.v rtl/axil_master.v rtl/axil_regs.v)

slave:
	$(call run,accept_axil_regs,accept/accept_axil_regs.v rtl/axil_regs.v)

master:
	$(call run,accept_axil_master,accept/accept_axil_master.v rtl/axil_master.v)

wave-slave: slave
	$(VIEWER) build/accept_axil_regs.vcd

wave-master: master
	$(VIEWER) build/accept_axil_master.vcd

synth-slave:
	@mkdir -p build
	yosys -l build/synth_axil_regs.log -s synth/axil_regs.ys

synth-master:
	@mkdir -p build
	yosys -l build/synth_axil_master.log -s synth/axil_master.ys

clean:
	rm -rf build
