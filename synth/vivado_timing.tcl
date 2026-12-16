# One fresh synth/place/route run. Usage: vivado -mode batch -source ...
# -tclargs <period_ns> <part> <result_dir> <rom.hex> <ram.hex>
if {$argc != 5} { error "Expected period_ns part result_dir rom.hex ram.hex" }
lassign $argv period part out_dir rom_file ram_file
set out_dir [file normalize $out_dir]
set rom_file [file normalize $rom_file]
set ram_file [file normalize $ram_file]
if {![string is double -strict $period] || $period <= 0} { error "Invalid clock period: $period" }
foreach image [list $rom_file $ram_file] {
    if {![file isfile $image]} { error "Missing memory image: $image" }
}
file mkdir $out_dir
set root [file normalize [file join [file dirname [info script]] ..]]
cd $root

# Vivado does not reliably override Verilog string parameters from synth_design
# -generic. Generate a transparent wrapper with identical ports and explicit
# absolute image paths, without modifying game_soc or its RTL.
proc verilog_string {value} {
    return [string map [list "\\" "\\\\" "\"" "\\\""] $value]
}
set wrapper [open [file join $out_dir timing_top.v] w]
puts $wrapper {module timing_top(input wire clk, input wire reset,
    input wire [3:0] pong_buttons, input wire [1:0] bcd_buttons,
    output wire [15:0] pong_score, output wire [15:0] bcd_display,
    output wire [127:0] matrix_rows, output wire [1:0] flags,
    output wire halt);}
puts $wrapper "game_soc #(.ROM_FILE(\"[verilog_string $rom_file]\"), .RAM_FILE(\"[verilog_string $ram_file]\")) dut ("
puts $wrapper {.clk(clk), .reset(reset), .pong_buttons(pong_buttons),
    .bcd_buttons(bcd_buttons), .pong_score(pong_score),
    .bcd_display(bcd_display), .matrix_rows(matrix_rows),
    .flags(flags), .halt(halt));
endmodule}
close $wrapper

read_verilog [glob -nocomplain [file join $root rtl *.v]]
read_verilog [file join $out_dir timing_top.v]
synth_design -top timing_top -part $part
set ::env(TIMING_CLK_NS) $period
read_xdc [file join $root synth vivado_timing.xdc]
set requested_clock [get_clocks -quiet sys_clk]
if {[llength $requested_clock] != 1} { error "Clock constraint sys_clk was not applied" }
set constrained_period [get_property PERIOD $requested_clock]
if {![string is double -strict $constrained_period] || abs($constrained_period - $period) > 0.000001} {
    error "Clock period does not match the requested value"
}
opt_design
place_design
route_design

# Reports are from the routed design, not an estimate from synthesis.
report_route_status -file [file join $out_dir report_route_status.rpt]
report_utilization -file [file join $out_dir report_utilization.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -check_timing_verbose -max_paths 10 -file [file join $out_dir report_timing_summary.rpt]
set registers [all_registers]
if {[llength $registers] == 0} { error "No sequential elements found" }
report_timing -delay_type max -from $registers -to $registers -max_paths 1 -nworst 1 -path_type full_clock_expanded -file [file join $out_dir critical_setup_path.rpt]
report_timing -delay_type min -from $registers -to $registers -max_paths 1 -nworst 1 -path_type full_clock_expanded -file [file join $out_dir critical_hold_path.rpt]
check_timing -verbose -file [file join $out_dir check_timing.rpt]
report_clocks -file [file join $out_dir report_clocks.rpt]
set io_report [open [file join $out_dir io_scope.txt] w]
puts $io_report "Clock: clk, period $period ns; no board pin or clock input delay assigned."
puts $io_report "Excluded inputs (no input delay): reset, pong_buttons\[3:0\], bcd_buttons\[1:0\]."
puts $io_report "Excluded outputs (no output delay): pong_score\[15:0\], bcd_display\[15:0\], matrix_rows\[127:0\], flags\[1:0\], halt."
puts $io_report "No package pin locations or external I/O timing assumptions are assigned."
close $io_report
write_checkpoint -force [file join $out_dir routed.dcp]

set route_ok [report_route_status -boolean_check ROUTED_FULLY]
set route_errors [report_route_status -boolean_check ERRORS_IN_ROUTES]
if {!$route_ok || $route_errors} { error "Routing incomplete or contains errors; see report_route_status.rpt" }
set check [check_timing -verbose -return_string]
foreach category {no_clock unconstrained_internal_endpoints} {
    set pattern [format {checking %s \(([0-9]+)\)} $category]
    if {![regexp -nocase $pattern $check -> count]} {
        error "Cannot establish ${category} count; see check_timing.rpt"
    }
    if {$count != 0} { error "Timing coverage failed: ${category}=$count; see check_timing.rpt" }
}
set clk_pins [all_registers -clock_pins]
if {[llength $clk_pins] == 0} { error "No register clock pins found" }
set uncovered {}
foreach pin $clk_pins {
    if {[llength [get_clocks -quiet -of_objects $pin]] == 0} { lappend uncovered $pin }
}
if {[llength $uncovered] != 0} { error "[llength $uncovered] register clock pins have no clock" }
# Only paths between sequential elements are assessed. The I/O paths have no
# input/output delays and are not represented in WNS/WHS here.
set setup_paths [get_timing_paths -delay_type max -from $registers -to $registers -max_paths 1 -nworst 1 -no_report_unconstrained]
set hold_paths [get_timing_paths -delay_type min -from $registers -to $registers -max_paths 1 -nworst 1 -no_report_unconstrained]
if {[llength $setup_paths] != 1 || [llength $hold_paths] != 1} { error "No constrained register-to-register setup/hold paths" }
set wns [get_property SLACK [lindex $setup_paths 0]]
set whs [get_property SLACK [lindex $hold_paths 0]]
if {![string is double -strict $wns] || ![string is double -strict $whs]} { error "Non-numeric setup/hold slack" }
set meta [open [file join $out_dir result.txt] w]
puts $meta "period_ns=$period"
puts $meta "part=$part"
puts $meta "vivado_version=[version -short]"
puts $meta "route_complete=$route_ok"
puts $meta "no_clock=0"
puts $meta "unconstrained_internal_endpoints=0"
puts $meta "register_clock_pins=[llength $clk_pins]"
puts $meta "wns_ns=$wns"
puts $meta "whs_ns=$whs"
close $meta
puts "TIMING_RESULT period=$period WNS=$wns WHS=$whs"
