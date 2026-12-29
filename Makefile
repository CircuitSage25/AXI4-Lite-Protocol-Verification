.PHONY: verify clean synth
verify: build/obj/Vtop
	python3 scripts/verify.py
	$(MAKE) synth

synth:
	python3 scripts/synth.py

clean:
	rm -rf build

build/obj/Vtop: rtl/axi_regs.v tb/bench.sv scripts/simulator.py requirements.txt Makefile
	mkdir -p build
	python3 scripts/simulator.py --binary --timing --trace --assert -j 2 --top-module top --Mdir build/obj rtl/axi_regs.v tb/bench.sv
