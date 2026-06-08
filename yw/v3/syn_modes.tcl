# Compare synthesis strategies for LUT count vs Fmax (FM=18).
# Mode via env VIV_MODE: retime | noretime | area | areanoflat
set src "D:/QUB/Workspaces/posit/spx_cmplx_mul"
set mode "retime"
if {[info exists ::env(VIV_MODE)]} { set mode $::env(VIV_MODE) }

read_vhdl -vhdl2008 [list \
  $src/posit_utils_pkg.vhd $src/lod_generic.vhd \
  $src/unsigned_mul_dsp_generic.vhd $src/unsigned_mul_nodsp_generic.vhd \
  $src/posit_decode_generic.vhd $src/posit_encode_generic.vhd \
  $src/posit_dec_mul_exact_generic.vhd $src/posit_dec_addsub_pipe2_generic.vhd \
  $src/posit_complex_gauss_generic.vhd $src/posit_complex_gauss_dsp_top.vhd ]

set part xczu7ev-ffvc1156-2-e
switch $mode {
  retime   { synth_design -top posit_complex_gauss_dsp_top -part $part -mode out_of_context -retiming }
  noretime { synth_design -top posit_complex_gauss_dsp_top -part $part -mode out_of_context }
  area     { synth_design -top posit_complex_gauss_dsp_top -part $part -mode out_of_context -directive AreaOptimized_high }
  resource { synth_design -top posit_complex_gauss_dsp_top -part $part -mode out_of_context -resource_sharing on -control_set_opt_threshold 16 }
}

create_clock -name clk -period 3.000 [get_ports clk]
set_false_path -from [get_ports rst_n]
set wns  [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set nlut [llength [get_cells -hierarchical -quiet -filter {IS_PRIMITIVE && REF_NAME =~ LUT*}]]
set ndsp [llength [get_cells -hierarchical -quiet -filter {IS_PRIMITIVE && REF_NAME =~ DSP*}]]
set nff  [llength [get_cells -hierarchical -quiet -filter {IS_PRIMITIVE && REF_NAME =~ FD*}]]
set achieved [expr {3.000 - $wns}]
puts "MODE_RESULT mode=$mode LUT=$nlut DSP=$ndsp FF=$nff WNS=$wns FMAX=[expr {1000.0/$achieved}]"
