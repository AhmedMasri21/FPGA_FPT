# Out-of-context synthesis + timing estimate for the ZCU106 (XCZU7EV-2).
set src "D:/QUB/Workspaces/posit/spx_cmplx_mul"
read_vhdl -vhdl2008 [list \
  $src/posit_utils_pkg.vhd \
  $src/lod_generic.vhd \
  $src/unsigned_mul_dsp_generic.vhd \
  $src/unsigned_mul_nodsp_generic.vhd \
  $src/posit_decode_generic.vhd \
  $src/posit_encode_generic.vhd \
  $src/posit_dec_mul_exact_generic.vhd \
  $src/posit_dec_addsub_pipe2_generic.vhd \
  $src/posit_complex_gauss_generic.vhd \
  $src/posit_complex_gauss_dsp_top.vhd ]

synth_design -top posit_complex_gauss_dsp_top -part xczu7ev-ffvc1156-2-e -mode out_of_context -retiming

create_clock -name clk -period 3.000 [get_ports clk]
set_false_path -from [get_ports rst_n]

report_timing_summary -delay_type max -max_paths 5 -file $src/synth_timing.rpt
report_utilization -file $src/synth_util.rpt

set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
puts "=== RESULT ==="
puts "TARGET_PERIOD_NS 3.000"
puts "WNS_NS $wns"
set achieved [expr {3.000 - $wns}]
puts "ACHIEVED_PERIOD_NS $achieved"
puts "FMAX_MHZ [expr {1000.0/$achieved}]"
