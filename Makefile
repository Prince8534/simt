.PHONY: all test python-test lint build-kernel waves clean

KERNEL ?= kernels/simt_nested_kernel.asm

ACTIVE_RTL := \
	rtl/simt_decoder.v \
	rtl/simt_alu.v \
	rtl/simt_lane.v \
	rtl/simt_core.v \
	rtl/simt_data_memory.v \
	rtl/simt_thread_mask.v \
	rtl/simt_split.v \
	rtl/ipdom_stack.v \
	rtl/simt_join_control.v \
	rtl/simt_divergence_controller.v \
	rtl/simt_pc.v \
	rtl/simt_instruction_memory.v \
	rtl/simt_frontend.v \
	rtl/simt_decode_stage.v \
	rtl/simt_frontend_decode.v \
	rtl/simt_execute_stage.v \
	rtl/simt_masked_execute.v \
	rtl/simt_branch_compare.v \
	rtl/simt_branch_execute.v \
	rtl/simt_cfg_controller.v \
	rtl/simt_branch_control.v \
	rtl/simt_control_flow.v \
	rtl/simt_branch_divergence.v \
	rtl/simt_execution_top.v \
	rtl/simt_metrics.v \
	rtl/simt_ipdom_lookup.v \
	rtl/simt_top.v \
	rtl/simt_fpga_top.v

all: test

test:
	bash ./scripts/run_simt_regression.sh

python-test:
	python3 -m unittest discover -s tools -p 'test_*.py' -v

lint:
	verilator --lint-only -sv \
		-Wno-UNUSED -Wno-UNDRIVEN -Wno-PINCONNECTEMPTY -Wno-WIDTH \
		-Wno-DECLFILENAME -Wno-SYNCASYNCNET -Wno-BLKSEQ -Wno-UNOPTFLAT \
		-Wno-MULTITOP -Wno-TIMESCALEMOD -Wno-VARHIDDEN -Wno-LITENDIAN \
		-Wno-PINMISSING -Wno-BLKLOOPINIT \
		--top-module simt_top \
		$(ACTIVE_RTL)

build-kernel:
	bash ./scripts/build_simt_kernel.sh $(KERNEL)

waves:
	@echo "Waveforms (after running make test):"
	@ls -lh build/waveforms/*.vcd 2>/dev/null || echo "No VCD files found. Run 'make test' first."

clean:
	rm -rf build
