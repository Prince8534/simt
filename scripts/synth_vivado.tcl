# Complete FPGA synthesis & implementation (place-and-route) analysis for simt_fpga_top.
# Keeps the full 8-lane SIMT core unpruned by preloading testdata/simt_fpga_imem.hex
# (LSU + divergence kernel) and matching IPDOM metadata files.
#
# Usage (Vivado Tcl Shell or batch mode):
#   vivado -mode batch -source scripts/synth_vivado.tcl
# Optional overrides (part, clock period in ns):
#   vivado -mode batch -source scripts/synth_vivado.tcl -tclargs xczu7ev-ffvc1156-2-e 20.0

set_param general.maxThreads 8

set part "xczu7ev-ffvc1156-2-e"
set clk_period_ns 10.0

if {$argc >= 1} { set part [lindex $argv 0] }
if {$argc >= 2} { set clk_period_ns [lindex $argv 1] }

set out_dir "build/vivado"
file mkdir $out_dir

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
    rtl/simt_fpga_top.v \
]

read_verilog -sv $rtl_files

# 1. Out-of-context synthesis (keeps full hierarchy visible in reports)
synth_design -top simt_fpga_top -part $part -mode out_of_context \
    -verilog_define SYNTHESIS=1 \
    -flatten_hierarchy rebuilt

# 2. Complete timing constraints (clock + I/O delays)
create_clock -name clk -period $clk_period_ns [get_ports clk]
set_input_delay  -clock clk 1.0 [get_ports reset]
set_output_delay -clock clk 1.0 [all_outputs]

report_utilization -hierarchical -hierarchical_depth 3 -file "$out_dir/utilization_synth.rpt"

# 3. Full implementation (opt -> place -> route) for real wire delays & Fmax
opt_design
place_design
route_design

report_utilization -hierarchical -hierarchical_depth 3 -file "$out_dir/utilization_impl.rpt"
report_timing_summary -delay_type max -max_paths 10 -file "$out_dir/timing_summary_impl.rpt"
report_timing -delay_type max -max_paths 5 -sort_by slack -file "$out_dir/timing_paths_impl.rpt"

# 4. Compute and print exact routed Fmax to console
set worst_path [get_timing_paths -max_paths 1 -nworst 1 -setup]
set wns [get_property SLACK $worst_path]
set min_period [expr {$clk_period_ns - $wns}]
set fmax_mhz [expr {1000.0 / $min_period}]

puts "============================================================"
puts " Vivado Full Implementation (Synth + Place + Route) Complete"
puts " Part:          $part"
puts " Target clock:  [format %.3f $clk_period_ns] ns ([format %.2f [expr {1000.0 / $clk_period_ns}]] MHz)"
puts " Routed WNS:    [format %.3f $wns] ns"
puts " Min period:    [format %.3f $min_period] ns"
puts " Routed Fmax:   [format %.2f $fmax_mhz] MHz"
puts " Reports:"
puts "   $out_dir/utilization_synth.rpt"
puts "   $out_dir/utilization_impl.rpt"
puts "   $out_dir/timing_summary_impl.rpt"
puts "   $out_dir/timing_paths_impl.rpt"
puts "============================================================"
