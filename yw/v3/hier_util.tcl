# Hierarchical utilization to find LUT hotspots.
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
report_utilization -hierarchical -hierarchical_depth 3 -file $src/synth_util_hier.rpt
puts "=== HIER DONE ==="
