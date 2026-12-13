read_liberty $env(LIB)
read_verilog net.v
link_design $env(TOP)
set period 1.000
if {[info exists env(PERIOD)]} {set period $env(PERIOD)}
create_clock -name clk -period $period [get_ports clk]
set_clock_uncertainty -setup 0.05 [get_clocks clk]
if {$env(TOP) eq "core"} {
    set inp [get_ports {rst imem_data* dmem_rdata*}]
} else {
    set inp [get_ports {rst boot_* gpio_in*}]
}
set_input_delay -max 0.30 -clock clk $inp
set_input_delay -min 0.05 -clock clk $inp
set_input_transition 0.05 $inp
set_output_delay -max 0.30 -clock clk [all_outputs]
set_output_delay -min 0 -clock clk [all_outputs]
set_load 5 [all_outputs]
check_setup -verbose
report_tns
report_checks -digits 4
report_checks -path_delay min -digits 4
if {$period != 1.000} {exit}
report_check_types -max_transition -all_violators -digits 4 > slew.rpt
set regs [all_registers -data_pins]
set q [all_registers -output_pins]
report_checks -from $q -to $regs -digits 4 -group_count 30 > internal.rpt
report_checks -from $inp -to $regs -digits 4 > input.rpt
report_checks -to [all_outputs] -digits 4 > output.rpt
exit
