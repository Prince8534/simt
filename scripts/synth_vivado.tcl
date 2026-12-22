# Usage:
#   vivado -mode batch -source scripts/synth_vivado.tcl
# Optional part & clock period (ns) override:
#   vivado -mode batch -source scripts/synth_vivado.tcl -tclargs xc7a100tcsg324-1 10.0

set part "xczu7ev-ffvc1156-2-e"
set clk_period_ns 10.0

if {$argc >= 1} { set part [lindex $argv 0] }
if {$argc >= 2} { set clk_period_ns [lindex $argv 1] }

set out_dir "build/vivado"
set meta_dir "build/metadata"
file mkdir $out_dir
file mkdir $meta_dir

# Ensure loadable IPDOM metadata files exist for synthesis elaboration
if {![file exists "$meta_dir/simt_branch_metadata.mem"]} {
    set fh [open "$meta_dir/simt_branch_metadata.mem" w]
    puts $fh "ffffffffffffffff"
    close $fh
}
if {![file exists "$meta_dir/simt_join_metadata.mem"]} {
    set fh [open "$meta_dir/simt_join_metadata.mem" w]
    puts $fh "ffffffffffffffffffffffff"
    close $fh
}

set rtl_files [list \
    rtl/simt_decoder.v \
    rtl/simt_lane.v \
    rtl/simt_core.v \
    rtl/simt_data_memory.v \
    rtl/simt_branch_compare.v \
    rtl/simt_cfg_controller.v \
    rtl/simt_frontend.v \
    rtl/simt_instruction_memory.v \
    rtl/simt_pc.v \
    rtl/simt_ipdom_lookup.v \
    rtl/ipdom_stack.v \
    rtl/simt_split.v \
    rtl/simt_join_control.v \
    rtl/simt_divergence_controller.v \
    rtl/simt_metrics.v \
    rtl/simt_top.v \
]

read_verilog -sv $rtl_files

# Out-of-context synthesis (no I/O pin exhaustion on wide debug ports)
synth_design -top simt_top -part $part -mode out_of_context \
    -verilog_define SYNTHESIS=1

create_clock -name clk -period $clk_period_ns [get_ports clk]

report_utilization -file "$out_dir/utilization.rpt"
report_timing_summary -delay_type max -max_paths 5 -file "$out_dir/timing_summary.rpt"

# Print key summary to console
puts "============================================================"
puts " Vivado OOC Synthesis Complete"
puts " Part:         $part"
puts " Target clock: $clk_period_ns ns"
puts " Reports:      $out_dir/utilization.rpt"
puts "               $out_dir/timing_summary.rpt"
puts "============================================================"
