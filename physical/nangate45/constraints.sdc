create_clock -name clk -period 1.000 [get_ports clk]
set_clock_uncertainty -setup 0.05 [get_clocks clk]
set inp [get_ports {rst boot_* gpio_in*}]
set_input_delay -max 0.30 -clock clk $inp
set_input_delay -min 0.05 -clock clk $inp
set_input_transition 0.05 $inp
set_output_delay -max 0.30 -clock clk [all_outputs]
set_output_delay -min 0 -clock clk [all_outputs]
set_load 5 [all_outputs]
