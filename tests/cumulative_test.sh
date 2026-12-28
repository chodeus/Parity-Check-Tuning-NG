#!/bin/bash
# Runs the shipped script as cron does while Unraid's own "Cumulative parity check" is on, so that both could split the check.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

cumulative() {  # Unraid's hours: from that many hours from now, for three hours
  array
  unraid_parity mode 2 cumulative 1 frequency 1 duration 3 hour "0 $(hour "$1")"
}
told="Increments are left to Unraid | Unraid's Cumulative parity check is on, so Unraid splits the check itself and this plugin leaves the splitting alone. To let the plugin do it, go to Settings → Scheduler → Parity Check, set \"Cumulative parity check\" to No and click Apply."

cumulative 23
plugin monitor
check "the user is told that Unraid makes the increments" "$(did)" "$told"
plugin monitor
check "once" "$(did)" ""
plugin pause
check "and the plugin does not pause the check at its own time" "$(did)" ""
"$root/bin/mdcmd" nocheck PAUSE; did > /dev/null
plugin resume
check "nor resume the one Unraid has paused" "$(did)" ""
check "the command line still can" "$(parity_check resume | tail -1) $(did | head -1)" "Status: $half check resume"
unraid_parity cumulative ''
plugin monitor; did > /dev/null
plugin pause
check "it does pause it once Unraid's option is off" "$(did | head -1)" "nocheck PAUSE"
unraid_parity cumulative 1
plugin monitor
check "and the user is told again when that is on again" "$(did)" "$told"

for off in "mode 1" "mode 0"; do
  cumulative 23
  # shellcheck disable=SC2086
  unraid_parity $off
  plugin monitor
  plugin pause
  check "with '$off' Unraid makes none, so the plugin does" "$(did | head -1)" "nocheck PAUSE"
done
cumulative 23
disk parity status DISK_NP_DSBL
plugin monitor
plugin pause
check "nor does it for a server without parity" "$(did | head -1)" "nocheck PAUSE"

cumulative 23
setting parityTuningScheduled 0
plugin monitor
check "nothing is said if the plugin was not to make increments" "$(did)" ""

for hours in "23:check resume" "2:"; do
  cumulative "${hours%%:*}"
  setting parityTuningHeat 1
  outside
  plugin monitor; did > /dev/null
  disk disk1 temp 50
  plugin monitor
  check "hot disks pause it" "$(did | head -1)" "nocheck PAUSE"
  disk disk1 temp 25
  plugin monitor
  check "and cooler ones resume it only in the hours of Unraid, here from $(hour "${hours%%:*}"):00" "$(did | head -1)" "${hours#*:}"
done

cumulative 2
rm "$flash/parity.check.tuning.scheduled"
setting parityTuningAutomatic 1
outside
plugin array_started; did > /dev/null
plugin started
check "a check after an unclean shutdown is not paused for the plugin's hours" "$(did)" ""
exit "$failed"
