# OOC synth with parameterised FM / G to measure LUTs + Fmax on ZCU106.
# Set FM and G via env vars VIV_FM / VIV_G (defaults 18 / 4).
set src "D:/QUB/Workspaces/posit/spx_cmplx_mul"
set fm 18
set gg 4
if {[info exists ::env(VIV_FM)]} { set fm $::env(VIV_FM) }
if {[info exists ::env(VIV_G)]}  { set gg $::env(VIV_G) }
puts "USING FM=$fm G=$gg"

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

synth_design -top posit_complex_gauss_dsp_top -part xczu7ev-ffvc1156-2-e \
    -mode out_of_context -retiming -generic FM=$fm -generic G=$gg

create_clock -name clk -period 3.000 [get_ports clk]
set_false_path -from [get_ports rst_n]

set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set nlut [llength [get_cells -hierarchical -quiet -filter {PRIMITIVE_GROUP == LUT}]]
set ndsp [llength [get_cells -hierarchical -quiet -filter {PRIMITIVE_GROUP == DSP}]]
report_utilization -file $src/synth_util_fm.rpt
set achieved [expr {3.000 - $wns}]
puts "=== RESULT FM=$fm G=$gg ==="
puts "WNS_NS $wns"
puts "FMAX_MHZ [expr {1000.0/$achieved}]"
puts "LUT_CELLS $nlut"
puts "DSP_CELLS $ndsp"
