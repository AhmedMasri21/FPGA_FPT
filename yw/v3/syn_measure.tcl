# OOC synth measuring LUT/FF/DSP/Fmax for given FM/SCALE_W/G (env VIV_FM/VIV_SW/VIV_G).
set src "D:/QUB/Workspaces/posit/spx_cmplx_mul"
set fm 18; set sw 10; set gg 4
if {[info exists ::env(VIV_FM)]} { set fm $::env(VIV_FM) }
if {[info exists ::env(VIV_SW)]} { set sw $::env(VIV_SW) }
if {[info exists ::env(VIV_G)]}  { set gg $::env(VIV_G) }
read_vhdl -vhdl2008 [list \
  $src/posit_utils_pkg.vhd $src/lod_generic.vhd \
  $src/unsigned_mul_dsp_generic.vhd $src/unsigned_mul_nodsp_generic.vhd \
  $src/posit_decode_generic.vhd $src/posit_encode_generic.vhd \
  $src/posit_dec_mul_exact_generic.vhd $src/posit_dec_addsub_pipe2_generic.vhd \
  $src/posit_complex_gauss_generic.vhd $src/posit_complex_gauss_dsp_top.vhd ]
synth_design -top posit_complex_gauss_dsp_top -part xczu7ev-ffvc1156-2-e \
   -mode out_of_context -retiming -generic FM=$fm -generic SCALE_W=$sw -generic G=$gg
create_clock -name clk -period 3.000 [get_ports clk]
set_false_path -from [get_ports rst_n]
set wns  [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set nlut [llength [get_cells -hierarchical -quiet -filter {IS_PRIMITIVE && REF_NAME =~ LUT*}]]
set ndsp [llength [get_cells -hierarchical -quiet -filter {IS_PRIMITIVE && REF_NAME =~ DSP48*}]]
set nff  [llength [get_cells -hierarchical -quiet -filter {IS_PRIMITIVE && REF_NAME =~ FD*}]]
report_utilization -file $src/synth_util_measure.rpt
puts "MEAS FM=$fm SW=$sw G=$gg LUT=$nlut DSP48=$ndsp FF=$nff WNS=$wns FMAX=[expr {1000.0/(3.000-$wns)}]"
