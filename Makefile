IVERILOG ?= iverilog
VVP      ?= vvp
VERILATOR?= verilator
YOSYS    ?= yosys
VIVADO   ?= vivado
CLOCK_PERIOD_NS ?= 20
FPGA_PART ?= xc7a100tcsg324-1
PYTHON   ?= python3
SIMDIR   := sim_build
RTL      := $(wildcard rtl/*.v)
TB       := $(wildcard tb/tb_*.v)

.PHONY: all test test-assembler lint clean pong synth timing web

all: test

$(SIMDIR):
	mkdir -p $(SIMDIR)

$(SIMDIR)/tb_alu.vvp: tb/tb_alu.v rtl/ALU.v | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -o $@ $^

$(SIMDIR)/tb_register_file.vvp: tb/tb_register_file.v rtl/Register_File.v | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -o $@ $^

$(SIMDIR)/tb_memory.vvp: tb/tb_memory.v rtl/Memory_Top.v rtl/Instruction_ROM.v rtl/Data_RAM.v rtl/Video_Memory.v | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -o $@ $^

$(SIMDIR)/tb_soc.vvp: tb/tb_soc.v $(RTL) | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -o $@ $^

$(SIMDIR)/tb_task3.vvp: tb/tb_task3.v $(RTL) | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -o $@ $^

$(SIMDIR)/task3.hex: programs/task3.asm asm/assembler.py | $(SIMDIR)
	$(PYTHON) asm/assembler.py $< --rom $@

$(SIMDIR)/tb_task3_assembled.vvp: tb/tb_task3.v $(RTL) $(SIMDIR)/task3.hex | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -P 'tb_task3.ROM_FILE="$(SIMDIR)/task3.hex"' -o $@ tb/tb_task3.v $(RTL)

$(SIMDIR)/bcd.hex: programs/bcd.asm asm/assembler.py | $(SIMDIR)
	$(PYTHON) asm/assembler.py $< --rom $@

$(SIMDIR)/tb_bcd.vvp: tb/tb_bcd.v $(RTL) $(SIMDIR)/bcd.hex | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -s tb_bcd -o $@ tb/tb_bcd.v $(RTL)

$(SIMDIR)/pong_hw_test.hex: programs/pong_hw_test.asm asm/assembler.py | $(SIMDIR)
	$(PYTHON) asm/assembler.py $< --rom $@

$(SIMDIR)/tb_game_soc.vvp: tb/tb_game_soc.v $(RTL) $(SIMDIR)/pong_hw_test.hex | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -s tb_game_soc -o $@ tb/tb_game_soc.v $(RTL)

$(SIMDIR)/pong.hex $(SIMDIR)/pong.ram.hex &: programs/pong.asm asm/assembler.py | $(SIMDIR)
	$(PYTHON) asm/assembler.py $< --rom $(SIMDIR)/pong.hex --ram $(SIMDIR)/pong.ram.hex

$(SIMDIR)/tb_pong.vvp: tb/tb_pong.v $(RTL) $(SIMDIR)/pong.hex $(SIMDIR)/pong.ram.hex | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -s tb_pong -o $@ tb/tb_pong.v $(RTL)

$(SIMDIR)/pong_terminal.vpi: bridge/pong_terminal.c | $(SIMDIR)
	cd $(SIMDIR) && iverilog-vpi ../bridge/pong_terminal.c

$(SIMDIR)/pong_terminal.vvp: bridge/pong_tb.v $(RTL) $(SIMDIR)/pong.hex $(SIMDIR)/pong.ram.hex | $(SIMDIR)
	$(IVERILOG) -g2012 -Wall -s pong_tb -o $@ bridge/pong_tb.v $(RTL)

web:
	$(PYTHON) web/server.py

pong: $(SIMDIR)/pong_terminal.vvp $(SIMDIR)/pong_terminal.vpi
	$(VVP) -M $(SIMDIR) -m pong_terminal $(SIMDIR)/pong_terminal.vvp

test-assembler: $(SIMDIR)/tb_task3_assembled.vvp
	$(PYTHON) -m unittest discover -s tests -v
	@$(VVP) $(SIMDIR)/tb_task3_assembled.vvp > $(SIMDIR)/tb_task3_assembled.log
	@cat $(SIMDIR)/tb_task3_assembled.log
	@grep -q '^PASS' $(SIMDIR)/tb_task3_assembled.log

test: $(SIMDIR)/tb_alu.vvp $(SIMDIR)/tb_register_file.vvp $(SIMDIR)/tb_memory.vvp $(SIMDIR)/tb_soc.vvp $(SIMDIR)/tb_task3.vvp $(SIMDIR)/tb_bcd.vvp $(SIMDIR)/tb_game_soc.vvp $(SIMDIR)/tb_pong.vvp test-assembler
	@set -e; \
	for t in tb_alu tb_register_file tb_memory tb_soc tb_task3 tb_bcd tb_game_soc tb_pong; do \
		echo "== $$t =="; \
		$(VVP) $(SIMDIR)/$$t.vvp > $(SIMDIR)/$$t.log; \
		cat $(SIMDIR)/$$t.log; \
		grep -q '^PASS' $(SIMDIR)/$$t.log; \
	done

synth: $(SIMDIR)/pong.hex $(SIMDIR)/pong.ram.hex
	$(YOSYS) -Q -T -s synth/xc7.ys > $(SIMDIR)/synth-xc7.log
	@tail -n 40 $(SIMDIR)/synth-xc7.log

timing: $(SIMDIR)/pong.hex $(SIMDIR)/pong.ram.hex
	$(PYTHON) synth/timing_sweep.py --vivado "$(VIVADO)" --period-ns "$(CLOCK_PERIOD_NS)" --part "$(FPGA_PART)"

lint:
	$(VERILATOR) --lint-only -Wall -Wno-DECLFILENAME --top-module bcd_soc $(RTL)
	$(VERILATOR) --lint-only -Wall -Wno-DECLFILENAME --top-module game_soc $(RTL)

clean:
	rm -rf $(SIMDIR)
