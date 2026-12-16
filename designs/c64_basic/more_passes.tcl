# SPDX-License-Identifier: GPL-3.0-or-later
# Further placement attempts for a build whose three passes of build.tcl missed timing: from its post-opt checkpoint, one
# directive after another until the worst setup slack is not negative; then the bitstream and build.tcl's reports.
# Nothing is synthesised again, so a run can start as soon as the build has written opt.dcp, beside its own passes.
#   TRX_SRC     the build folder that holds opt.dcp (a path; it may lie in another worktree)
#   TRX_BUILD   the folder for this run's results (routed.dcp, c64_basic.bit, the reports)
#   TRX_PASSES  the place_design directives to try, in order; default: the seven below
# From Git Bash, in designs/c64_basic:
#   cmd //c "<vivado.bat> -mode batch -nojournal -log <name>.log -source more_passes.tcl" > <name>.out 2>&1
# First written 2026-12-14 for the WiFi variant of 0.1.3 (three passes missed, Explore met timing).
set src $::env(TRX_SRC)
set bdir $::env(TRX_BUILD)
set passes {Explore ExtraPostPlacementOpt EarlyBlockPlacement WLDrivenBlockPlacement AltSpreadLogic_medium AltSpreadLogic_low ExtraNetDelay_low}
if {[info exists ::env(TRX_PASSES)] && $::env(TRX_PASSES) ne ""} { set passes $::env(TRX_PASSES) }
# threads as build.tcl has them (tools/vivado_lib.tcl)
if {[info exists ::env(TRX_VIVADO_THREADS)]} { set_param general.maxThreads $::env(TRX_VIVADO_THREADS) } else { set_param general.maxThreads 3 }
file mkdir $bdir
# as build.tcl's impl_pass: -1000.0 when the placer gives up
proc impl_pass {place_dir} {
  if {[catch {place_design -directive $place_dir} e]} {
    puts "=== impl pass ($place_dir): placement failed: $e"
    return -1000.0
  }
  phys_opt_design -directive AggressiveExplore
  route_design -directive Explore
  phys_opt_design -directive AggressiveExplore
  set p [get_timing_paths -setup -max_paths 1]
  if {[llength $p] == 0} { return 1000.0 }
  return [get_property SLACK $p]
}
puts "=== more passes from $src/opt.dcp: $passes"
set best -1000.0
set bestdir ""
foreach dir $passes {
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
if {$bestdir eq ""} { error "no implementation pass placed the design" }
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
