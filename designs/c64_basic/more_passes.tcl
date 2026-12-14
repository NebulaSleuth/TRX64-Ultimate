# Further placement attempts for a build whose three passes of build.tcl missed timing: from its post-opt checkpoint, one
# directive after another until the worst setup slack is not negative; then the bitstream and build.tcl's reports.
# Not part of the recipe: written 2026-12-14 for the WiFi variant of 0.1.3.
set src build_vx_wifi2
set bdir build_vx_wifi3
proc impl_pass {place_dir} {
  place_design -directive $place_dir
  phys_opt_design -directive AggressiveExplore
  route_design -directive Explore
  phys_opt_design -directive AggressiveExplore
  set p [get_timing_paths -setup -max_paths 1]
  if {[llength $p] == 0} { return 1000.0 }
  return [get_property SLACK $p]
}
puts "=== more passes from $src/opt.dcp (build.tcl's three: -0.217, -0.083, -0.149 ns)"
set best -1000.0
foreach dir {Explore ExtraPostPlacementOpt EarlyBlockPlacement WLDrivenBlockPlacement AltSpreadLogic_medium AltSpreadLogic_low ExtraNetDelay_low} {
  open_checkpoint $src/opt.dcp
  set w [impl_pass $dir]
  puts "=== impl pass ($dir): WNS $w ns"
  if {$w > $best} {
    set best $w
    write_checkpoint -force $bdir/routed_alt.dcp
    set bestdir $dir
  }
  if {$w >= 0} { break }
}
open_checkpoint $bdir/routed_alt.dcp
puts "=== kept: $bdir/routed_alt.dcp, $bestdir (WNS $best ns)"
write_checkpoint -force $bdir/routed.dcp
if {$best >= 0} {
  write_bitstream -force $bdir/c64_basic.bit
  puts "=== bitstream: $bdir/c64_basic.bit"
}
report_utilization -file $bdir/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 8 -file $bdir/utilization_hier.rpt
report_timing_summary -max_paths 5 -file $bdir/timing.rpt
report_timing -delay_type max -max_paths 60 -nworst 1 -slack_lesser_than 0 -sort_by slack -file $bdir/timing_neg.rpt
puts "=== done"
