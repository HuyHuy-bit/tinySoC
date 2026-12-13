set p ../orfs/flow/platforms/nangate45
read_liberty ../typ.lib
if {![info exists ::env(RESUME)]} {
    read_lef $p/lef/NangateOpenCellLibrary.tech.lef
    read_lef $p/lef/NangateOpenCellLibrary.macro.mod.lef
    read_verilog mapped.v
    link_design tiny_soc
    initialize_floorplan -utilization 40 -aspect_ratio 1 -core_space 6 -site FreePDK45_38x28_10R_NP_162NW_34O
    source $p/make_tracks.tcl
    source $p/global_connect.tcl
    global_connect
    source $p/grid_strategy-M1-M4-M7.tcl
    pdngen
    repair_tie_fanout LOGIC0_X1/Z
    repair_tie_fanout LOGIC1_X1/Z
    write_db floor.odb
    set stage floor
} else {
    set stage $::env(RESUME)
    read_db $stage.odb
}
read_sdc ../../physical/nangate45/constraints.sdc
source $p/setRC.tcl
set_routing_layers -signal metal2-metal10 -clock metal4-metal10
set_global_routing_layer_adjustment metal2-metal3 0.5
set_global_routing_layer_adjustment metal4-metal10 0.25
set_dont_use {TAPCELL_X1 FILLCELL_X1 AOI211_X1 OAI211_X1}
if {$stage eq "floor"} {
    place_pins -hor_layers metal5 -ver_layers metal6
    buffer_ports
    global_placement -density 0.55 -timing_driven -timing_driven_net_weight_max 8 -timing_driven_nets_percentage 15
    estimate_parasitics -placement
    repair_design -cap_margin 22 -slew_margin 10
    detailed_placement
    write_db placed.odb
    set stage placed
}
if {$stage eq "placed"} {
    estimate_parasitics -placement
    clock_tree_synthesis -root_buf CLKBUF_X3 -buf_list {CLKBUF_X1 CLKBUF_X2 CLKBUF_X3} -sink_clustering_enable
    set_propagated_clock [all_clocks]
    detailed_placement
    estimate_parasitics -placement
    repair_timing -setup -setup_margin 0.035
    repair_timing -hold -hold_margin 0.015
    detailed_placement
    write_db cts.odb
    exit
}
set_propagated_clock [all_clocks]
if {$stage eq "cts"} {
    global_route -congestion_iterations 50 -verbose
    estimate_parasitics -global_routing
    report_worst_slack -max
    report_worst_slack -min
    # Use global route wire loads for a final round of placement and buffering.
    global_route -start_incremental
    repair_design -cap_margin 25 -slew_margin 10
    detailed_placement
    global_route -end_incremental
    estimate_parasitics -global_routing
    global_route -start_incremental
    repair_timing -setup -setup_margin 0.045 -max_passes 5
    repair_timing -hold -hold_margin 0.010
    detailed_placement
    global_route -end_incremental
    estimate_parasitics -global_routing
    report_worst_slack -max
    report_worst_slack -min
    report_tns
    write_db grt.odb
    exit
}
if {$stage eq "grt"} {
    detailed_route -output_drc route.drc -output_maze maze.log -verbose 1
    write_db routed.odb
    set stage routed
}
if {$stage eq "routed"} {
    check_antennas -report_file antennas.rpt
    filler_placement {FILLCELL_X32 FILLCELL_X16 FILLCELL_X8 FILLCELL_X4 FILLCELL_X2 FILLCELL_X1}
    global_connect
    check_placement -verbose
    write_def tiny_soc.def
    write_db final.odb
}
extract_parasitics -ext_model_file $p/rcx_patterns.rules
write_spef tiny_soc.spef
read_spef tiny_soc.spef
puts "Routed: [design_is_routed]"
puts "Registers: [llength [all_registers]]"
puts "Clocked: [llength [all_registers -clock clk]]"
check_setup -verbose
report_checks -path_delay max -digits 4 > setup.rpt
report_checks -path_delay min -digits 4 > hold.rpt
report_check_types -max_slew -max_capacitance -violators > electrical.rpt
report_worst_slack -max -digits 4
report_worst_slack -min -digits 4
report_tns
report_design_area
