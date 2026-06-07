# ============================================================
# Timing constraints for posit_complex_gauss_dsp_top
#
# Target: > 300 MHz.  3.0 ns period = 333.3 MHz gives headroom.
# Adjust the clock port name / period for your board and the
# input/output delays for your surrounding logic.
# ============================================================

# Primary clock (333 MHz). Change 3.000 to 3.333 for exactly 300 MHz.
create_clock -name clk -period 3.000 [get_ports clk]

# Treat rst_n as an asynchronous, false-path control.
set_false_path -from [get_ports rst_n]

# Conservative I/O budget (~30% of the period). Tune to your context;
# if ar/ai/br/bi and yr/yi are internal to a larger design, constrain
# them through the parent instead.
set_input_delay  -clock clk 0.9 [get_ports {ar[*] ai[*] br[*] bi[*]}]
set_output_delay -clock clk 0.9 [get_ports {yr[*] yi[*]}]
